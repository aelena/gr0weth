import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/data/export.dart';
import 'package:gr0weth/data/settings.dart';
import 'package:gr0weth/data/text_folder.dart';
import 'package:gr0weth/features/texts_controller.dart';
import 'package:path/path.dart' as p;

import '../remove_folder.dart';

void main() {
  late Directory folder;
  late TextsController texts;

  File file(String name) => File(p.join(folder.path, name));

  Future<void> start() async {
    final settings = await Settings.load(p.join(folder.path, '.settings'));
    // Long enough that only flush saves.
    texts = TextsController(settings, saveRest: const Duration(hours: 1));
    addTearDown(texts.dispose);
    await texts.openFolder(folder.path);
  }

  setUp(() => folder = Directory.systemTemp.createTempSync('gr0weth'));
  tearDown(() => removeFolder(folder));

  test('opening and closing changes no byte, whatever the line ends', () async {
    const contents = ['# A\r\nb\r\n', '\uFEFFb\n', 'c\n\n\n', '', 'd\r\ne\nf'];
    for (final (i, content) in contents.indexed) {
      file('$i.md').writeAsStringSync(content);
    }
    await start();
    for (final found in texts.found) {
      texts.choose(found.entry);
    }
    await texts.flush();
    for (final (i, content) in contents.indexed) {
      expect(file('$i.md').readAsBytesSync(), utf8.encode(content));
    }
  });

  test('an edited file keeps its line ends and its mark', () {
    final bytes = [0xEF, 0xBB, 0xBF, ...'a\r\nb'.codeUnits];
    final text = StoredText.decode(bytes);
    expect(text.content, 'a\nb');
    expect(text.encode(), bytes);
  });

  test('edits are saved, and nothing else is left in the folder', () async {
    file('one.md').writeAsStringSync('one');
    await start();
    texts.open!.writing!.replace(3, 3, ' two');
    await texts.flush();
    expect(file('one.md').readAsStringSync(), 'one two');
    expect(
      folder.listSync().map((e) => p.basename(e.path)),
      unorderedEquals(['one.md', '.settings']),
    );
  });

  test('a change from elsewhere is taken over, with the caret', () async {
    file('one.md').writeAsStringSync('one three');
    await start();
    final writing = texts.open!.writing!;
    writing.replace(9, 9, '');
    file('one.md').writeAsStringSync('one two three');
    await texts.look();
    expect(writing.text, 'one two three');
    expect(writing.selection.extentOffset, 13);
    await texts.flush();
    expect(file('one.md').readAsStringSync(), 'one two three');
  });

  test('when both changed it, both versions are kept', () async {
    file('one.md').writeAsStringSync('one');
    await start();
    texts.open!.writing!.replace(3, 3, ' mine');
    file('one.md').writeAsStringSync('one theirs');
    await texts.look();
    await texts.flush();
    expect(file('one.md').readAsStringSync(), 'one mine');
    expect(file('one (other version).md').readAsStringSync(), 'one theirs');
    expect(texts.notice, contains('other version'));
  });

  test('a file that was removed comes back with the next edit', () async {
    file('one.md').writeAsStringSync('one');
    await start();
    file('one.md').deleteSync();
    await texts.look();
    expect(texts.open, isNotNull);
    texts.open!.writing!.replace(0, 0, 'x');
    await texts.flush();
    expect(file('one.md').readAsStringSync(), 'xone');
    expect(texts.notice, contains('removed'));
  });

  test('a file that is not text is left alone', () async {
    file('bad.md').writeAsBytesSync([0xFF, 0xFE, 0x00]);
    file('good.md').writeAsStringSync('good');
    await start();
    expect(texts.found.length, 1);
    expect(texts.notice, contains('bad.md'));
    expect(file('bad.md').readAsBytesSync(), [0xFF, 0xFE, 0x00]);
  });

  test('a new text gets a name that Windows accepts', () async {
    await start();
    await texts.create('¿Qué es: esto?');
    expect(file('¿Qué es esto.md').readAsStringSync(), '# ¿Qué es: esto?\n\n');
    expect(texts.open!.title, '¿Qué es: esto?');
    expect(fileNameFor('con'), 'con text');
    expect(fileNameFor('...'), 'Untitled');
  });

  test('searching finds titles first, without accents', () async {
    file('a.md').writeAsStringSync('# Uno\n\nSobre la atención y el margen.');
    file('b.md').writeAsStringSync('# La atención\n\nx');
    file('c.notes.md').writeAsStringSync('atención');
    await start();
    texts.words = 'atencion';
    expect(texts.found.map((f) => f.entry.title), ['La atención', 'Uno']);
    expect(texts.found.last.excerpt, contains('atención'));
  });

  test('a new title goes into the links of the whole folder', () async {
    file('one.md').writeAsStringSync('# One\n\nSee [[One]].');
    file('two.md')
        .writeAsStringSync('[[one|the first]], [[One]] and `[[One]]`');
    file('three.md').writeAsStringSync('One\r\n');
    await start();
    final one = texts.linked('ONE')!;
    expect(texts.linkedFrom(one).single.entry.title, 'two');
    texts.choose(one);
    one.writing!.replace(2, 5, 'First: a start');
    await texts.settle();
    expect(
      file('two.md').readAsStringSync(),
      '[[First: a start|the first]], [[First: a start]] and `[[One]]`',
    );
    expect(file('one.md').readAsStringSync(), contains('[[First: a start]]'));
    expect(file('three.md').readAsStringSync(), 'One\r\n');
    expect(texts.notice, contains('two'));
  });

  test(
    'exporting all leads from file to file and overwrites nothing',
    () async {
      file('a b.md').writeAsStringSync('# A\n\n[[B]] ##x##');
      Directory(p.join(folder.path, 'in')).createSync();
      file('in/b.md').writeAsStringSync('# B\n\n[[A]]');
      await start();
      final all = texts.exportAll();
      expect(all['a b.md'], '# A\n\n[B](in/b.md) x');
      expect(all[p.join('in', 'b.md')], '# B\n\n[A](../a%20b.md)');
      final out = Directory.systemTemp.createTempSync('export');
      addTearDown(() => out.deleteSync(recursive: true));
      final first = await writeToNewFolder(out.path, 'Out', all);
      final second = await writeToNewFolder(out.path, 'Out', all);
      expect(first.path, isNot(second.path));
      expect(File(p.join(second.path, 'in', 'b.md')).existsSync(), isTrue);
    },
  );
}
