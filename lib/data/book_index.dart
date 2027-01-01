import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'book_text.dart';
import 'passages.dart';
import 'plain.dart';

/// `bk_` and the first 26 characters of the hash in lowercase base32. Scholion
/// calls the same file by the same name.
String bookIdOf(List<int> hash) {
  const letters = 'abcdefghijklmnopqrstuvwxyz234567';
  final bits = hash.fold(BigInt.zero, (n, b) => (n << 8) | BigInt.from(b));
  return [
    'bk_',
    for (var i = 1; i <= 26; i++)
      letters[((bits >> (256 - 5 * i)) & BigInt.from(31)).toInt()],
  ].join();
}

/// What the index holds.
typedef BookCount = ({
  int books,
  int passages,
  List<({String path, BookTrouble trouble})> troubles,
});

typedef BookStep = ({int done, int all, String name});

/// A reading of the books that is going on.
class BookReading {
  BookReading._();

  SendPort? _worker;
  var _isOff = false;

  /// The book that is being read is finished first.
  void stop() {
    _isOff = true;
    _worker?.send(null);
  }
}

/// The words of the user's books, in a database that can be thrown away and
/// made again. The books themselves are only ever read.
class BookIndex implements PassageSource {
  BookIndex(this.path);

  final String path;

  static const _version = 1;

  static Database _open(String path) {
    Directory(p.dirname(path)).createSync(recursive: true);
    try {
      return _prepare(sqlite3.open(path));
    } on SqliteException catch (error) {
      // Only what is no database any more. Another one may just be busy.
      if (error.resultCode != 11 && error.resultCode != 26) rethrow;
      for (final end in ['', '-wal', '-shm']) {
        final file = File('$path$end');
        if (file.existsSync()) file.deleteSync();
      }
      return _prepare(sqlite3.open(path));
    }
  }

  static Database _prepare(Database db) {
    try {
      db.execute('PRAGMA busy_timeout = 10000');
      db.execute('PRAGMA journal_mode = WAL');
      db.execute('PRAGMA synchronous = NORMAL');
      if (db.userVersion == _version) return db;
      db.execute('''
        BEGIN IMMEDIATE;
        DROP TABLE IF EXISTS terms;
        DROP TABLE IF EXISTS words;
        DROP TABLE IF EXISTS passages;
        DROP TABLE IF EXISTS books;
        DROP TABLE IF EXISTS files;
        CREATE TABLE files (
          path TEXT PRIMARY KEY,
          size INTEGER NOT NULL,
          changed INTEGER NOT NULL,
          book TEXT NOT NULL,
          trouble TEXT
        );
        CREATE INDEX files_book ON files (book);
        CREATE TABLE books (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          authors TEXT NOT NULL
        );
        CREATE TABLE passages (
          id INTEGER PRIMARY KEY,
          book TEXT NOT NULL,
          place TEXT NOT NULL,
          page INTEGER,
          text TEXT NOT NULL
        );
        CREATE INDEX passages_book ON passages (book);
        CREATE VIRTUAL TABLE words USING fts5 (
          text, content = 'passages', content_rowid = 'id',
          tokenize = 'unicode61 remove_diacritics 2'
        );
        CREATE VIRTUAL TABLE terms USING fts5vocab (words, row);
        PRAGMA user_version = $_version;
        COMMIT;
      ''');
      return db;
    } on Object {
      db.close();
      rethrow;
    }
  }

  static T _with<T>(String path, T Function(Database db) use) {
    final db = _open(path);
    try {
      return use(db);
    } finally {
      db.close();
    }
  }

  Future<BookCount> count() {
    final path = this.path;
    return Isolate.run(() => _with(path, _count));
  }

  static BookCount _count(Database db) => (
    books: db.select('SELECT count(*) FROM books').first.values.first! as int,
    passages:
        db.select('SELECT count(*) FROM passages').first.values.first! as int,
    troubles: [
      for (final row in db.select(
        'SELECT path, trouble FROM files WHERE trouble IS NOT NULL '
        'ORDER BY path',
      ))
        (
          path: row['path'] as String,
          trouble: BookTrouble.values.byName(row['trouble'] as String),
        ),
    ],
  );

  /// Brings the index up to date with the books in [folder], on another
  /// isolate. Only what is new or changed is read.
  Future<BookCount> read(
    String folder, {
    required void Function(BookStep step) onStep,
    void Function(BookReading reading)? onStart,
  }) async {
    final reading = BookReading._();
    onStart?.call(reading);
    final port = ReceivePort();
    final steps = port.listen((message) {
      if (message is SendPort) {
        reading._worker = message;
        if (reading._isOff) message.send(null);
      } else if (message is BookStep) {
        onStep(message);
      }
    });
    try {
      final (path, tell) = (this.path, port.sendPort);
      return await Isolate.run(() => _readAll(path, folder, tell));
    } finally {
      await steps.cancel();
      port.close();
    }
  }

