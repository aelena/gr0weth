import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../data/book_index.dart';
import '../data/meaning.dart';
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
  var _isUnderstanding = false;
  var _wasStopped = false;
  double? _fetched;
  MeaningTrouble? _meaningTrouble;
  ({Stopwatch time, int done})? _begun;
  var _isGone = false;

  String? get folder => _settings.books;
  bool get isReading => _isReading;

  /// Null when nothing new was found to read.
  BookStep? get step => _step;
  BookCount? get count => _count;

  /// The folders that quotes are looked for in. None means everywhere.
  List<String> get chosen {
    final there = _count?.shelves.map((shelf) => shelf.path).toSet();
    return [
      for (final path in _settings.shelves)
        if (there?.contains(path) ?? true) path,
    ];
  }

  void toggle(String shelf) {
    final now = chosen;
    if (!now.remove(shelf)) now.add(shelf);
    _settings.remember(shelves: now);
    _tell();
  }

  /// Whether the model is asked what the passages are about just now.
  bool get isUnderstanding => _isUnderstanding;
  MeaningTrouble? get meaningTrouble => _meaningTrouble;

  /// How much of the model is there, while it is being fetched.
  double? get fetched => _fetched;

  /// How long the rest takes at the pace so far.
  Duration? get left {
    final (begun, step) = (_begun, _step);
    if (!_isUnderstanding || begun == null || step == null) return null;
    final own = step.done - begun.done;
    if (own < 40) return null;
    return begun.time.elapsed * ((step.all - step.done) / own);
  }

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
    _wasStopped = false;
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
    if (_settings.byMeaning && !_wasStopped) await understand();
  }

  /// Asks the model about the passages that it has not seen yet, now and after
  /// every later reading, until the user stops it.
  Future<void> understand() async {
    if (folder == null || _isReading || _isGone || _fetched != null) return;
    _settings.remember(byMeaning: true);
    _isReading = true;
    _isUnderstanding = true;
    _meaningTrouble = null;
    _tell();
    try {
      _count = await _index.understand(
        onStart: (reading) => _reading = reading,
        onStep: (step) {
          _begun ??= (time: Stopwatch()..start(), done: step.done);
          _step = step;
          _tell();
        },
      );
    } on MeaningException catch (error) {
      _meaningTrouble = error.trouble;
      await _countAgain();
    } on SqliteException {
      _trouble = 'The index of the books cannot be written.';
    } finally {
      _isReading = false;
      _isUnderstanding = false;
      _reading = null;
      _step = null;
      _begun = null;
      _tell();
    }
  }

  Future<void> _countAgain() async {
    try {
      _count = await _index.count();
    } on SqliteException {
      // The last count stands.
    }
  }

  /// Fetches the model and goes on with it.
  Future<void> fetchModel() async {
    if (_fetched != null) return;
    _fetched = 0;
    _meaningTrouble = null;
    _tell();
    var isThere = false;
    try {
      await _index.meaning.fetchModel((part) {
        _fetched = part;
        _tell();
      });
      isThere = true;
    } on MeaningException catch (error) {
      _meaningTrouble = error.trouble;
    } finally {
      _fetched = null;
      _tell();
    }
    if (isThere) await understand();
  }

  @visibleForTesting
  void show(BookCount count, BookStep step) {
    _isReading = true;
    _isUnderstanding = step.name.isEmpty;
    _count = count;
    _step = step;
    notifyListeners();
  }

  void stop() {
    _wasStopped = true;
    // So that it does not begin by itself at the next start.
    if (_isUnderstanding && !_isGone) _settings.remember(byMeaning: false);
    _reading?.stop();
  }

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) async {
    if (folder == null) return const [];
    var about = const <Direction>[];
    if ((_count?.understood ?? 0) > 0 || _isUnderstanding) {
      try {
        about = await _index.meaning.ofQueries(partsToFind(query));
      } on MeaningException catch (error) {
        // The words are there without it.
        _meaningTrouble = error.trouble;
        _tell();
      }
    }
    return _index.searchAlso(query, about, shelves: chosen, limit: limit);
  }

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
