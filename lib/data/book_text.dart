/// Takes the words out of a book file. The file is only ever read.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import 'pdf_text.dart';

/// Why nothing of a book can be found.
enum BookTrouble {
  /// A PDF of pictures, as a scanner makes it.
  noText('has no text inside, as after scanning'),

  /// A scan whose pictures were looked at in vain.
  noWords('was scanned, and no words were made out'),
  protected('is locked'),
  damaged('cannot be read');

  const BookTrouble(this.words);

  final String words;
}

class BookException implements Exception {
  const BookException(this.trouble);

  final BookTrouble trouble;
}

/// A paragraph, and where in the book it is.
typedef Paragraph = ({String text, String place, int? page});

class BookText {
  const BookText({
    required this.title,
    required this.authors,
    required this.paragraphs,
  });

  final String title;
  final List<String> authors;
  final List<Paragraph> paragraphs;
}

/// Reads the EPUB or PDF in [bytes], whose file is called [name]. Throws a
/// [BookException] when there are no words to be had.
BookText readBook(Uint8List bytes, String name) {
  final fallback = p.basenameWithoutExtension(name);
  final book = p.extension(name).toLowerCase() == '.pdf'
      ? readPdf(bytes, fallback)
      : _readEpub(bytes, fallback);
  if (book.paragraphs.isEmpty) throw const BookException(BookTrouble.noText);
  return book;
}

/// One line, whatever white space it was written with.
String oneLine(String text) => text.replaceAll(_space, ' ').trim();
final _space = RegExp(r'[\s\u00a0]+');

BookText _readEpub(Uint8List bytes, String fallback) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } on Object {
    throw const BookException(BookTrouble.damaged);
  }
  XmlDocument? open(String path) {
    final file = zip.findFile(path);
    return file == null ? null : _parse(file.content);
  }

  try {
    _refuseProtected(open('META-INF/encryption.xml'));
    final root = _named(open('META-INF/container.xml'), 'rootfile').firstOrNull;
    final path = root?.getAttribute('full-path');
    final package = path == null ? null : open(Uri.decodeFull(path));
    if (path == null || package == null) {
      throw const BookException(BookTrouble.damaged);
    }
    String at(String from, String href) => p.posix.normalize(
      p.posix.join(
        p.posix.dirname(from),
        Uri.decodeFull(href.split('#').first),
      ),
    );

    final items = {
      for (final item in _named(package, 'item'))
        if ((item.getAttribute('id'), item.getAttribute('href')) case (
          final id?,
          final href?,
        ))
          id: (path: at(path, href), item: item),
    };
    final names = <String, String>{};
    String? contents;
    for (final (path: file, :item) in items.values) {
      final isNav = '${item.getAttribute('properties')}'
          .split(' ')
          .contains('nav');
      final isOld =
          item.getAttribute('media-type') == 'application/x-dtbncx+xml';
      if (!isNav && !isOld) continue;
      if (isNav) contents = file;
      final list = open(file);
      if (isNav) {
        for (final link in _named(list, 'a')) {
          final href = link.getAttribute('href');
          if (href == null) continue;
          names.putIfAbsent(at(file, href), () => oneLine(link.innerText));
        }
      } else {
        for (final point in _named(list, 'navPoint')) {
          final href = _named(
            point,
            'content',
          ).firstOrNull?.getAttribute('src');
          final label = _named(point, 'text').firstOrNull?.innerText;
          if (href == null || label == null) continue;
          names.putIfAbsent(at(file, href), () => oneLine(label));
        }
      }
    }

    final paragraphs = <Paragraph>[];
    var place = '';
    for (final step in _named(package, 'itemref')) {
      final file = items[step.getAttribute('idref')]?.path;
      if (file == null || file == contents) continue;
      place = names[file] ?? place;
      final page = open(file);
      if (page == null) continue;
      final body = _named(page, 'body').firstOrNull ?? page.rootElement;
      for (final (:text, :isHeading) in _blocks(body)) {
        if (isHeading) {
          place = text;
        } else {
          paragraphs.add((text: text, place: place, page: null));
        }
      }
    }

    final creators = _named(package, 'creator')
        .where((one) {
          final role = one.attributes
              .where((attribute) => attribute.name.local == 'role')
              .firstOrNull
              ?.value;
          return role == null || role == 'aut';
        })
        .map((one) => oneLine(one.innerText));
    final title = oneLine(
      _named(package, 'title').firstOrNull?.innerText ?? '',
    );
    return BookText(
      title: title.isEmpty ? fallback : title,
      authors: [...creators.where((name) => name.isNotEmpty)],
      paragraphs: paragraphs,
    );
  } on BookException {
    rethrow;
  } on Object {
    // A broken file can fail in any part of the reading.
    throw const BookException(BookTrouble.damaged);
  }
}

