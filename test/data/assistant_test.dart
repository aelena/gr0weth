import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/data/model_api.dart';
import 'package:gr0weth/data/passages.dart';
import 'package:gr0weth/data/secrets.dart';
import 'package:gr0weth/data/settings.dart';
import 'package:gr0weth/features/asking.dart';
import 'package:gr0weth/features/assistant_controller.dart';
import 'package:gr0weth/features/suggestion.dart';
import 'package:gr0weth/features/texts_controller.dart';
import 'package:path/path.dart' as p;

import '../remove_folder.dart';

class InMemory implements Secrets {
  final kept = <String, String>{};

  @override
  Future<String?> read(String name) async => kept[name];

  @override
  Future<void> write(String name, String? value) async =>
      value == null ? kept.remove(name) : kept[name] = value;
}

const text = 'Haber si llueve. Un margen ancho. %%no lo mandes%%\n';

String answer(List<Map<String, String>> items) =>
    jsonEncode({'suggestions': items});

final mistake = {
  'passage': 'Haber si llueve',
  'correction': 'A ver si llueve',
  'words': 'a ver / haber',
};

void main() {
  late Directory folder;
  late HttpServer server;
  late TextsController texts;
  late AssistantController assistant;
  final requests = <({HttpHeaders headers, String path, String body})>[];
  var status = 200;
  late Object Function() reply;

  String here() => 'http://127.0.0.1:${server.port}';
  Place place(Service service) =>
      (service: service, address: here(), model: 'some-model');

  setUp(() async {
    // The server here is a real one.
    HttpOverrides.global = null;
    requests.clear();
    status = 200;
    folder = Directory.systemTemp.createTempSync('gr0weth');
    File(p.join(folder.path, 'one.md')).writeAsStringSync(text);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add((
        headers: request.headers,
        path: request.uri.path,
        body: await utf8.decodeStream(request),
      ));
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(reply()));
      await request.response.close();
    });
    final settings = await Settings.load(p.join(folder.path, '.settings'));
    texts = TextsController(settings, saveRest: const Duration(hours: 1));
    await texts.openFolder(folder.path);
    assistant = AssistantController(
      settings,
      InMemory(),
      ScholionHighlights(p.join(folder.path, '.quotes')),
    );
  });
  tearDown(() async {
    assistant.dispose();
    texts.dispose();
    await server.close(force: true);
    await removeFolder(folder);
  });

  final shapes = <Service, Object Function(String)>{
    Service.anthropic: (words) => {
      'model': 'm',
      'stop_reason': 'end_turn',
      'content': [
        {'type': 'thinking', 'thinking': ''},
        {'type': 'text', 'text': words},
      ],
    },
    Service.gemini: (words) => {
      'modelVersion': 'm',
      'candidates': [
        {
          'finishReason': 'STOP',
          'content': {
            'parts': [
              {'text': words},
            ],
          },
        },
      ],
    },
    Service.compatible: (words) => {
      'model': 'm',
      'choices': [
        {
          'finish_reason': 'stop',
          'message': {'content': words},
        },
      ],
    },
    Service.ollama: (words) => {
      'model': 'm',
      'done_reason': 'stop',
      'message': {'content': words},
    },
  };

  for (final MapEntry(key: service, value: shape) in shapes.entries) {
    test('${service.name} is asked and understood', () async {
      reply = () => shape(answer([mistake]));
      final asked = questionFor(Help.correct, place(service), text);
      final got = await Asking().send(place(service), asked, 'top-secret');
      expect(got.model, 'm');
      final found = suggestionsIn(
        got.words,
        Help.correct,
        text: text,
        model: got.model,
      );
      expect(found.single.correction, 'A ver si llueve');
      expect(requests.single.body, contains('Haber si llueve'));
      expect(requests.single.body, isNot(contains('no lo mandes')));
      expect('${requests.single.headers}', contains('top-secret'));
      expect('$asked', isNot(contains('top-secret')));
    });
  }

  test(
    'asking changes nothing until apply, and the key is in no file',
    () async {
      reply = () => shapes[Service.compatible]!(answer([mistake]));
      await assistant.choose(place(Service.compatible), key: 'top-secret');
      final entry = texts.open!;
      await assistant.ask(Help.correct, entry);
      expect(assistant.trouble, isNull);
      final found = assistant.of(entry)!.single;
      expect(entry.content, text);
      expect(assistant.sentFor(entry), contains('Haber si llueve'));
      expect(assistant.sentFor(entry), isNot(contains('top-secret')));

      await assistant.keep(texts.folder!, entry, found);
      assistant.apply(entry, found);
      expect(entry.content, text.replaceFirst('Haber', 'A ver'));
      entry.writing!.undo();
      expect(entry.content, text);

      final notes = File(p.join(folder.path, 'one.notes.md'))
          .readAsStringSync();
      expect(notes, allOf(contains('correct · m'), contains('> Haber si')));
      for (final file in folder.listSync(recursive: true).whereType<File>()) {
        expect(file.readAsStringSync(), isNot(contains('top-secret')));
      }
    },
  );

  test('what goes wrong is said, without the key', () async {
    await assistant.choose(place(Service.compatible), key: 'top-secret');
    reply = () => {
      'error': {'message': 'Bad key top-secret'},
    };
    status = 401;
    await assistant.ask(Help.edit, texts.open!);
    expect(assistant.trouble, contains('does not accept the key'));
    expect(assistant.trouble, isNot(contains('top-secret')));
    expect(assistant.isAsking, isFalse);

    await assistant.choose((
      service: Service.compatible,
      address: 'http://example.com',
      model: 'm',
    ), key: 'top-secret');
    await assistant.ask(Help.edit, texts.open!);
    expect(assistant.trouble, contains('https'));
  });

  test('what would write for the user is not let through', () {
    List<Suggestion> read(Help help, Map<String, String> item) =>
        suggestionsIn(answer([item]), help, text: text, model: 'm');
    final tooMuch = {
      ...mistake,
      'correction': 'Haber si llueve, que ya va siendo hora de que llueva',
    };
    expect(read(Help.correct, tooMuch), isEmpty);
    expect(read(Help.correct, {...mistake, 'passage': 'Aver'}), isEmpty);
    final parallel = read(Help.parallels, {
      'passage': 'margen ancho',
      'words': 'Según Montaigne, “leer es conversar”. Tu “margen ancho” ayuda.',
      'lead': 'Montaigne',
    }).single;
    expect(
      parallel.words,
      'Según Montaigne, leer es conversar. Tu “margen ancho” ayuda.',
    );
    expect(parallel.place, startsWith('unverified'));
    expect(parallel.correction, isNull);
  });

  test('a passage is found only where it stands once', () {
    final entry = texts.open!;
    const suggestion = Suggestion('edit', '', passage: 'margen');
    expect(
      assistant.find(entry, suggestion),
      const TextSelection(baseOffset: 20, extentOffset: 26),
    );
    entry.writing!.replace(0, 0, 'margen ');
    expect(assistant.find(entry, suggestion), isNull);
  });
}
