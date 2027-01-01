import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app_name.dart';
import 'data/export.dart';
import 'data/secrets.dart';
import 'data/settings.dart';
import 'data/spelling.dart';
import 'data/text_folder.dart';
import 'design/theme.dart';
import 'features/assistant_controller.dart';
import 'features/spelling_controller.dart';
import 'features/texts_controller.dart';
import 'ui/writing_screen.dart';
import 'writing/marks.dart';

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

  late final _assistant = AssistantController(
    widget.settings,
    const SystemSecrets(),
  );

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

  /// Asks where to, and writes clean Markdown there.
  Future<void> _export({required bool isWhole}) async {
    final waiting = _texts.open!.marks.where((m) => m.kind == MarkKind.check);
    final all = _texts.marks.where((one) => one.$2.kind == MarkKind.check);
    final unchecked = isWhole ? all.length : waiting.length;
    final warning = unchecked == 0
        ? ''
        : ' $unchecked ${unchecked == 1 ? 'thing is' : 'things are'} '
              'still marked to check.';
    try {
      if (isWhole) {
        final parent = await FilePicker.pickDirectory();
        if (parent == null) return;
        final day = DateTime.now().toIso8601String().substring(0, 10);
        final folder = await writeToNewFolder(
          parent.toFilePath(),
          '$appName $day',
          _texts.exportAll(),
        );
        _texts.say('Exported to ${folder.path}.$warning');
        return;
      }
      final place = await FilePicker.saveFile(
        fileName: '${fileNameFor(_texts.open!.title)}.md',
        bytes: utf8.encode(_texts.exportOpen()),
      );
      if (place != null) _texts.say('Exported.$warning');
    } on FileSystemException catch (error) {
      _texts.say('Not exported: ${error.osError?.message ?? error.message}');
    }
  }

  @override
  void dispose() {
    _assistant.dispose();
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
      assistant: _assistant,
      onChooseFolder: _choosesFolder ? _chooseFolder : null,
      onExport: _choosesFolder ? _export : null,
    ),
  );
}
