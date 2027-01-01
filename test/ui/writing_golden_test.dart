import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/design/theme.dart';
import 'package:gr0weth/samples.dart';
import 'package:gr0weth/ui/writing_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (size, name) in const [
    (Size(1440, 900), 'wide'),
    (Size(390, 844), 'phone'),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('the writing screen, $name, ${brightness.name}', (t) async {
        t.view
          ..physicalSize = size * 2
          ..devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: appTheme(brightness),
            home: WritingScreen(texts: sampleTexts(), blinks: false),
          ),
        );
        await t.pumpAndSettle();
        await expectLater(
          find.byType(WritingScreen),
          matchesGoldenFile('goldens/writing_${name}_${brightness.name}.png'),
        );
      });
    }
  }

  testWidgets('only the text is left while typing', (t) async {
    t.view
      ..physicalSize = const Size(2880, 1800)
      ..devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: appTheme(Brightness.light),
        home: WritingScreen(texts: sampleTexts(), blinks: false),
      ),
    );
    await t.tapAt(const Offset(700, 190));
    await t.pump(const Duration(seconds: 1));
    final value = t.testTextInput.editingState!;
    final text = value['text'] as String;
    final at = value['selectionBase'] as int;
    t.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text.replaceRange(at, at, ' y'),
        selection: TextSelection.collapsed(offset: at + 2),
      ),
    );
    await t.pumpAndSettle();
    await expectLater(
      find.byType(WritingScreen),
      matchesGoldenFile('goldens/writing_quiet_light.png'),
    );
  });
}
