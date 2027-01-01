import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../data/model_api.dart';
import '../data/passages.dart';
import '../data/secrets.dart';
import '../data/settings.dart';
import '../data/text_folder.dart';
import 'asking.dart';
import 'suggestion.dart';
import 'texts_controller.dart';

/// Asks when the user says so, and holds the answers for each text. It changes
/// a text only through [apply].
class AssistantController extends ChangeNotifier {
  AssistantController(
    this._settings,
    this._secrets,
    this._highlights, {
    PassageSource? books,
  }) : _quotes = PassageSources([
         (source: _highlights, limit: _choice),
         if (books != null) (source: books, limit: 40),
       ]) {
    _place = _settings.place;
  }

  final Settings _settings;
  final Secrets _secrets;
  final ScholionHighlights _highlights;
  final PassageSource _quotes;

  Place? _place;
  Asking? _asking;
  Help? _asked;
  TextEntry? _about;
  String? _trouble;
  final _answers = <TextEntry, List<Suggestion>>{};
  final _sent = <TextEntry, Question>{};
  final _kept = <Suggestion>{};

  /// Null until the user has chosen one.
  Place? get place => _place;

  /// What is being asked about [entry].
  Help? askedFor(TextEntry entry) => _about == entry ? _asked : null;
  bool get isAsking => _asked != null;
  String? get trouble => _trouble;

  /// Null when nothing was asked yet.
  List<Suggestion>? of(TextEntry entry) => _answers[entry];
  bool isKept(Suggestion suggestion) => _kept.contains(suggestion);

  /// The last that was sent about [entry], for the user to read.
  String? sentFor(TextEntry entry) {
    final sent = _sent[entry];
    if (sent == null) return null;
    final body = const JsonEncoder.withIndent('  ')
        .convert(jsonDecode(sent.body));
    return [
      'POST ${sent.to}',
      for (final MapEntry(:key, :value) in sent.headers.entries) '$key: $value',
      '',
      // So that the text reads as a text.
      body.replaceAll(r'\n', '\n'),
    ].join('\n');
  }

  static String _secret(Place place) =>
      '${place.service.name} ${Uri.tryParse(place.address)?.host ?? ''}';

  Future<bool> hasKey(Place place) async {
    try {
      return await _secrets.read(_secret(place)) != null;
    } on PlatformException {
      return false;
    }
  }

  /// An empty [key] leaves the one that is there.
  Future<void> choose(Place place, {String key = ''}) async {
    _trouble = null;
    try {
      if (key.trim().isNotEmpty) {
        await _secrets.write(_secret(place), key.trim());
      }
      _place = place;
      _settings.rememberPlace(place);
    } on PlatformException {
      _trouble = 'The system did not keep the key, so nothing was changed.';
    }
    notifyListeners();
  }

  Future<void> forgetKey(Place place) async {
    try {
      await _secrets.write(_secret(place), null);
    } on PlatformException {
      _trouble = 'The system did not remove the key.';
    }
    notifyListeners();
  }

  /// Takes in what Scholion exported, and says what it was.
  Future<void> addQuotes(List<String> exports) async {
    _trouble = null;
    final said = <String>[];
    for (final json in exports) {
      try {
        final (:title, :count) = await _highlights.add(json);
        said.add('$count from “$title”');
      } on FormatException {
        _trouble = 'Only what Scholion exports as JSON can be added.';
      } on FileSystemException {
        _trouble = 'The quotes cannot be kept on this device.';
      }
    }
    _added = said.isEmpty ? null : 'Added ${said.join(', ')}.';
    if (!_isGone) notifyListeners();
  }

  String? _added;

  /// What was last added.
  String? get added => _added;

  /// How many highlights a model is given to choose from.
  static const _choice = 150;

  /// How many passages of each source go along to other ends.
  static const _beside = 12;

  /// Asks about the selection in [entry], or else the whole text.
  Future<void> ask(Help help, TextEntry entry) async {
    final place = _place;
    final writing = entry.writing;
    final isQuotes = help == Help.quotes;
    if (isAsking || writing == null || place == null && !isQuotes) return;
    final selection = writing.selection;
    final text = selection.isCollapsed
        ? writing.text
        : writing.textIn(selection.start, selection.end);
    _trouble = null;
    _added = null;
    if (text.trim().isEmpty) return;
    final asking = Asking();
    _asking = asking;
    _asked = help;
    _about = entry;
    notifyListeners();
    try {
      final passages = switch (help) {
        Help.quotes => await _quotes.search(text, limit: _choice),
        Help.parallels || Help.deepen => [
          for (final one in await _quotes.search(text, limit: _beside))
            if (one.isNear) one,
        ],
        Help.correct || Help.edit => const <({Passage passage, bool isNear})>[],
      };
      if (isQuotes && passages.isEmpty) {
        throw const NoAnswer('There are no quotes near this yet.');
      }
      if (place == null) {
        // Without a model, by the words they share.
        _put(entry, help, [
          for (final one in passages.take(7))
            if (one.isNear) Suggestion(help.name, '', source: one.passage),
        ]);
        return;
      }
      final choice = [for (final one in passages) one.passage];
      final key = place.service.takesKey
          ? await _secrets.read(_secret(place))
          : null;
      // A compatible service on the user's own computer may want none.
      if (key == null && place.service.takesKey && !place.service.hasAddress) {
        throw NoAnswer('There is no key for ${place.service.title} yet.');
      }
      if (asking.isOff) return;
      final question = questionFor(help, place, text, passages: choice);
      _sent[entry] = question;
      final answer = await asking.send(place, question, key);
      if (asking.isOff) return;
      final found = suggestionsIn(
        answer.words,
        help,
        text: text,
        model: answer.model,
        passages: choice,
      );
      _put(entry, help, found);
    } on NoAnswer catch (error) {
      if (!asking.isOff) _trouble = error.why;
    } on FileSystemException {
      _trouble = 'The quotes cannot be read.';
    } on SqliteException {
      _trouble = 'The index of the books cannot be read.';
    } on PlatformException {
      _trouble = 'The system does not give the key.';
    } finally {
      if (_asking == asking) {
        _asking = null;
        _asked = null;
        _about = null;
      }
      if (!_isGone) notifyListeners();
    }
  }

