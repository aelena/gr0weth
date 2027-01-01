import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/data/settings.dart';
import 'package:gr0weth/data/spelling.dart';
import 'package:gr0weth/data/text_folder.dart';
import 'package:gr0weth/design/theme.dart';
import 'package:gr0weth/features/spelling_controller.dart';
import 'package:gr0weth/features/texts_controller.dart';
import 'package:gr0weth/ui/writing_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../samples.dart';

/// Knows one mistake in Spanish, and no English text at all.
class FewWords implements Spelling {
  @override
  Future<List<String>> languages() async => ['en-US', 'es-ES'];

  @override
  Future<List<TextRange>> check(String language, String text) async => [
    for (final m in RegExp(
      language == 'es-ES' ? 'despcio' : r'\p{L}+',
      unicode: true,
    ).allMatches(text))
      TextRange(start: m.start, end: m.end),
  ];

  @override
  Future<List<String>> suggest(String language, String word) async => [
    'despacio',
    'espacio',
  ];

  @override
  Future<void> add(String language, String word) async {}
}

void main() {
  late Directory folder;
  late TextsController texts;

  setUp(() {
    final own = Directory.systemTemp.createTempSync('gr0weth');
    // The screen shows the folder's name.
    folder = Directory(p.join(own.path, 'Textos'))..createSync();
  });
  tearDown(() => folder.parent.deleteSync(recursive: true));

  Future<void> show(
    WidgetTester t,
    Size size, {
    Brightness brightness = Brightness.light,
    bool suggests = false,
  }) async {
    t.view
      ..physicalSize = size * 2
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.runAsync(() async {
      for (final text in sampleTexts()) {
        File(p.join(folder.path, '${fileNameFor(text.title)}.md'))
            .writeAsStringSync(text.body);
      }
      texts = TextsController(await Settings.load(folder.parent.path));
      await texts.openFolder(folder.path);
    });
    final spelling = SpellingController(FewWords());
    addTearDown(texts.dispose);
    addTearDown(spelling.dispose);
    final first = sampleTexts().first;
    texts.choose(
      texts.found.map((f) => f.entry).firstWhere((e) => e.title == first.title),
    );
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(brightness),
        home: WritingScreen(
          texts: texts,
          spelling: spelling,
          suggestions: suggests ? first.suggestions : const [],
          onChooseFolder: () async {},
          blinks: false,
        ),
      ),
    );
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  Future<void> picture(WidgetTester t, String name) => expectLater(
    find.byType(WritingScreen),
    matchesGoldenFile('goldens/$name.png'),
  );

  const wide = Size(1440, 900);
  const phone = Size(390, 844);
  for (final brightness in Brightness.values) {
    testWidgets('the writing screen, ${brightness.name}', (t) async {
      await show(t, wide, brightness: brightness, suggests: true);
      await picture(t, 'writing_wide_${brightness.name}');
    });

    testWidgets('on a phone, ${brightness.name}', (t) async {
      await show(t, phone, brightness: brightness);
      await picture(t, 'writing_phone_${brightness.name}');
    });
  }

  testWidgets('the list on a phone', (t) async {
    await show(t, phone);
    await t.tap(find.text('texts'));
    await t.pumpAndSettle();
    await picture(t, 'texts_phone_light');
  });

  testWidgets('only the text is left while typing', (t) async {
    await show(t, wide);
    texts.open!.writing!
      ..select(const TextSelection.collapsed(offset: 60))
      ..replaceSelection('y');
    await t.pumpAndSettle();
    await picture(t, 'writing_quiet_light');
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('finding words in the folder and then in the text', (t) async {
    await show(t, wide);
    await t.enterText(find.byType(TextField).first, 'atencion');
    await t.pumpAndSettle();
    await t.tap(find.text('Leer sin veredicto'));
    await t.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    final writing = texts.open!.writing!;
    final at = writing.selection;
    expect(writing.textIn(at.start, at.end), 'atención');
    await picture(t, 'finding_wide_light');
  });

  testWidgets('a mistake is put right from the menu', (t) async {
    await show(t, wide);
    final writing = texts.open!.writing!;
    final at = writing.text.indexOf('despacio');
    writing
      ..replace(at, at + 8, 'despcio')
      ..select(const TextSelection.collapsed(offset: 0));
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(find.textContaining('es-ES'), findsOneWidget);
    final mouse = await t.startGesture(
      const Offset(460, 695),
      kind: PointerDeviceKind.mouse,
      buttons: 2,
    );
    await mouse.up();
    await t.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/spelling_wide_light.png'),
    );
    await t.tap(find.text('despacio'));
    await t.pumpAndSettle();
    expect(writing.text, contains('- leer despacio\n'));
    await t.pump(const Duration(seconds: 6));
  });

  testWidgets('a new text is a file with its title', (t) async {
    await show(t, wide);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    await t.enterText(find.widgetWithText(TextField, 'title'), 'Un día');
    await t.runAsync(() async {
      await t.testTextInput.receiveAction(TextInputAction.done);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await t.pumpAndSettle();
    expect(texts.open!.title, 'Un día');
    expect(
      File(p.join(folder.path, 'Un día.md')).readAsStringSync(),
      '# Un día\n\n',
    );
  });
}
