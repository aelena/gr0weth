import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/data/model_api.dart';
import 'package:gr0weth/data/passages.dart';
import 'package:gr0weth/data/secrets.dart';
import 'package:gr0weth/data/settings.dart';
import 'package:gr0weth/features/asking.dart';
import 'package:gr0weth/features/assistant_controller.dart';
import 'package:gr0weth/features/suggestion.dart';
import 'package:gr0weth/features/texts_controller.dart';
import 'package:gr0weth/writing/marks.dart';
import 'package:path/path.dart' as p;

import '../remove_folder.dart';

class NoSecrets implements Secrets {
  @override
  Future<String?> read(String name) async => null;

  @override
  Future<void> write(String name, String? value) async {}
}

const book = 'bk_abcdefghijklmnopqrstuvwxyz';
const link = 'scholion://open?book=$book&ann=ann_01ARZ3NDEKTSV4RRFFQ69G5FAV';

/// As Scholion writes it: lib/features/export/json_export.dart there.
String export({String bacon = 'Read not to contradict; *but* to  weigh.'}) =>
    jsonEncode({
      'format': 'scholion-book-notes',
      'version': 1,
      'exported_at': '2026-12-27T20:00:00Z',
      'book': {
        'id': book,
        'title': 'The Essays [1625]',
        'authors': ['Francis Bacon'],
        'year': 1625,
        'link': 'scholion://open?book=$book',
      },
      'annotations': [
        {
          'id': 'a1',
          'kind': 'highlight',
          'page': 204,
          'text': bacon,
          'note': 'mi nota privada',
          'link': link,
        },
        {
          'id': 'a2',
          'kind': 'highlight',
          'page': null,
          'text': 'El margen es la cortesía\n\ndel impresor.',
          'note': null,
          'link': 'https://elsewhere.example',
        },
        {'id': 'a3', 'kind': 'ink', 'page': 2, 'text': null, 'strokes': []},
      ],
      'linked_notes': [],
    });

void main() {
  late Directory folder;
  late ScholionHighlights highlights;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('gr0weth');
    highlights = ScholionHighlights(p.join(folder.path, '.quotes'));
  });
  tearDown(() => removeFolder(folder));

  test('an export is kept, and a newer one takes its place', () async {
    await highlights.add(export(bacon: 'old'));
    final added = await highlights.add(export());
    expect(added, (title: 'The Essays [1625]', count: 2));
    final all = await ScholionHighlights(highlights.folder).all();
    expect(all.map((one) => one.text), [
      'Read not to contradict; *but* to  weigh.',
      'El margen es la cortesía\n\ndel impresor.',
    ]);
    expect('${all.first.link}', link);
    expect(all.last.link, isNull);
    for (final other in ['{}', '[]', 'no', '{"format":"other","version":1}']) {
      await expectLater(highlights.add(other), throwsFormatException);
    }
  });

  test('the model chooses by number, and the words are the book’s', () async {
    await highlights.add(export());
    final passages = await highlights.all();
    final asked = questionFor(
      Help.quotes,
      (service: Service.ollama, address: 'http://localhost', model: 'm'),
      'Mi texto.',
      passages: passages,
    );
    expect(asked.body, isNot(contains('mi nota privada')));
    final found = suggestionsIn(
      jsonEncode({
        'suggestions': [
          {'number': 1, 'passage': 'Mi texto', 'words': 'Lo apoya.'},
          {'number': 9, 'passage': '', 'words': 'No existe.'},
          {'number': '1', 'passage': '', 'words': 'No es un número.'},
        ],
      }),
      Help.quotes,
      text: 'Mi texto.',
      model: 'm',
      passages: passages,
    );
    expect(found.single.source, same(passages.first));
  });

  test('a parallel can show a passage instead of hearsay', () async {
    await highlights.add(export());
    final passages = await highlights.all();
    const place = (service: Service.ollama, address: 'http://a', model: 'm');
    String ask(Help help, List<Passage> passages) =>
        questionFor(help, place, 'Mi texto.', passages: passages).body;
    expect(ask(Help.parallels, passages), contains('FROM BOOKS'));
    expect(ask(Help.parallels, const []), isNot(contains('number')));
    final found = suggestionsIn(
      jsonEncode({
        'suggestions': [
          for (final number in [2, 0, 7])
            {'passage': '', 'words': 'Idea.', 'lead': 'X', 'number': number},
        ],
      }),
      Help.parallels,
      text: 'Mi texto.',
      model: 'm',
      passages: passages,
    );
    expect(found.map((one) => one.source?.id), ['a2', null, null]);
    expect(found.first.place, 'unverified: X');
  });

  test('without a model quotes are found by words, and inserted', () async {
    File(p.join(folder.path, 'one.md'))
        .writeAsStringSync('La cortesia de un márgen.\nSigue.\n');
    final settings = await Settings.load(p.join(folder.path, '.settings'));
    final texts = TextsController(settings, saveRest: const Duration(hours: 1));
    addTearDown(texts.dispose);
    await texts.openFolder(folder.path);
    final assistant = AssistantController(settings, NoSecrets(), highlights);
    addTearDown(assistant.dispose);
    final entry = texts.open!;

    await assistant.ask(Help.quotes, entry);
    expect(assistant.trouble, contains('no quotes'));
    await assistant.addQuotes([export()]);
    expect(assistant.added, contains('2 from'));
    await assistant.ask(Help.quotes, entry);
    final found = assistant.of(entry)!.single;
    expect(found.source!.id, 'a2');
    expect(assistant.sentFor(entry), isNull);

    assistant.insert(entry, found);
    expect(
      entry.content,
      'La cortesia de un márgen.\n\n'
      '> El margen es la cortesía\n>\n> del impresor.\n>\n'
      '> Francis Bacon, The Essays (1625)\n\nSigue.\n',
    );
    final bacon = (await highlights.all()).first.markdown;
    expect(bacon, contains('> Read not to contradict; *but* to  weigh.\n'));
    expect(bacon, endsWith('> [Francis Bacon, The Essays (1625), 204]($link)'));
    expect(webLinkPattern.firstMatch(bacon)?[2], '($link)');
  });

  test('only safe addresses lead out of the app', () {
    expect(outsideAddress('www.example.org')?.scheme, 'https');
    expect(outsideAddress(link), isNotNull);
    for (final other in ['file:///etc', 'javascript:x', 'Un título', 'a: b']) {
      expect(outsideAddress(other), isNull);
    }
  });
}