  /// The same word asked again takes the place of its last answer.
  void _put(TextEntry entry, Help help, List<Suggestion> found) =>
      _answers[entry] = [
        ...found,
        ...?_answers[entry]?.where((s) => s.kind != help.name),
      ];

  @visibleForTesting
  void show(TextEntry entry, List<Suggestion> suggestions) {
    _answers[entry] = [...suggestions];
    notifyListeners();
  }

  void callOff() => _asking?.callOff();

  void dismiss(TextEntry entry, Suggestion suggestion) {
    _answers[entry]?.remove(suggestion);
    notifyListeners();
  }

  /// Where the passage stands now, or null when it is not there just once.
  TextSelection? find(TextEntry entry, Suggestion suggestion) {
    final passage = suggestion.passage;
    if (passage == null) return null;
    final text = entry.content;
    final at = text.indexOf(passage);
    if (at < 0 || text.indexOf(passage, at + 1) >= 0) return null;
    return TextSelection(baseOffset: at, extentOffset: at + passage.length);
  }

  /// Puts one error right.
  void apply(TextEntry entry, Suggestion suggestion) {
    final place = find(entry, suggestion);
    final (passage, correction) = (suggestion.passage, suggestion.correction);
    if (place == null || passage == null || correction == null) return;
    final change = difference(passage, correction);
    entry.writing!.replace(
      place.start + change.start,
      place.start + change.before,
      correction.substring(change.start, change.after),
    );
    dismiss(entry, suggestion);
  }

  /// Puts the quote and where it is from under the paragraph with the caret.
  void insert(TextEntry entry, Suggestion suggestion) {
    final (writing, source) = (entry.writing, suggestion.source);
    if (writing == null || source == null) return;
    final line = writing.lineAt(writing.selection.end);
    final own = writing.lines[line].text;
    final at = writing.startOf(line) + own.length;
    bool isBlank(int i) =>
        i < 0 ||
        i >= writing.lines.length ||
        writing.lines[i].text.trim().isEmpty;
    final before = own.trim().isNotEmpty
        ? '\n\n'
        : isBlank(line - 1)
        ? ''
        : '\n';
    writing.replace(
      at,
      at,
      '$before${source.markdown}${isBlank(line + 1) ? '' : '\n'}',
    );
  }

  Future<void> _keeping = Future.value();

  /// Writes [suggestion] into the notes beside the text.
  Future<void> keep(TextFolder folder, TextEntry entry, Suggestion suggestion) {
    if (!_kept.add(suggestion)) return _keeping;
    notifyListeners();
    return _keeping = _keeping.then((_) async {
      final path = notesPath(entry.path);
      try {
        final now = await folder.read(path);
        final before = now?.content ?? '# Notes on ${entry.title}\n';
        final content =
            '${before.trimRight()}\n\n${_note(suggestion, DateTime.now())}\n';
        await folder.write(
          path,
          now?.withContent(content) ??
              StoredText(content, hasBom: false, hasCrlf: false),
        );
      } on Exception {
        _kept.remove(suggestion);
        _trouble = 'Not kept: ${p.basename(path)} cannot be written.';
        if (!_isGone) notifyListeners();
      }
    });
  }

  static String notesPath(String path) =>
      '${p.withoutExtension(path)}.notes.md';

  static String _note(Suggestion suggestion, DateTime now) => [
    '## ${now.toIso8601String().substring(0, 10)} · ${suggestion.kind}'
        '${suggestion.model == null ? '' : ' · ${suggestion.model}'}',
    if (suggestion.passage case final passage?)
      '> ${passage.replaceAll('\n', '\n> ')}',
    if (suggestion.correction case final correction?) '→ $correction',
    if (suggestion.source case final source?) source.markdown,
    if (suggestion.words.isNotEmpty) suggestion.words,
    ?suggestion.place,
  ].join('\n\n');

  var _isGone = false;

  @override
  void dispose() {
    _isGone = true;
    callOff();
    super.dispose();
  }
}
