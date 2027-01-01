import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gr0weth/data/book_index.dart';
import 'package:gr0weth/data/book_text.dart';
import 'package:gr0weth/data/meaning.dart';
import 'package:gr0weth/data/page_reader.dart';
import 'package:gr0weth/data/pdf_text.dart';
import 'package:gr0weth/data/settings.dart';
import 'package:gr0weth/features/books_controller.dart';
import 'package:path/path.dart' as p;

import '../remove_folder.dart';

Uint8List epub(String body, {String title = 'Ensayos', bool locked = false}) {
  final zip = Archive();
  void add(String name, String text) =>
      zip.addFile(ArchiveFile.bytes(name, utf8.encode(text)));
  add(
    'META-INF/container.xml',
    '<container><rootfiles><rootfile full-path="OEBPS/book.opf"/>'
        '</rootfiles></container>',
  );
  if (locked) {
    add(
      'META-INF/encryption.xml',
      '<encryption><EncryptionMethod Algorithm="aes"/></encryption>',
    );
  }
  add(
    'OEBPS/book.opf',
    '<package xmlns:dc="d"><metadata><dc:title>$title</dc:title>'
        '<dc:creator>Michel de Montaigne</dc:creator></metadata><manifest>'
        '<item id="n" href="toc.ncx" '
        'media-type="application/x-dtbncx+xml"/>'
        '<item id="a" href="text/uno%20a.xhtml"/></manifest>'
        '<spine><itemref idref="a"/></spine></package>',
  );
  add(
    'OEBPS/toc.ncx',
    '<ncx><navMap><navPoint><navLabel><text>De los libros</text></navLabel>'
        '<content src="text/uno%20a.xhtml#x"/></navPoint></navMap></ncx>',
  );
  add(
    'OEBPS/text/uno a.xhtml',
    '<!DOCTYPE html><html><head><title>no</title></head>'
        '<body>$body</body></html>',
  );
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

/// A PDF with one line of text for each string, a page for each list.
Uint8List pdf(List<List<String>> pages) {
  final out = StringBuffer('%PDF-1.4\n');
  final places = <int>[];
  void add(String object) {
    places.add(out.length);
    out.write('${places.length} 0 obj\n$object\nendobj\n');
  }

  add('<</Type/Catalog/Pages 2 0 R>>');
  final kids = [for (var i = 0; i < pages.length; i++) '${4 + i * 2} 0 R'];
  add('<</Type/Pages/Count ${pages.length}/Kids[${kids.join(' ')}]>>');
  add('<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>');
  for (final (i, lines) in pages.indexed) {
    add(
      '<</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]'
      '/Resources<</Font<</F 3 0 R>>>>/Contents ${5 + i * 2} 0 R>>',
    );
    final text = [
      'BT /F 12 Tf 50 750 Td',
      for (final line in lines) '($line) Tj 0 -20 Td',
      'ET',
    ].join('\n');
    add('<</Length ${text.length}>>stream\n$text\nendstream');
  }
  final start = out.length;
  out.write('xref\n0 ${places.length + 1}\n0000000000 65535 f \n');
  for (final place in places) {
    out.write('${'$place'.padLeft(10, '0')} 00000 n \n');
  }
  out.write(
    'trailer<</Size ${places.length + 1}/Root 1 0 R>>\n'
    'startxref\n$start\n%%EOF',
  );
  return Uint8List.fromList(latin1.encode('$out'));
}

/// Knows what is on each page, and writes down that it was asked.
class FakeReader implements PageReader {
  const FakeReader(this.asked);

  final String asked;

  @override
  List<String> read(PagePicture page) {
    final file = File(asked);
    final before = file.existsSync() ? file.readAsStringSync() : '';
    file.writeAsStringSync('$before${'abcd'[before.length]}');
    return const [
      ['La constitución', 'sigue en la otra'],
      ['página.'],
      <String>[],
      <String>[],
    ][before.length];
  }
}

void main() {
  // The test framework answers every request itself otherwise.
  setUp(() => HttpOverrides.global = null);

  test('an EPUB gives its paragraphs and chapters', () {
    final book = readBook(
      epub(
        '<div>Uno&nbsp;<i>dos</i><sup><a href="#n">1</a></sup>.<br/>Tres</div>'
        '<h2>Del  margen</h2><p>Cuatro\n cinco.</p><script>no</script>',
      ),
      'x.epub',
    );
    expect(book.title, 'Ensayos');
    expect(book.authors, ['Michel de Montaigne']);
    expect(book.paragraphs, [
      (text: 'Uno dos. Tres', place: 'De los libros', page: null),
      (text: 'Cuatro cinco.', place: 'Del margen', page: null),
    ]);
  });

  test('the lines of a PDF become paragraphs, without what frames them', () {
    final found = pdfParagraphs(
      [
        ['LIBRO 1', 'Una línea larga que se cor-', 'ta. Y sigue', '1'],
        ['LIBRO 2', 'en otra página.', 'Aquí empieza otra idea larga'],
        ['LIBRO 3', 'y acaba.'],
      ],
      ['', 'ii', ''],
    );
    expect(found, [
      (
        text: 'Una línea larga que se corta. Y sigue en otra página.',
        place: 'page 1 of the PDF',
        page: 1,
      ),
      (text: 'Aquí empieza otra idea larga y acaba.', place: 'p. ii', page: 2),
    ]);
  });

  test('passages keep to sentences and chapters', () {
    final sentence = 'Una frase de ${'palabras ' * 97}aquí.';
    final found = intoPassages([
      (text: List.filled(3, sentence).join(' '), place: 'Uno', page: null),
      (text: 'Corta. El Sr. Otro.', place: 'Dos', page: null),
    ]);
    expect(found.map((one) => one.text), [
      '$sentence $sentence',
      sentence,
      'Corta. El Sr. Otro.',
    ]);
  });

  group('the index', () {
    late Directory folder;
    late Directory books;
    late BookIndex index;
    setUp(() {
      folder = Directory.systemTemp.createTempSync('gr0weth');
      books = Directory(p.join(folder.path, 'Libros'))..createSync();
      index = BookIndex(p.join(folder.path, 'own', 'books.sqlite'));
    });
    tearDown(() => removeFolder(folder));

    void put(String name, List<int> bytes) =>
        File(p.joinAll([books.path, ...name.split('/')]))
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);

    Future<(BookCount, List<String>)> read() async {
      final read = <String>[];
      final count = await index.read(
        books.path,
        onStep: (step) => read.add(step.name),
      );
      return (count, read);
    }

    test('tells Scholion where a book is, if it is there', () async {
      put('Ensayo/Uno & más.epub', epub('<p>El margen es cortesía.</p>'));
      await read();
      final settings = await Settings.load(p.join(folder.path, 'set'));
      final controller = BooksController(settings, index);
      addTearDown(controller.dispose);
      final link = (await index.search('margen')).single.passage.link!;
      expect(await controller.withFile(link), link);
      settings.remember(books: books.path);
      final file = p.join(books.path, 'Ensayo', 'Uno & más.epub');
      final whole = await controller.withFile(link);
      expect('$whole', startsWith('$link&file='));
      expect(whole.queryParameters['file'], file);
      for (final other in ['https://a.b/?book=x', 'scholion://open?book=%FF']) {
        final address = Uri.parse(other);
        expect(await controller.withFile(address), address);
      }
      File(file).deleteSync();
      expect(await controller.withFile(link), link);
    });

    test('finds passages, and follows the folder', () async {
      final essays = epub(
        '<p>El márgen es la cortesía del impresor.</p>'
        '<p>Nada más.</p>',
      );
      put('Ensayo/Montaigne.epub', essays);
      put('Otra/La copia.epub', essays);
      put(
        'Física/Quantum.pdf',
        pdf([
          ['The measurement of a system changes the system itself, always.'],
          ['Nobody knows why, and the courtesy of nature ends right here.'],
        ]),
      );
      put('Física/scan.pdf', pdf([[], []]));
      put('Ensayo/locked.epub', epub('<p>x</p>', locked: true));
      put('Ensayo/broken.epub', [1, 2, 3]);
      put('Ensayo/broken.pdf', [1, 2, 3]);

      final (count, names) = await read();
      expect(names, hasLength(7));
      expect(count.books, 2);
      expect(
        {for (final one in count.troubles) one.path: one.trouble},
        {
          'Física/scan.pdf': BookTrouble.noText,
          'Ensayo/locked.epub': BookTrouble.protected,
          'Ensayo/broken.epub': BookTrouble.damaged,
          'Ensayo/broken.pdf': BookTrouble.damaged,
        },
      );

      final found = (await index.search('Sobre la cortesia en los margenes'));
      expect(found.single.passage.text, contains('márgen es la cortesía'));
      expect(
        found.single.passage.reference,
        'Michel de Montaigne, Ensayos, De los libros',
      );
      final physics = (await index.search('"measurements" OR (x*')).single;
      expect(physics.passage.reference, 'Quantum, page 1 of the PDF');
      expect(await index.search('zzzzz el'), isEmpty);

      // Only in the folders that were chosen.
      for (final (shelves, count) in const [
        (['Física'], 0),
        (['Otra'], 1),
        (['Física', 'Otra'], 1),
      ]) {
        final found = await index.searchAlso(
          'cortesia en los margenes',
          const [],
          shelves: shelves,
        );
        expect(found, hasLength(count), reason: '$shelves');
      }
      expect(count.shelves, [
        (path: 'Ensayo', books: 1),
        (path: 'Física', books: 1),
        (path: 'Otra', books: 1),
      ]);

      expect((await read()).$2, isEmpty);
      // The same book in another place is not read again.
      File(p.join(books.path, 'Ensayo', 'Montaigne.epub')).deleteSync();
      expect((await read()).$1.books, 2);
      File(p.join(books.path, 'Otra', 'La copia.epub')).deleteSync();
      final (left, _) = await read();
      expect((left.books, left.passages), (1, 1));
      expect(await index.search('cortesia'), isEmpty);
    });

    test('can be stopped, and goes on where it was', () async {
      for (var i = 0; i < 5; i++) {
        put('$i.epub', epub('<p>Libro $i.</p>', title: '$i'));
      }
      late BookReading reading;
      final part = await index.read(
        books.path,
        onStart: (it) => reading = it..stop(),
        onStep: (_) => reading.stop(),
      );
      expect(part.books, lessThan(5));
      expect((await read()).$1.books, 5);
    });

    test('a folder out of reach takes nothing away', () async {
      put('a.epub', epub('<p>Aquí sigue.</p>'));
      await read();
      books.renameSync('${books.path} away');
      await expectLater(read(), throwsA(isA<FileSystemException>()));
      expect((await index.count()).books, 1);
    });

    test('reads scans page by page, and goes on where it was', () async {
      // Without letters in it, as far as the app is told.
      put('Actas.pdf', pdf([[], [], []]));
      put('Vacío.pdf', pdf([[]]));
      final own = BookIndex(
        index.path,
        reader: FakeReader(p.join(folder.path, 'pages')),
      );
      final settings = await Settings.load(p.join(folder.path, 'set'));
      final controller = BooksController(settings, own);
      addTearDown(controller.dispose);
      await controller.choose(books.path);
      expect(controller.hasScans, isTrue);
      void stop() {
        if (controller.step?.name.contains('page 2') ?? false) {
          controller.stop();
        }
      }

      controller.addListener(stop);
      await controller.readScans();
      controller.removeListener(stop);
      expect(settings.readsScans, isFalse);
      await controller.readScans();
      expect(controller.count!.books, 1);
      expect(
        File(p.join(folder.path, 'pages')).readAsStringSync(),
        'abcd',
        reason: 'no page twice',
      );
      final found = (await controller.search('constitución')).single.passage;
      expect(found.text, 'La constitución sigue en la otra página.');
      expect(found.reference, 'Actas, page 1 of the PDF, from a scan');
      expect(controller.count!.troubles.single.trouble, BookTrouble.noWords);
      expect(controller.hasScans, isFalse);
    });

    test('a page becomes a picture', () {
      final file = PdfFile.open(
        pdf([
          ['MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM'],
        ]),
      );
      addTearDown(file.close);
      final page = file.pictureOf(0)!;
      expect((page.width, page.height), (1875, 2500));
      int dark(int from, int to) => page.grey
          .sublist(from * page.width, to * page.width)
          .where((point) => point < 100)
          .length;
      // The line is near the top, and the rest is white.
      expect(dark(0, 200), greaterThan(5000));
      expect(dark(200, 2500), 0);
    });

    test('finds by meaning what shares no word', () async {
      put('a.epub', epub('<p>The sea is deep.</p>', title: 'A'));
      put('b.epub', epub('<p>Bread needs time.</p>', title: 'B'));
      final asked = <String>[];
      var hasModel = false;
      // Knows two things only.
      final ollama = await HttpServer.bind('127.0.0.1', 0);
      ollama.listen((request) async {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        if (request.uri.path == '/api/pull') {
          hasModel = true;
          request.response.write(
            '{"status":"x","total":2000000,"completed":1000000}\n'
            '{"status":"success"}\n',
          );
        } else if (!hasModel) {
          request.response.statusCode = 404;
        } else {
          final texts = (body['input'] as List).cast<String>();
          asked.addAll(texts);
          request.response.write(
            jsonEncode({
              'embeddings': [
                for (final text in texts)
                  if (text.contains(RegExp('sea|mar')))
                    [0.9, 0.1, 0.0]
                  else
                    [0.0, 0.2, 0.9],
              ],
            }),
          );
        }
        await request.response.close();
      });
      final own = BookIndex(
        index.path,
        meaning: Meaning(address: 'http://127.0.0.1:${ollama.port}'),
      );
      final settings = await Settings.load(p.join(folder.path, 'set'));
      final controller = BooksController(settings, own);
      addTearDown(controller.dispose);
      await controller.choose(books.path);
      await controller.understand();
      expect(controller.meaningTrouble, MeaningTrouble.noModel);
      await controller.fetchModel();
      expect(controller.meaningTrouble, isNull);
      expect(controller.count!.understood, 2);
      expect(
        asked,
        // In the order of the folder, which differs between systems.
        unorderedEquals(['A\nThe sea is deep.', 'B\nBread needs time.']),
      );

      final found = await controller.search('El mar');
      expect(found.first.passage.text, 'The sea is deep.');
      // Without Ollama the words are still there.
      await ollama.close(force: true);
      final words = await controller.search('Bread');
      expect(words.single.passage.title, 'B');
      expect(controller.meaningTrouble, MeaningTrouble.notRunning);

      // A book that is gone takes its meaning along.
      File(p.join(books.path, 'a.epub')).deleteSync();
      expect((await read()).$1.understood, 1);
    });

    test('a broken index is made again', () async {
      File(index.path)
        ..createSync(recursive: true)
        ..writeAsStringSync('no database at all' * 100);
      expect((await index.count()).books, 0);
    });
  });

  test('a folder around all the others is no category', () {
    expect(shelvesOf(['E/Ética/a', 'E/Arte/Siglo XX/b', 'E/c']), [
      (path: 'E/Arte', books: 1),
      (path: 'E/Ética', books: 1),
    ]);
    expect(shelvesOf(['E/a', 'E/b']), isEmpty);
  });

  test('a link leads to the place, and stays whole in Markdown', () {
    expect(
      '${linkTo('bk_x', page: 12, text: 'Uno.')}',
      'scholion://open?book=bk_x&page=12',
    );
    final link = linkTo(
      'bk_x',
      page: null,
      text: '«¿Qué (acaso) & cómo?» dijo uno de los dos aquel día. Y más.',
    );
    expect('$link', isNot(contains(RegExp('[()]'))));
    expect(
      link.queryParameters['find'],
      '«¿Qué (acaso) & cómo?» dijo uno de los',
    );
  });

  test('a book has the name that Scholion gives it', () {
    // The hash of no bytes, in base32 by any other tool.
    final hash = [
      0xe3, 0xb0, 0xc4, 0x42, 0x98, 0xfc, 0x1c, 0x14, 0x9a, 0xfb, 0xf4, //
      0xc8, 0x99, 0x6f, 0xb9, 0x24, 0x27, 0xae, 0x41, 0xe4, 0x64, 0x9b,
      0x93, 0x4c, 0xa4, 0x95, 0x99, 0x1b, 0x78, 0x52, 0xb8, 0x55,
    ];
    expect(bookIdOf(hash), 'bk_4oymiquy7qobjgx36tejs35zeq');
  });
}