  static Future<BookCount> _readAll(
    String path,
    String folder,
    SendPort tell,
  ) async {
    final orders = ReceivePort();
    var isOff = false;
    orders.listen((_) => isOff = true);
    tell.send(orders.sendPort);
    final db = _open(path);
    try {
      final (:files, :isWhole) = _booksIn(folder);
      final known = {
        for (final row in db.select('SELECT path, size, changed FROM files'))
          row['path'] as String: (row['size'] as int, row['changed'] as int),
      };
      final news = <(String, int, int)>[];
      for (final MapEntry(key: file, value: stat) in files.entries) {
        final now = (stat.size, stat.modified.millisecondsSinceEpoch);
        if (known[file] != now) news.add((file, now.$1, now.$2));
      }
      for (final (i, (file, size, changed)) in news.indexed) {
        // Lets an order to stop come in.
        await Future<void>.delayed(Duration.zero);
        if (isOff) break;
        tell.send((done: i, all: news.length, name: p.basename(file)));
        _readOne(db, folder, file, size, changed);
      }
      // With a part of the folder out of reach, nothing counts as gone.
      if (isWhole && !isOff) {
        for (final file in known.keys.where((it) => !files.containsKey(it))) {
          db.execute('DELETE FROM files WHERE path = ?', [file]);
        }
        _dropUnused(db);
      }
      return _count(db);
    } finally {
      db.close();
      orders.close();
    }
  }

  static ({Map<String, FileStat> files, bool isWhole}) _booksIn(String folder) {
    final files = <String, FileStat>{};
    var isWhole = true;
    void look(Directory at) {
      for (final one in at.listSync(followLinks: false)) {
        final name = p.basename(one.path);
        if (name.startsWith('.')) continue;
        try {
          if (one is Directory) {
            look(one);
          } else if (one is File &&
              const {
                '.epub',
                '.pdf',
              }.contains(p.extension(name).toLowerCase())) {
            // Within the folder, so that the index can move to another
            // computer, and the folders say what a book is about.
            final within = p.split(p.relative(one.path, from: folder));
            files[within.join('/')] = one.statSync();
          }
        } on FileSystemException {
          isWhole = false;
        }
      }
    }

    look(Directory(folder));
    return (files: files, isWhole: isWhole);
  }

  static void _readOne(
    Database db,
    String folder,
    String path,
    int size,
    int changed,
  ) {
    final Uint8List bytes;
    try {
      bytes = File(p.joinAll([folder, ...path.split('/')])).readAsBytesSync();
    } on FileSystemException {
      // In use, or not on this device just now. The next reading tries again.
      return;
    }
    final id = bookIdOf(sha256.convert(bytes).bytes);
    BookText? book;
    BookTrouble? trouble;
    final isThere = db.select('SELECT 1 FROM books WHERE id = ?', [id]);
    if (isThere.isEmpty) {
      try {
        book = readBook(bytes, p.basename(path));
      } on BookException catch (error) {
        trouble = error.trouble;
      }
    }
    db.execute('BEGIN IMMEDIATE');
    try {
      if (book != null) _add(db, id, book);
      db.execute('REPLACE INTO files VALUES (?, ?, ?, ?, ?)', [
        path,
        size,
        changed,
        id,
        trouble?.name,
      ]);
      db.execute('COMMIT');
    } on Object {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  static void _add(Database db, String id, BookText book) {
    db.execute('INSERT INTO books VALUES (?, ?, ?)', [
      id,
      book.title,
      book.authors.join('\n'),
    ]);
    final passage = db.prepare(
      'INSERT INTO passages (book, place, page, text) VALUES (?, ?, ?, ?)',
    );
    final words = db.prepare('INSERT INTO words (rowid, text) VALUES (?, ?)');
    try {
      for (final part in intoPassages(book.paragraphs)) {
        passage.execute([id, part.place, part.page, part.text]);
        words.execute([db.lastInsertRowId, part.text]);
      }
    } finally {
      passage.close();
      words.close();
    }
  }

  /// Takes out the books that no file stands for any more.
  static void _dropUnused(Database db) {
    final unused = db.select(
      'SELECT id FROM books WHERE id NOT IN (SELECT book FROM files)',
    );
    for (final id in [for (final row in unused) row['id'] as String]) {
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute(
          "INSERT INTO words (words, rowid, text) "
          "SELECT 'delete', id, text FROM passages WHERE book = ?",
          [id],
        );
        db.execute('DELETE FROM passages WHERE book = ?', [id]);
        db.execute('DELETE FROM books WHERE id = ?', [id]);
        db.execute('COMMIT');
      } on Object {
        db.execute('ROLLBACK');
        rethrow;
      }
    }
  }

  /// At most this many from one book, so that one cannot crowd out the others.
  static const _perBook = 3;

  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) {
    final path = this.path;
    return Isolate.run(() => _with(path, (db) => _search(db, query, limit)));
  }

