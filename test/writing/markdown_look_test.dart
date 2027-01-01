import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/design/tokens.dart';
import 'package:gr0weth/writing/markdown_look.dart';
import 'package:gr0weth/writing/writing_controller.dart';
import 'package:material_ui/material_ui.dart';

const colors = AppColors.light;

/// The words that stand on [color].
List<String> washed(String line, Color color) {
  final found = <String>[];
  MarkdownLook(colors)
      .spanOf(Line(line, null), hasCaret: false)
      .visitChildren((span) {
        if (span is TextSpan && span.style?.backgroundColor == color) {
          found.add(span.text!);
        }
        return true;
      });
  return found;
}

void main() {
  test('a phrase to revise is not a heading, and a heading is no phrase', () {
    expect(washed('##phrase##', colors.ochre), ['phrase']);
    expect(washed('a ##two words## b', colors.ochre), ['two words']);
    expect(washed('## Title', colors.ochre), isEmpty);
    expect(washed('## Title ##', colors.ochre), isEmpty);
    expect(washed('## Title ##phrase##', colors.ochre), ['phrase']);
    expect(washed('## ##', colors.ochre), isEmpty);
    expect(washed('### a ###', colors.ochre), isEmpty);
    expect(washed(r'\##no##', colors.ochre), isEmpty);
    expect(washed('`##no##`', colors.ochre), isEmpty);
  });

  test('a question is no doubt', () {
    expect(washed('??1492??', colors.rose), ['1492']);
    expect(washed('¿¿cómo?? dijo ¿¿quién??', colors.rose), isEmpty);
    expect(washed('¿¿cómo?? en ??1492??', colors.rose), ['1492']);
    expect(washed('What?? No??', colors.rose), isEmpty);
  });

  test('a note to oneself', () {
    expect(washed('a %%look this up%% b', colors.slate), ['look this up']);
    expect(washed('100%% of 20%%', colors.slate), isEmpty);
  });

  test('every letter stays in the text', () {
    for (final line in [
      '# a **b** ##c## ??d?? %%e%% [[f|g]] [h](i) `j` ~~k~~',
      '> q *r*',
      '- 𝒳 👩‍👩‍👧 ##ñ##',
      '',
    ]) {
      for (final hasCaret in [true, false]) {
        final span = MarkdownLook(colors)
            .spanOf(Line(line, null), hasCaret: hasCaret);
        expect(span.toPlainText(), line);
      }
    }
  });
}
