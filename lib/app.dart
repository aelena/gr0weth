import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_name.dart';
import 'data/settings.dart';
import 'data/spelling.dart';
import 'design/theme.dart';
import 'features/spelling_controller.dart';
import 'features/texts_controller.dart';
import 'ui/writing_screen.dart';

class WritingApp extends StatefulWidget {
  const WritingApp({super.key, required this.settings});

  final Settings settings;

  @override
  State<WritingApp> createState() => _WritingAppState();
}

class _WritingAppState extends State<WritingApp> {
  late final _texts = TextsController(widget.settings);
  late final _spelling = switch (Spelling.ofSystem()) {
    final spelling? => SpellingController(spelling),
    null => null,
  };

  /// A phone or tablet gives the app a folder of its own instead.
  static final _choosesFolder = switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => false,
    _ => true,
  };

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    String? own;
    if (!_choosesFolder) {
      final documents = await getApplicationDocumentsDirectory();
      own = p.join(documents.path, 'Texts');
      await Directory(own).create(recursive: true);
    }
    await _texts.start(fallback: own);
  }

  Future<void> _chooseFolder() async {
    final folder = await FilePicker.pickDirectory();
    if (folder != null) await _texts.openFolder(folder.toFilePath());
  }

  @override
  void dispose() {
    _texts.dispose();
    _spelling?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: appTheme(Brightness.light),
    darkTheme: appTheme(Brightness.dark),
    // A long text would be laid out again for every step between two themes.
    themeAnimationDuration: Duration.zero,
    home: WritingScreen(
      texts: _texts,
      spelling: _spelling,
      onChooseFolder: _choosesFolder ? _chooseFolder : null,
    ),
  );
}
