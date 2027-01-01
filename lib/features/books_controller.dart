import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' show SqliteException;

import '../data/book_index.dart';
import '../data/book_text.dart';
import '../data/meaning.dart';
import '../data/page_reader.dart';
import '../data/passages.dart';
import '../data/settings.dart';

/// What is being done with the books.
enum BookWork { reading, scans, meaning }

/// The folder of the user's books, and how far the reading of them is.
class BooksController extends ChangeNotifier implements PassageSource {
  BooksController(this._settings, this._index);

  final Settings _settings;
  final BookIndex _index;

  BookReading? _reading;
  BookStep? _step;
  BookCount? _count;
  String? _trouble;
  BookWork? _work;
  var _wasStopped = false;
  double? _fetched;
  MeaningTrouble? _meaningTrouble;
  ({Stopwatch time, int done})? _begun;
  var _isGone = false;

  String? get folder => _settings.books;
  BookWork? get work => _work;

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

  /// Whether there are scanned books that this computer could read.
  bool get hasScans =>
      _index.reader != null &&
      (_count?.troubles.any(
            (one) =>
                one.trouble == BookTrouble.noText &&
                one.path.toLowerCase().endsWith('.pdf'),
          ) ??
          false);

  MeaningTrouble? get meaningTrouble => _meaningTrouble;

  /// How much of the model is there, while it is being fetched.
  double? get fetched => _fetched;

  /// How long the rest takes at the pace so far.
  Duration? get left {
    final (begun, step) = (_begun, _step);
    if (_work != BookWork.meaning || begun == null || step == null) return null;
    final own = step.done - begun.done;
    if (own < 40) return null;
    return begun.time.elapsed * ((step.all - step.done) / own);
  }

  String? get trouble => _trouble;

  Future<void> choose(String folder) async {
    if (_work != null) return;
    _settings.remember(books: folder);
    await read();
  }

  /// Takes in what is new in the folder. What was read before stays as it is,
  /// so this can be stopped and go on another day.
  Future<void> read() async {
    final folder = this.folder;
    if (folder == null || _work != null) return;
    _wasStopped = false;
    await _do(BookWork.reading, () async {
      _count = await _index.count();
      _tell();
      if (_isGone) return _count!;
      return _index.read(folder, onStart: _started, onStep: _stepped);
    });
    if (_settings.readsScans && !_wasStopped && hasScans) await readScans();
    if (_settings.byMeaning && !_wasStopped) await understand();
  }

  /// Makes out the words of the scanned books, now and after every later
  /// reading, until the user stops it.
  Future<void> readScans() async {
    final folder = this.folder;
    if (folder == null || _work != null || _isGone) return;
    _settings.remember(readsScans: true);
    await _do(
      BookWork.scans,
      () => _index.readScans(folder, onStart: _started, onStep: _stepped),
    );
  }

  /// Asks the model about the passages that it has not seen yet, now and after
  /// every later reading, until the user stops it.
  Future<void> understand() async {
    if (folder == null || _work != null || _isGone || _fetched != null) return;
    _settings.remember(byMeaning: true);
    _meaningTrouble = null;
    await _do(
      BookWork.meaning,
      () => _index.understand(onStart: _started, onStep: _stepped),
    );
  }

  void _started(BookReading reading) => _reading = reading;

  void _stepped(BookStep step) {
    _begun ??= (time: Stopwatch()..start(), done: step.done);
    _step = step;
    _tell();
  }

  Future<void> _do(BookWork work, Future<BookCount> Function() act) async {
    _work = work;
    _trouble = null;
    _tell();
    try {
      _count = await act();
    } on MeaningException catch (error) {
      _meaningTrouble = error.trouble;
      await _countAgain();
    } on NoPageReader {
      _trouble =
          'This computer reads no scans in your languages. Add the text '
          'recognition of a language in its settings.';
    } on FileSystemException {
      _trouble = 'The folder of the books cannot be reached.';
    } on SqliteException {
      _trouble = 'The index of the books cannot be written.';
    } finally {
      _work = null;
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
  void show(BookCount count, BookWork work, BookStep step) {
    _work = work;
    _count = count;
    _step = step;
    notifyListeners();
  }

  void stop() {
    _wasStopped = true;
    // So that it does not begin by itself at the next start.
    if (!_isGone) {
      if (_work == BookWork.meaning) _settings.remember(byMeaning: false);
      if (_work == BookWork.scans) _settings.remember(readsScans: false);
    }
    _reading?.stop();
  }

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) async {
    if (folder == null) return const [];
    var about = const <Direction>[];
    if ((_count?.understood ?? 0) > 0 || _work == BookWork.meaning) {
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

  /// The link [address] to a book, with the place of its file on this computer,
  /// so that Scholion can offer to add a book that it does not have. Only for
  /// opening it: a text keeps the link without the place.
  Future<Uri> withFile(Uri address) async {
    final folder = this.folder;
    if (folder == null || !address.isScheme('scholion')) return address;
    try {
      final book = address.queryParameters['book'];
      final file = book == null ? null : await _index.fileOf(book, folder);
      if (file == null) return address;
      return Uri.parse(
        '$address&file=${Uri.encodeComponent(p.absolute(file))}',
      );
    } on Exception {
      // The link opens without it as well.
      return address;
    } on ArgumentError {
      return address;
    }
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
