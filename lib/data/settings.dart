import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// What the app remembers between two starts. Nothing secret goes in here.
class Settings {
  Settings(this._file, this._values);

  static Future<Settings> load(String folder) async {
    final file = File(p.join(folder, 'settings.json'));
    try {
      final values = jsonDecode(await file.readAsString());
      return Settings(file, values is Map<String, dynamic> ? values : {});
    } on Exception {
      return Settings(file, {});
    }
  }

  final File _file;
  final Map<String, dynamic> _values;

  String? get folder => _string('folder');
  String? get lastText => _string('last_text');

  String? _string(String name) => switch (_values[name]) {
    final String value => value,
    _ => null,
  };

  /// Losing what is remembered must never stop the user from writing.
  void remember({String? folder, String? lastText}) {
    if (folder != null) _values['folder'] = folder;
    if (lastText != null) _values['last_text'] = lastText;
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode(_values));
    } on FileSystemException {
      return;
    }
  }
}
