import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/design/theme.dart';
import 'package:gr0weth/writing/writing_area.dart';
import 'package:gr0weth/writing/writing_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../tool/long_text.dart';

void main() {
  late WritingController text;
  late FocusNode focus;

  Future<void> show(WidgetTester t, String content) async {
    text = WritingController(content);
    focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 560,
              child: WritingArea(
                controller: text,
                focusNode: focus,
                label: 'text',
                blinks: false,
              ),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await t.pump();
  }

  Map<String, dynamic>? told;
  var now = TextEditingValue.empty;

  /// What a system's keyboard does: it changes the text it was last given.
  Future<void> keyboard(
    WidgetTester t,
    String letters, {
    TextRange composing = TextRange.empty,
  }) async {
    // The app says something only when it knows better than the keyboard.
    if (!identical(t.testTextInput.editingState, told)) {
      told = t.testTextInput.editingState;
      now = TextEditingValue.fromJSON(told!);
    }
    final at = now.selection;
    t.testTextInput.updateEditingValue(
      now = TextEditingValue(
        text: now.text.replaceRange(at.start, at.end, letters),
        selection: TextSelection.collapsed(offset: at.start + letters.length),
        composing: composing,
      ),
    );
    await t.pump();
  }

  Future<void> press(
    WidgetTester t,
    LogicalKeyboardKey key, {
    bool control = false,
    bool shift = false,
  }) async {
    if (control) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(key);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (control) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
  }

  final windows = TargetPlatformVariant.only(TargetPlatform.windows);

  testWidgets('typing, Enter and the same letter twice', (t) async {
    await show(t, 'one\ntwo');
    text.select(const TextSelection.collapsed(offset: 7));
    await t.pump();
    for (final letter in ['o', 'o', '\n', 'x']) {
      await keyboard(t, letter);
    }
    expect(text.text, 'one\ntwooo\nx');
    expect(text.selection, const TextSelection.collapsed(offset: 11));
  }, variant: windows);

  testWidgets('a letter before one that is the same stays before it', (
    t,
  ) async {
    await show(t, 'aab');
    text.select(const TextSelection.collapsed(offset: 1));
    await t.pump();
    await keyboard(t, 'a');
    expect(text.text, 'aaab');
    expect(text.selection, const TextSelection.collapsed(offset: 2));
  }, variant: windows);

  testWidgets('the keyboard is given a few lines, not the whole text', (
    t,
  ) async {
    await show(t, longText(5000));
    text.select(TextSelection.collapsed(offset: text.length ~/ 2));
    await t.pump();
    final given = t.testTextInput.editingState!['text'] as String;
    expect(given.length, lessThan(1000));
    final before = text.text;
    final at = text.selection.start;
    await keyboard(t, 'ñ');
    expect(text.text, before.replaceRange(at, at, 'ñ'));
  }, variant: windows);

  testWidgets('an accent put together from two keys', (t) async {
    await show(t, 'caf');
    text.select(const TextSelection.collapsed(offset: 3));
    await t.pump();
    await keyboard(t, '´', composing: const TextRange(start: 3, end: 4));
    expect(text.composing, const TextRange(start: 3, end: 4));
    t.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: 'café',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    await t.pump();
    expect(text.text, 'café');
    text.undo();
    expect(text.text, 'caf');
  }, variant: windows);

  testWidgets('keys that delete', (t) async {
    await show(t, 'one two\n👩‍👩‍👧');
    text.select(TextSelection.collapsed(offset: text.length));
    await t.pump();
    await press(t, LogicalKeyboardKey.backspace);
    expect(text.text, 'one two\n');
    await press(t, LogicalKeyboardKey.backspace);
    expect(text.text, 'one two');
    await press(t, LogicalKeyboardKey.backspace, control: true);
    expect(text.text, 'one ');
    await press(t, LogicalKeyboardKey.home);
    await press(t, LogicalKeyboardKey.delete);
    expect(text.text, 'ne ');
    await press(t, LogicalKeyboardKey.keyZ, control: true);
    expect(text.text, 'one ');
  }, variant: windows);

  testWidgets('arrows, over paragraphs and with Shift', (t) async {
    await show(t, 'one two\n\nthree');
    await press(t, LogicalKeyboardKey.arrowRight, control: true);
    expect(text.selection.extentOffset, 3);
    await press(t, LogicalKeyboardKey.arrowDown);
    expect(text.selection.extentOffset, 8);
    await press(t, LogicalKeyboardKey.arrowDown);
    // Back to about the same place from left to right.
    expect(text.selection.extentOffset, inInclusiveRange(11, 13));
    await press(t, LogicalKeyboardKey.arrowUp);
    await press(t, LogicalKeyboardKey.arrowUp);
    expect(text.selection.extentOffset, 3);
    await press(t, LogicalKeyboardKey.end, shift: true);
    expect(text.selection, const TextSelection(baseOffset: 3, extentOffset: 7));
    await press(t, LogicalKeyboardKey.arrowLeft);
    expect(text.selection, const TextSelection.collapsed(offset: 3));
  }, variant: windows);

  testWidgets('down goes through the rows of one paragraph', (t) async {
    await show(t, '${longText(45)}\n\nend');
    final seen = <int>[0];
    for (var i = 0; i < 12 && seen.last < text.length; i++) {
      await press(t, LogicalKeyboardKey.arrowDown);
      if (text.selection.extentOffset == seen.last) break;
      expect(text.selection.extentOffset, greaterThan(seen.last));
      seen.add(text.selection.extentOffset);
    }
    expect(seen.length, greaterThan(4));
    expect(text.selection.extentOffset, text.length);
  }, variant: windows);

  testWidgets('cut, paste and select all', (t) async {
    String? kept;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          kept = (call.arguments as Map)['text'] as String;
        }
        return call.method == 'Clipboard.getData' ? {'text': kept} : null;
      },
    );
    await show(t, 'one\ntwo');
    await press(t, LogicalKeyboardKey.keyA, control: true);
    await press(t, LogicalKeyboardKey.keyX, control: true);
    expect(text.text, '');
    await press(t, LogicalKeyboardKey.keyV, control: true);
    await press(t, LogicalKeyboardKey.keyV, control: true);
    expect(text.text, 'one\ntwoone\ntwo');
  }, variant: windows);

  testWidgets('Ctrl+B makes the selection bold', (t) async {
    await show(t, 'one two');
    text.select(const TextSelection(baseOffset: 4, extentOffset: 7));
    await t.pump();
    await press(t, LogicalKeyboardKey.keyB, control: true);
    expect(text.text, 'one **two**');
  }, variant: windows);

  testWidgets('the mouse places the caret, drags and takes a word', (t) async {
    await show(t, 'one two three\n\nfour');
    final corner = t.getTopLeft(find.byType(WritingArea));
    final start = corner + const Offset(2, 12);
    await t.tapAt(start, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(seconds: 1));
    expect(text.selection, const TextSelection.collapsed(offset: 0));

    final drag = await t.startGesture(start, kind: PointerDeviceKind.mouse);
    await t.pump();
    await drag.moveBy(const Offset(10, 20));
    await drag.moveBy(const Offset(290, 50));
    await drag.up();
    await t.pump(const Duration(seconds: 1));
    expect(
      text.selection,
      TextSelection(baseOffset: 0, extentOffset: text.length),
    );

    final word = corner + const Offset(45, 12);
    await t.tapAt(word, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 50));
    await t.tapAt(word, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(seconds: 1));
    expect(text.textIn(text.selection.start, text.selection.end), 'two');
  }, variant: windows);

  testWidgets('the caret stays on screen', (t) async {
    await show(t, longText(3000));
    await press(t, LogicalKeyboardKey.end, control: true);
    await t.pump();
    final scroll = t.state<ScrollableState>(find.byType(Scrollable)).position;
    expect(scroll.pixels, greaterThan(scroll.maxScrollExtent - 200));
    await press(t, LogicalKeyboardKey.home, control: true);
    await t.pump();
    expect(scroll.pixels, 0);
  }, variant: windows);

  testWidgets('a screen reader finds a text field', (t) async {
    final handle = t.ensureSemantics();
    await show(t, 'one\ntwo');
    expect(
      t.getSemantics(find.bySemanticsLabel('text')),
      isSemantics(isTextField: true, isFocused: true, value: 'one'),
    );
    handle.dispose();
  });
}
