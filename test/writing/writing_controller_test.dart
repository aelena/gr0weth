import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/writing/writing_controller.dart';

void type(WritingController c, String letters) {
  for (final letter in letters.split('')) {
    letter == '\n' ? c.newLine() : c.replaceSelection(letter);
  }
}

void main() {
  test('gives back what it was given, to the letter', () {
    for (final text in [
      '',
      '\n',
      'a\n\n',
      '  a \n\tb\n\n\n',
      '# á\n— 𝒳 👩‍👩‍👧',
    ]) {
      expect(WritingController(text).text, text);
    }
  });

  test('random edits are the same as on one long string', () {
    final random = Random(7);
    const pieces = ['a', '\n', '```\n', 'two words', '', '\n\n- x', '##b##'];
    final c = WritingController('one\n\ntwo\n```\nthree\n```\nfour');
    var plain = c.text;
    final steps = [plain];
    for (var i = 0; i < 600; i++) {
      final a = random.nextInt(plain.length + 1);
      final b = min(plain.length, a + random.nextInt(6));
      final piece = pieces[random.nextInt(pieces.length)];
      plain = plain.replaceRange(a, b, piece);
      c.replace(a, b, piece);
      steps.add(plain);
      expect(c.text, plain);
      expect(c.length, plain.length);
      // Working it out from the start gives the same code blocks.
      final fresh = WritingController(plain);
      expect(c.lines.map((l) => l.isCode), fresh.lines.map((l) => l.isCode));
      final at = random.nextInt(plain.length + 1);
      expect(c.textIn(0, at), plain.substring(0, at));
    }
    while (c.canUndo) {
      c.undo();
    }
    expect(c.text, steps.first);
    while (c.canRedo) {
      c.redo();
    }
    expect(c.text, steps.last);
  });

  test('an edit leaves the other lines as they are', () {
    final c = WritingController('one\ntwo\nthree');
    final before = c.lines;
    c.replace(5, 5, 'x');
    expect(identical(c.lines[0], before[0]), isTrue);
    expect(identical(c.lines[2], before[2]), isTrue);
  });

  test('undo takes back a word, not a letter', () {
    final c = WritingController();
    type(c, 'one two');
    c.undo();
    expect(c.text, 'one');
    c.undo();
    expect(c.text, '');
    c.redo();
    expect(c.text, 'one');
  });

  test('Enter goes on with a list, and ends it on an empty entry', () {
    final c = WritingController();
    type(c, '- a\nb\n\nc');
    expect(c.text, '- a\n- b\nc');
  });

  test('a mark goes around the selection and off again', () {
    final c = WritingController('one two');
    c.select(const TextSelection(baseOffset: 4, extentOffset: 7));
    c.toggleMark('##');
    expect(c.text, 'one ##two##');
    c.toggleMark('##');
    expect(c.text, 'one two');
  });

  test('Windows line ends become plain ones when pasted', () {
    final c = WritingController();
    c.replaceSelection('a\r\nb');
    expect(c.text, 'a\nb');
  });
}
