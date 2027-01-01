import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'book_text.dart';
import 'meaning.dart';
import 'page_reader.dart';
import 'passages.dart';
import 'pdf_text.dart';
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

/// Opens [book] in Scholion: a PDF at [page], and an e-book, whose pages depend
/// on the window, where the first words of [text] are.
Uri linkTo(String book, {required int? page, required String text}) {
  const most = 8;
  final words = sentencesIn(text.split('\n').first).first
      .split(' ')
      .take(most)
      .join(' ');
  final place = page == null
      ? words.length > 200
            ? ''
            : '&find=${Uri.encodeComponent(words)}'
      : '&page=$page';
  return Uri.parse(
    'scholion://open?book=$book'
    // They would end the link in Markdown.
    '${place.replaceAll('(', '%28').replaceAll(')', '%29')}',
  );
}

/// What the index holds.
typedef BookCount = ({
  int books,
  int passages,

  /// How many of the passages can be found by meaning.
  int understood,

  /// The folders that divide the books, as the user made them.
  List<Shelf> shelves,
  List<({String path, BookTrouble trouble})> troubles,
});

/// A folder within the folder of the books, and how many books are in it.
typedef Shelf = ({String path, int books});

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
  BookIndex(this.path, {this.meaning = const Meaning(), this.reader});

  final String path;
  final Meaning meaning;

  /// Reads the scanned books. Null where the system has nothing for it.
  final PageReader? reader;

  static const _version = 3;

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
        DROP TABLE IF EXISTS scans;
        DROP TABLE IF EXISTS meanings;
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
        CREATE TABLE scans (
          book TEXT NOT NULL,
          page INTEGER NOT NULL,
          text TEXT NOT NULL,
          PRIMARY KEY (book, page)
        );
        CREATE TABLE meanings (
          passage INTEGER PRIMARY KEY,
          length REAL NOT NULL,
          parts BLOB NOT NULL
        );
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

  /// Where in [folder] the file of [book] is, or null when it is not there.
  Future<String?> fileOf(String book, String folder) {
    final path = this.path;
    return Isolate.run(
      () => _with(path, (db) {
        for (final row in db.select(
          'SELECT path FROM files WHERE book = ? ORDER BY path',
          [book],
        )) {
          final file = p.joinAll([
            folder,
            ...(row['path'] as String).split('/'),
          ]);
          if (File(file).existsSync()) return file;
        }
        return null;
      }),
    );
  }

  static int _number(Database db, String query) =>
      db.select(query).first.values.first! as int;

  static BookCount _count(Database db) => (
    books: _number(db, 'SELECT count(*) FROM books'),
    passages: _number(db, 'SELECT count(*) FROM passages'),
    understood: _number(db, 'SELECT count(*) FROM meanings'),
    shelves: shelvesOf([
      for (final row in db.select(
        'SELECT path FROM files WHERE trouble IS NULL',
      ))
        row['path'] as String,
    ]),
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
  }) {
    final path = this.path;
    return _work(
      (tell) => _readAll(path, folder, tell),
      onStart: onStart,
      onStep: onStep,
    );
  }

  /// Makes out the words of the scanned PDFs, page by page. Each page is kept
  /// at once. Throws a [NoPageReader] when the system cannot do it.
  Future<BookCount> readScans(
    String folder, {
    required void Function(BookStep step) onStep,
    void Function(BookReading reading)? onStart,
  }) {
    final (path, reader) = (this.path, this.reader);
    if (reader == null) throw const NoPageReader();
    return _work(
      (tell) => _readAllScans(path, folder, reader, tell),
      onStart: onStart,
      onStep: onStep,
    );
  }

  static Future<BookCount> _readAllScans(
    String path,
    String folder,
    PageReader reader,
    SendPort tell,
  ) async {
    final orders = ReceivePort();
    var isOff = false;
    orders.listen((_) => isOff = true);
    tell.send(orders.sendPort);
    final db = _open(path);
    try {
      final scans = {
        for (final row in db.select(
          'SELECT book, path FROM files WHERE trouble = ? ORDER BY path DESC',
          [BookTrouble.noText.name],
        ))
          if (p.extension(row['path'] as String).toLowerCase() == '.pdf')
            row['book'] as String: row['path'] as String,
      };
      final order = [...scans.entries]
        ..sort((a, b) => a.value.compareTo(b.value));
      for (final (i, MapEntry(key: id, value: file)) in order.indexed) {
        final PdfFile pdf;
        try {
          final bytes = File(p.joinAll([folder, ...file.split('/')]))
              .readAsBytesSync();
          // Changed since it was read. The next reading sees to it.
          if (bookIdOf(sha256.convert(bytes).bytes) != id) continue;
          pdf = PdfFile.open(bytes);
        } on FileSystemException {
          continue;
        }
        try {
          final done = {
            for (final row in db.select(
              'SELECT page, text FROM scans WHERE book = ?',
              [id],
            ))
              row['page'] as int: row['text'] as String,
          };
          for (var page = 0; page < pdf.length; page++) {
            if (done.containsKey(page)) continue;
            await Future<void>.delayed(Duration.zero);
            if (isOff) return _count(db);
            tell.send((
              done: i,
              all: order.length,
              name: '${p.basename(file)}, page ${page + 1} of ${pdf.length}',
            ));
            final picture = pdf.pictureOf(page);
            final text = picture == null ? '' : reader.read(picture).join('\n');
            db.execute('INSERT INTO scans VALUES (?, ?, ?)', [id, page, text]);
            done[page] = text;
          }
          _addScan(db, id, file, pdf, [
            for (var page = 0; page < pdf.length; page++)
              done[page]!.split('\n'),
          ]);
        } finally {
          pdf.close();
        }
      }
      return _count(db);
    } finally {
      db.close();
      orders.close();
    }
  }

  static void _addScan(
    Database db,
    String id,
    String file,
    PdfFile pdf,
    List<List<String>> pages,
  ) {
    final paragraphs = [
      for (final own in pdfParagraphs(pages, pdf.labels))
        // A letter may be wrong, and the user should know why.
        (text: own.text, place: '${own.place}, from a scan', page: own.page),
    ];
    db.execute('BEGIN IMMEDIATE');
    try {
      if (paragraphs.isNotEmpty) {
        _add(
          db,
          id,
          BookText(
            title: pdf.title ?? p.posix.basenameWithoutExtension(file),
            authors: pdf.authors,
            paragraphs: paragraphs,
          ),
        );
      }
      db.execute('UPDATE files SET trouble = ? WHERE book = ?', [
        paragraphs.isEmpty ? BookTrouble.noWords.name : null,
        id,
      ]);
      db.execute('DELETE FROM scans WHERE book = ?', [id]);
      db.execute('COMMIT');
    } on Object {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Finds out what the passages are about that have not been asked about yet.
  /// This takes hours for a large library without a graphics card. Each part is
  /// kept at once.
  Future<BookCount> understand({
    required void Function(BookStep step) onStep,
    void Function(BookReading reading)? onStart,
  }) {
    final (path, meaning) = (this.path, this.meaning);
    return _work(
      (tell) => _understandAll(path, meaning, tell),
      onStart: onStart,
      onStep: onStep,
    );
  }

  static Future<BookCount> _work(
    Future<BookCount> Function(SendPort tell) work, {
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
      return await _apart(work, port.sendPort);
    } finally {
      await steps.cancel();
      port.close();
    }
  }

  /// On its own, so that nothing else is sent along to the other isolate.
  static Future<BookCount> _apart(
    Future<BookCount> Function(SendPort tell) work,
    SendPort tell,
  ) => Isolate.run(() => work(tell));

  /// Small enough for a stop to be quick without a graphics card.
  static const _atOnce = 8;

  static Future<BookCount> _understandAll(
    String path,
    Meaning meaning,
    SendPort tell,
  ) async {
    final orders = ReceivePort();
    var isOff = false;
    orders.listen((_) => isOff = true);
    tell.send(orders.sendPort);
    final db = _open(path);
    try {
      final all = _number(db, 'SELECT count(*) FROM passages');
      var done = _number(db, 'SELECT count(*) FROM meanings');
      var last = 0;
      while (!isOff) {
        tell.send((done: done, all: all, name: ''));
        final rows = db.select(
          'SELECT p.id, p.text, b.title FROM passages p '
          'JOIN books b ON b.id = p.book '
          'WHERE p.id > ? AND p.id NOT IN (SELECT passage FROM meanings) '
          'ORDER BY p.id LIMIT $_atOnce',
          [last],
        );
        if (rows.isEmpty) break;
        final found = await meaning.ofPassages([
          for (final row in rows) '${row['title']}\n${row['text']}',
        ]);
        db.execute('BEGIN IMMEDIATE');
        for (final (i, row) in rows.indexed) {
          db.execute('REPLACE INTO meanings VALUES (?, ?, ?)', [
            row['id'],
            found[i].length,
            Uint8List.sublistView(found[i].parts),
          ]);
        }
        db.execute('COMMIT');
        last = rows.last['id'] as int;
        done += rows.length;
      }
      return _count(db);
    } finally {
      db.close();
      orders.close();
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
    db.execute('DELETE FROM scans WHERE book NOT IN (SELECT book FROM files)');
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
        db.execute(
          'DELETE FROM meanings WHERE passage IN '
          '(SELECT id FROM passages WHERE book = ?)',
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

  /// By words only. See [searchAlso] for the meaning.
  @override
  Future<List<({Passage passage, bool isNear})>> search(
    String query, {
    int limit = 7,
  }) => searchAlso(query, const [], limit: limit);

  /// By words, and by what the parts of the query are about.
  Future<List<({Passage passage, bool isNear})>> searchAlso(
    String query,
    List<Direction> about, {
    List<String> shelves = const [],
    int limit = 7,
  }) {
    final path = this.path;
    return Isolate.run(
      () => _with(path, (db) => _search(db, query, about, shelves, limit)),
    );
  }

  static List<({Passage passage, bool isNear})> _search(
    Database db,
    String query,
    List<Direction> about,
    List<String> shelves,
    int limit,
  ) {
    if (shelves.isNotEmpty) _choose(db, shelves);
    const chosen =
        'IN (SELECT id FROM passages WHERE book IN (SELECT book FROM chosen))';
    final terms = _tellingTerms(db, query);
    final byWords = [
      if (terms.isNotEmpty)
        for (final row in db.select(
          'SELECT rowid FROM words WHERE words MATCH ? '
          // The sign keeps the words first, which is much faster.
          '${shelves.isEmpty ? '' : 'AND +rowid $chosen '}'
          'ORDER BY bm25(words) LIMIT ?',
          [terms.map((term) => '"$term"*').join(' OR '), limit * 8],
        ))
          row.values.first! as int,
    ];
    final byMeaning = _nearest(
      db,
      about,
      limit * 4,
      shelves.isEmpty ? '' : 'WHERE passage $chosen',
    );
    // What both ways find comes first. The ranks count and not the weights,
    // which cannot be compared.
    final weights = <int, double>{};
    for (final list in [byWords, byMeaning]) {
      for (final (rank, id) in list.indexed) {
        weights[id] = (weights[id] ?? 0) + 1 / (60 + rank);
      }
    }
    final order = [...weights.keys]
      ..sort((a, b) => weights[b]!.compareTo(weights[a]!));

    final one = db.prepare(
      'SELECT p.book, p.place, p.page, p.text, b.title, b.authors FROM passages p '
      'JOIN books b ON b.id = p.book WHERE p.id = ?',
    );
    final perBook = <String, int>{};
    final found = <({Passage passage, bool isNear})>[];
    try {
      for (final id in order) {
        if (found.length == limit) break;
        final row = one.select([id]).first;
        final book = row['book'] as String;
        perBook[book] = (perBook[book] ?? 0) + 1;
        if (perBook[book]! > _perBook) continue;
        final text = nearestPart(row['text'] as String, terms);
        found.add((
          passage: Passage(
            id: '$book/$id',
            text: text,
            title: row['title'] as String,
            authors: [
              ...(row['authors'] as String)
                  .split('\n')
                  .where((name) => name.isNotEmpty),
            ],
            place: row['place'] as String,
            link: linkTo(book, page: row['page'] as int?, text: text),
          ),
          isNear: true,
        ));
      }
    } finally {
      one.close();
    }
    return found;
  }

  /// Puts the books in [shelves] into a table for this search only.
  static void _choose(Database db, List<String> shelves) {
    db.execute('CREATE TEMP TABLE chosen (book TEXT PRIMARY KEY)');
    for (final shelf in shelves) {
      db.execute(
        'INSERT OR IGNORE INTO chosen SELECT book FROM files '
        'WHERE substr(path, 1, ?) = ?',
        // SQLite counts letters, not halves of them.
        [shelf.runes.length + 1, '$shelf/'],
      );
    }
  }

  /// The passages whose direction is nearest to one of [about].
  static List<int> _nearest(
    Database db,
    List<Direction> about,
    int limit,
    String where,
  ) {
    if (about.isEmpty) return const [];
    final best = <({int id, double near})>[];
    var least = -1.0;
    void cut() {
      best.sort((a, b) => b.near.compareTo(a.near));
      if (best.length > limit) best.removeRange(limit, best.length);
      if (best.length == limit) least = best.last.near;
    }

    final all = db.prepare(
      'SELECT passage, length, parts FROM meanings $where',
    );
    try {
      final rows = all.selectCursor();
      while (rows.moveNext()) {
        final row = rows.current;
        final parts = Int8List.sublistView(row.columnAt(2) as Uint8List);
        final length = row.columnAt(1) as double;
        var near = -1.0;
        for (final one in about) {
          near = math.max(near, likeness(one, parts, length));
        }
        if (near <= least) continue;
        best.add((id: row.columnAt(0) as int, near: near));
        if (best.length >= limit * 4) cut();
      }
    } finally {
      all.close();
    }
    cut();
    return [for (final one in best) one.id];
  }

  /// The beginnings of the words in [query] that say most: often there, and
  /// seldom in the books.
  static List<String> _tellingTerms(Database db, String query) {
    final times = <String, int>{};
    for (final term in wordStarts(query)) {
      times[term] = (times[term] ?? 0) + 1;
    }
    final all = _number(db, 'SELECT count(*) FROM passages');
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

/// The first folders that divide the books at [paths]: when all are in one,
/// it says nothing, and the ones within it count.
List<Shelf> shelvesOf(List<String> paths) {
  final folders = [for (final path in paths) path.split('/')..removeLast()];
  if (folders.isEmpty) return const [];
  var depth = 0;
  while (folders.every(
    (own) => own.length > depth && own[depth] == folders.first[depth],
  )) {
    depth++;
  }
  final counts = <String, int>{};
  for (final own in folders.where((own) => own.length > depth)) {
    final path = own.take(depth + 1).join('/');
    counts[path] = (counts[path] ?? 0) + 1;
  }
  final order = [...counts.keys]..sort((a, b) => plain(a).compareTo(plain(b)));
  return [for (final path in order) (path: path, books: counts[path]!)];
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

/// The parts of a text to look for, each about one thing: its passages, and
/// some of them from all over a long text.
List<String> partsToFind(String text) {
  const most = 8;
  final parts = intoPassages([
    for (final block in text.split(RegExp(r'\n\s*\n')))
      if (block.trim().isNotEmpty)
        (text: oneLine(block), place: '', page: null),
  ]);
  return [
    if (parts.length <= most)
      for (final part in parts) part.text
    else
      for (var i = 0; i < most; i++) parts[i * parts.length ~/ most].text,
  ];
}

List<String> sentencesIn(String text) => text.split(_betweenSentences);

final _word = RegExp(r'[\p{L}\p{N}]{4,}', unicode: true);

/// The longer words without accents and endings, as often as they are there.
Iterable<String> wordStarts(String text) => _word
    .allMatches(plain(text))
    .map(
      (match) => match[0]!.length > 6 ? match[0]!.substring(0, 6) : match[0]!,
    );

/// The sentences of [passage] that have most of [terms], as they stand, in
/// about 60 words: a whole passage is too long beside a text. Without any of
/// them nothing says which part is meant, so it is given whole.
String nearestPart(String passage, List<String> terms) {
  if (!wordStarts(passage).any(terms.contains)) return passage;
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
