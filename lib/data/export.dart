import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Writes [files] into a new folder in [parent], so that nothing there is
/// overwritten, and returns it. The keys are paths inside the new folder.
Future<Directory> writeToNewFolder(
  String parent,
  String name,
  Map<String, String> files,
) async {
  var folder = Directory(p.join(parent, name));
  for (var number = 2; await folder.exists(); number++) {
    folder = Directory(p.join(parent, '$name ($number)'));
  }
  for (final MapEntry(key: path, value: content) in files.entries) {
    final file = File(p.join(folder.path, path));
    await file.parent.create(recursive: true);
    await file.writeAsString(content, encoding: utf8, flush: true);
  }
  return folder;
}
