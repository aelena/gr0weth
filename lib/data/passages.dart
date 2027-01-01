import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'plain.dart';
import 'text_folder.dart';

/// Words that someone else wrote, as the app holds them.
class Passage {
  const Passage({
    required this.id,
    required this.text,
    required this.title,
    this.authors = const [],
    this.page,
    this.place,
    this.link,
  });

  final String id;

  /// Letter by letter as the source has it.
  final String text;
  final String title;
  final List<String> authors;
  final int? page;

  /// Where in the book, when it has no number: a chapter, or a page of a PDF.
  final String? place;

  /// Opens the book at the passage.
  final Uri? link;

  String get reference => [
    if (authors.isNotEmpty) authors.join(', '),
    title,
    if (page != null) '$page',
    if (place case final place? when place.isNotEmpty) place,
  ].join(', ');

  /// The passage and where it is from, as Markdown.
  String get markdown {
    final from = reference.replaceAll('[', '(').replaceAll(']', ')');
    final quoted = text
        .split('\n')
        .map((line) => line.trim().isEmpty ? '>' : '> $line')
        .join('\n');
    return '$quoted\n>\n> ${link == null ? from : '[$from]($link)'}';
  }
}

/// Where quotes come from. The assistant does not know what is behind it.
abstract interface class PassageSource {
  /// The passages nearest to [query] first, then others, at most [limit].
  /// `isNear` is whether it has anything of the query.
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit,
  });
}

/// What the user marked in Scholion, from its JSON exports. A copy of each is
/// kept in [folder], so that the export itself can be thrown away.
class ScholionHighlights implements PassageSource {
  ScholionHighlights(this.folder);

  final String folder;
  List<Passage>? _all;

  Future<List<Passage>> all() async => _all ??= await _load();

  Future<List<Passage>> _load() async {
    final found = <Passage>[];
    final own = Directory(folder);
    if (!await own.exists()) return found;
    final files = await own
        .list()
        .where((file) => file is File && file.path.endsWith('.json'))
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    for (final file in files) {
      try {
        found.addAll(read(await File(file.path).readAsString()).passages);
      } on Exception {
        // One that cannot be read must not hide the others.
      }
    }
    return found;
  }

  /// Takes in an export. A newer one of the same book takes its place.
  Future<({String title, int count})> add(String json) async {
    final export = read(json);
    await Directory(folder).create(recursive: true);
    await TextFolder(folder).write(
      p.join(folder, '${fileNameFor(export.book)}.json'),
      StoredText(json),
    );
    _all = null;
    return (title: export.title, count: export.passages.length);
  }

  /// Throws a [FormatException] for anything that is not such an export.
  static ({String book, String title, List<Passage> passages}) read(
    String json,
  ) {
    const wrong = FormatException('Not an export of Scholion.');
    final Object? export = jsonDecode(json);
    if (export is! Map ||
        export['format'] != 'scholion-book-notes' ||
        export['version'] != 1) {
      throw wrong;
    }
    final (book, marks) = (export['book'], export['annotations']);
    if (book is! Map || marks is! List) throw wrong;
    final (id, title, authors) = (book['id'], book['title'], book['authors']);
    if (id is! String || title is! String) throw wrong;
    return (
      book: id,
      title: title,
      passages: [
        for (final mark in marks.whereType<Map<dynamic, dynamic>>())
          // Handwriting has no words.
          if (mark['text'] case final String text when text.trim().isNotEmpty)
            Passage(
              id: '${mark['id']}',
              text: text,
              title: title,
              authors: switch (authors) {
                final List<dynamic> names => [...names.whereType<String>()],
                final String name => [name],
                _ => const [],
              },
              page: mark['page'] is int ? mark['page'] as int : null,
              link: switch (Uri.tryParse('${mark['link']}')) {
                final link? when link.isScheme('scholion') => link,
                _ => null,
              },
            ),
      ],
    );
  }

  static final _word = RegExp(r'[\p{L}\p{N}]{4,}', unicode: true);

  /// The beginnings of the longer words, so that endings do not matter.
  static Set<String> _words(String text) => {
    for (final match in _word.allMatches(plain(text)))
      match[0]!.length > 6 ? match[0]!.substring(0, 6) : match[0]!,
  };

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) async {
    final passages = await all();
    final wanted = _words(query);
    final words = [
      for (final passage in passages)
        _words('${passage.text} ${passage.title}'),
    ];
    final among = <String, int>{};
    for (final word in words.expand((own) => own.where(wanted.contains))) {
      among[word] = (among[word] ?? 0) + 1;
    }
    // A word that few passages have says more.
    double weight(Set<String> own) =>
        own
            .where(wanted.contains)
            .fold(
              0.0,
              (sum, w) => sum + math.log(1 + passages.length / among[w]!),
            ) /
        math.sqrt(own.length + 1);
    final found = [
      for (final (i, passage) in passages.indexed)
        (passage: passage, weight: weight(words[i]), order: i),
    ];
    found.sort((a, b) {
      final order = b.weight.compareTo(a.weight);
      return order != 0 ? order : a.order.compareTo(b.order);
    });
    return [
      for (final one in found.take(limit))
        (passage: one.passage, isNear: one.weight > 0),
    ];
  }
}

/// Several sources as one. What is near comes first, each source in turn.
class PassageSources implements PassageSource {
  const PassageSources(this._sources);

  final List<({PassageSource source, int limit})> _sources;

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) async {
    final found = await Future.wait([
      for (final (:source, limit: own) in _sources)
        source.search(query, limit: math.min(limit, own)),
    ]);
    final near = [
      for (final own in found) own.where((one) => one.isNear).toList(),
    ];
    final longest = near.fold(0, (most, own) => math.max(most, own.length));
    return [
      for (var i = 0; i < longest; i++)
        for (final own in near)
          if (i < own.length) own[i],
      for (final own in found) ...own.where((one) => !one.isNear),
    ];
  }
}
