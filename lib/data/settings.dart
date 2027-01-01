import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'model_api.dart';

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
  String? get books => _string('books');

  /// The folders of books to look in, or none for all of them.
  List<String> get shelves => switch (_values['shelves']) {
    final List<dynamic> paths => [...paths.whereType<String>()],
    _ => const [],
  };

  /// Whether the books are to be found by meaning too.
  bool get byMeaning => _values['by_meaning'] == true;

  /// Whether the scanned books are to be read.
  bool get readsScans => _values['reads_scans'] == true;

  String? _string(String name) => switch (_values[name]) {
    final String value => value,
    _ => null,
  };

  /// The service the user chose for the assistant. Its key is not in here.
  Place? get place {
    final service = Service.values.asNameMap()[_string('service')];
    final model = _string('model');
    if (service == null || model == null) return null;
    return (
      service: service,
      address: service.hasAddress
          ? _string('address') ?? service.address
          : service.address,
      model: model,
    );
  }

  void rememberPlace(Place place) {
    _values['service'] = place.service.name;
    _values['address'] = place.address;
    _values['model'] = place.model;
    _save();
  }

  void remember({
    String? folder,
    String? lastText,
    String? books,
    bool? byMeaning,
    bool? readsScans,
    List<String>? shelves,
  }) {
    if (folder != null) _values['folder'] = folder;
    if (lastText != null) _values['last_text'] = lastText;
    if (books != null) _values['books'] = books;
    if (shelves != null) _values['shelves'] = shelves;
    if (readsScans != null) _values['reads_scans'] = readsScans;
    if (byMeaning != null) _values['by_meaning'] = byMeaning;
    _save();
  }

  /// Losing what is remembered must never stop the user from writing.
  void _save() {
    try {
      _file.parent.createSync(recursive: true);
      _file.writeAsStringSync(jsonEncode(_values));
    } on FileSystemException {
      return;
    }
  }
}
