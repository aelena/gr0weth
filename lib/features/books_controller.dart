import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../data/book_index.dart';
import '../data/passages.dart';
import '../data/settings.dart';

/// The folder of the user's books, and how far the reading of them is.
class BooksController extends ChangeNotifier implements PassageSource {
  BooksController(this._settings, this._index);

  final Settings _settings;
  final BookIndex _index;

  BookReading? _reading;
  BookStep? _step;
  BookCount? _count;
  String? _trouble;
  var _isReading = false;
  var _isGone = false;

  String? get folder => _settings.books;
  bool get isReading => _isReading;

  /// Null when nothing new was found to read.
  BookStep? get step => _step;
  BookCount? get count => _count;
  String? get trouble => _trouble;

  Future<void> choose(String folder) async {
    if (_isReading) return;
    _settings.remember(books: folder);
    await read();
  }

  /// Takes in what is new in the folder. What was read before stays as it is,
  /// so this can be stopped and go on another day.
  Future<void> read() async {
    final folder = this.folder;
    if (folder == null || _isReading) return;
    _isReading = true;
    _trouble = null;
    _tell();
    try {
      _count = await _index.count();
      _tell();
      if (_isGone) return;
      _count = await _index.read(
        folder,
        onStart: (reading) => _reading = reading,
        onStep: (step) {
          _step = step;
          _tell();
        },
      );
    } on FileSystemException {
      _trouble = 'The folder of the books cannot be reached.';
    } on SqliteException {
      _trouble = 'The index of the books cannot be written.';
    } finally {
      _isReading = false;
      _reading = null;
      _step = null;
      _tell();
    }
  }

  @visibleForTesting
  void show(BookCount count, BookStep step) {
    _isReading = true;
    _count = count;
    _step = step;
    notifyListeners();
  }

  void stop() => _reading?.stop();

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) async => folder == null ? const [] : _index.search(query, limit: limit);

  void _tell() {
    if (!_isGone) notifyListeners();
  }

  @override
  void dispose() {
    _isGone = true;
    stop();
    super.dispose();
  }
}
