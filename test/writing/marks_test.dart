import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/writing/marks.dart';
import 'package:gr0weth/writing/writing_controller.dart';

void main() {
  test('marks are told apart from headings, code and punctuation', () {
    const none = [
      '## Title',
      '## Title ##',
      '### Title ###',
      '¿¿cómo??',
      'what?? and then??',
      '100%% of 5%%',
      '`##code##`',
      '```\n##code##\n```',
      r'\##not##',
      '## ##',
      '####',
    ];
    for (final text in none) {
      expect(marksIn(text), isEmpty, reason: text);
    }
    const one = {
      '##a b##': 'a b',
      '## Title with ##one##': 'one',
      '(##a##), b': 'a',
      '??Is it??? no': 'Is it?',
      '- %%a `b` c%%': 'a `b` c',
      '##a # b##': 'a # b',
    };
    for (final MapEntry(key: text, value: words) in one.entries) {
      expect(marksIn(text).firstOrNull?.words, words, reason: text);
    }
  });

  test('the export holds no marks, no notes and ordinary links', () {
    String clean(String text) =>
        cleanMarkdown(text, addressOf: (t) => t == 'Two' ? 'Two.md' : null);
    expect(clean('## T\n\n##a ??b?? c## d.'), '## T\n\na b c d.');
    expect(clean('a %%note%% b %%n%%.\n'), 'a b.\n');
    expect(clean('a\n\n%%note%%\n\nb'), 'a\n\nb');
    expect(clean('%%see [[Two]] ##x##%%\n\nb'), 'b');
    expect(
      clean('[[Two]], [[Two|2]], [[No]]'),
      '[Two](Two.md), [2](Two.md), No',
    );
    expect(clean('```\n%%a%%\n```'), '```\n%%a%%\n```');
  });

  test('a mark is set on a sentence, taken away, and a note made', () {
    final text = WritingController('- One. Two words. Three');
    void at(int start, [int? end]) => text.select(
      TextSelection(baseOffset: start, extentOffset: end ?? start),
    );
    at(10);
    text.mark(MarkKind.revise);
    expect(text.text, '- One. ##Two words.## Three');
    text.mark(MarkKind.revise);
    expect(text.text, '- One. Two words. Three');
    expect(text.selection.start, 10);
    at(7, 10);
    text.mark(MarkKind.check);
    expect(text.text, '- One. ??Two?? words. Three');
    at(text.length);
    text.mark(MarkKind.note);
    expect(text.text, endsWith('Three %%%%'));
    expect(text.selection.start, text.length - 2);
  });
}
