import 'package:material_ui/material_ui.dart';

import 'app_name.dart';
import 'design/theme.dart';
import 'samples.dart';
import 'ui/writing_screen.dart';

class WritingApp extends StatelessWidget {
  const WritingApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    // A long text would be laid out again for every step between two themes.
    themeAnimationDuration: Duration.zero,
    home: WritingScreen(texts: sampleTexts()),
  );
}