/// Fonts may be scrambled in an ordinary book. Anything else scrambled means
/// that only the shop's own app can read it.
void _refuseProtected(XmlDocument? encryption) {
  const fonts = {
    'http://www.idpf.org/2008/embedding',
    'http://ns.adobe.com/pdf/enc#RC',
  };
  final methods = _named(encryption, 'EncryptionMethod');
  if (methods.any((it) => !fonts.contains(it.getAttribute('Algorithm')))) {
    throw const BookException(BookTrouble.protected);
  }
}

Iterable<XmlElement> _named(XmlNode? node, String name) =>
    node?.descendantElements.where((one) => one.name.local == name) ?? const [];

XmlDocument _parse(Uint8List bytes) {
  final isBig = bytes.length > 1 && bytes[0] == 0xfe && bytes[1] == 0xff;
  final isLittle = bytes.length > 1 && bytes[0] == 0xff && bytes[1] == 0xfe;
  final String text;
  if (isBig || isLittle) {
    final data = ByteData.sublistView(bytes);
    text = String.fromCharCodes([
      for (var i = 2; i + 1 < bytes.length; i += 2)
        data.getUint16(i, isBig ? Endian.big : Endian.little),
    ]);
  } else {
    text = utf8.decode(bytes, allowMalformed: true);
  }
  return XmlDocument.parse(
    text.replaceFirst('\uFEFF', ''),
    entityMapping: const XmlDefaultEntityMapping.html5(),
  );
}

const _blockNames = {
  'address', 'article', 'aside', 'blockquote', 'body', 'dd', 'div', 'dl', //
  'dt', 'figcaption', 'figure', 'footer', 'header', 'hr', 'li', 'main', 'ol',
  'p', 'pre', 'section', 'table', 'td', 'th', 'tr', 'ul',
};
const _headings = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
const _silent = {'head', 'script', 'style', 'svg', 'math', 'rt', 'rp', 'nav'};

List<({String text, bool isHeading})> _blocks(XmlNode body) {
  final found = <({String text, bool isHeading})>[];
  final words = StringBuffer();
  void end({bool isHeading = false}) {
    final text = oneLine('$words');
    words.clear();
    if (text.isNotEmpty) found.add((text: text, isHeading: isHeading));
  }

  void walk(XmlNode node) {
    for (final child in node.children) {
      if (child is XmlText || child is XmlCDATA) {
        words.write(child.value);
      } else if (child is XmlElement) {
        final name = child.name.local.toLowerCase();
        if (_silent.contains(name) || _isNoteMark(child, name)) continue;
        final isHeading = _headings.contains(name);
        if (name == 'br') {
          words.write(' ');
        } else if (isHeading || _blockNames.contains(name)) {
          end();
          walk(child);
          end(isHeading: isHeading);
        } else {
          walk(child);
        }
      }
    }
  }

  walk(body);
  end();
  return found;
}

/// The little number of a footnote would stick to the word before it.
bool _isNoteMark(XmlElement element, String name) =>
    (name == 'a' &&
        element.attributes.any(
          (one) => one.name.local == 'type' && one.value.contains('noteref'),
        )) ||
    (name == 'sup' && _number.hasMatch(element.innerText));
final _number = RegExp(r'^\s*[\[(]?(\d+|\*+)[\])]?\s*$');