  static List<({Passage passage, bool isNear})> _search(
    Database db,
    String query,
    int limit,
  ) {
    final terms = _tellingTerms(db, query);
    if (terms.isEmpty) return const [];
    final rows = db.select(
      'SELECT p.id, p.book, p.place, p.page, p.text, b.title, b.authors '
      'FROM words JOIN passages p ON p.id = words.rowid '
      'JOIN books b ON b.id = p.book '
      'WHERE words MATCH ? ORDER BY bm25(words) LIMIT ?',
      [terms.map((term) => '"$term"*').join(' OR '), limit * 8],
    );
    final perBook = <String, int>{};
    return [
      for (final row in rows)
        if ((perBook[row['book'] as String] =
                (perBook[row['book'] as String] ?? 0) + 1) <=
            _perBook)
          (
            passage: Passage(
              id: '${row['book']}/${row['id']}',
              text: nearestPart(row['text'] as String, terms),
              title: row['title'] as String,
              authors: [
                ...(row['authors'] as String)
                    .split('\n')
                    .where((name) => name.isNotEmpty),
              ],
              place: row['place'] as String,
              link: Uri.parse('scholion://open?book=${row['book']}'),
            ),
            isNear: true,
          ),
    ].take(limit).toList();
  }

  /// The beginnings of the words in [query] that say most: often there, and
  /// seldom in the books.
  static List<String> _tellingTerms(Database db, String query) {
    final times = <String, int>{};
    for (final term in wordStarts(query)) {
      times[term] = (times[term] ?? 0) + 1;
    }
    final all =
        db.select('SELECT count(*) FROM passages').first.values.first! as int;
    final among = db.prepare(
      'SELECT coalesce(sum(doc), 0) FROM terms WHERE term >= ? AND term < ?',
    );
    final weights = <String, double>{};
    try {
      for (final MapEntry(key: term, value: count) in times.entries) {
        final found =
            among.select([term, '$term\u{10FFFF}']).first.values.first! as int;
        // A word that is everywhere says nothing.
        if (found == 0 || found > math.max(20, all / 20)) continue;
        weights[term] = math.sqrt(count) * math.log(1 + all / found);
      }
    } finally {
      among.close();
    }
    final terms = [...weights.keys]
      ..sort((a, b) => weights[b]!.compareTo(weights[a]!));
    return terms.take(24).toList();
  }
}

/// How long a passage is, in words.
const _passageWords = 220;

/// Cuts a book into passages of about [_passageWords] words, never within a
/// sentence, and never across two chapters.
List<Paragraph> intoPassages(List<Paragraph> paragraphs) {
  final found = <Paragraph>[];
  final parts = <String>[];
  var count = 0;
  Paragraph? first;
  void end() {
    final from = first;
    if (from != null) {
      found.add((text: parts.join(), place: from.place, page: from.page));
    }
    parts.clear();
    count = 0;
    first = null;
  }

  for (final paragraph in paragraphs) {
    // In a PDF the place is the page, and a passage may go on to the next.
    final isNewChapter =
        paragraph.page == null && first?.place != paragraph.place;
    if (isNewChapter) end();
    for (final (i, sentence) in sentencesIn(paragraph.text).indexed) {
      final words = ' '.allMatches(sentence).length + 1;
      if (count > 0 && count + words > _passageWords) end();
      if (first != null) parts.add(i == 0 ? '\n\n' : ' ');
      first ??= paragraph;
      parts.add(sentence);
      count += words;
    }
  }
  end();
  return found;
}

final _betweenSentences = RegExp(
  r'(?<=[.!?…][»”"’)\]]*) +(?=[¿¡«“"‘(\[—–]*[\p{Lu}\p{N}])',
  unicode: true,
);

List<String> sentencesIn(String text) => text.split(_betweenSentences);

final _word = RegExp(r'[\p{L}\p{N}]{4,}', unicode: true);

/// The longer words without accents and endings, as often as they are there.
Iterable<String> wordStarts(String text) => _word
    .allMatches(plain(text))
    .map(
      (match) => match[0]!.length > 6 ? match[0]!.substring(0, 6) : match[0]!,
    );

/// The sentences of [passage] that have most of [terms], as they stand, in
/// about 60 words: a whole passage is too long beside a text.
String nearestPart(String passage, List<String> terms) {
  final cuts = [
    0,
    for (final match in RegExp(
      '${_betweenSentences.pattern}|\\n\\n',
      unicode: true,
    ).allMatches(passage))
      match.end,
    passage.length,
  ];
  final wanted = terms.toSet();
  var best = (start: 0, end: passage.length, weight: -1);
  for (var i = 0; i + 1 < cuts.length; i++) {
    var end = i + 1;
    while (end + 1 < cuts.length &&
        ' '.allMatches(passage.substring(cuts[i], cuts[end + 1])).length < 60) {
      end++;
    }
    final weight = wordStarts(passage.substring(cuts[i], cuts[end]))
        .where(wanted.contains)
        .toSet()
        .length;
    if (weight > best.weight) {
      best = (start: cuts[i], end: cuts[end], weight: weight);
    }
  }
  return passage.substring(best.start, best.end).trim();
}
