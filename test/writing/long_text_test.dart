import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/design/theme.dart';
import 'package:gr0weth/writing/writing_area.dart';
import 'package:gr0weth/writing/writing_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../tool/long_text.dart';

/// The real measure is tool/long_text.dart, in a release build on Windows. This
/// one notices when an edit costs as much as the whole text again.
void main() {
  testWidgets('a letter in 50,000 words costs little', (t) async {
    final text = WritingController(longText(50000));
    final focus = FocusNode();
    addTearDown(text.dispose);
    addTearDown(focus.dispose);
    final opening = Stopwatch()..start();
    await t.pumpWidget(
      MaterialApp(
        theme: appTheme(Brightness.light),
        home: WritingArea(
          controller: text,
          focusNode: focus,
          label: 'text',
          blinks: false,
        ),
      ),
    );
    opening.stop();
    focus.requestFocus();
    text.select(TextSelection.collapsed(offset: text.length ~/ 2));
    await t.pump();
    final times = <int>[];
    for (var i = 0; i < 40; i++) {
      final watch = Stopwatch()..start();
      text.replaceSelection('x');
      await t.pump();
      times.add(watch.elapsedMicroseconds);
    }
    times.sort();
    final middle = times[times.length ~/ 2] / 1000;
    // ignore: avoid_print
    print('opening ${opening.elapsedMilliseconds} ms, a letter $middle ms');
    expect(middle, lessThan(opening.elapsedMilliseconds / 5));
  });
}
