import 'dart:convert';
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import 'book_text.dart';
import 'page_reader.dart';

/// A PDF that is open. PDFium allows one caller at a time, so only the reading
/// of the books, which does one after another, may use this.
class PdfFile {
  PdfFile._(this._pdf, this._document, this._data);

  factory PdfFile.open(Uint8List bytes) {
    final pdf = getPdfium()..FPDF_InitLibrary();
    // From memory, so that no name of a file can be a problem.
    final data = malloc<Uint8>(bytes.length);
    data.asTypedList(bytes.length).setAll(0, bytes);
    final document = pdf.FPDF_LoadMemDocument64(
      data.cast(),
      bytes.length,
      nullptr,
    );
    if (document == nullptr) {
      final isLocked = pdf.FPDF_GetLastError() == FPDF_ERR_PASSWORD;
      malloc.free(data);
      throw BookException(
        isLocked ? BookTrouble.protected : BookTrouble.damaged,
      );
    }
    return PdfFile._(pdf, document, data);
  }

  final PDFium _pdf;
  final FPDF_DOCUMENT _document;
  final Pointer<Uint8> _data;

  void close() {
    _pdf.FPDF_CloseDocument(_document);
    malloc.free(_data);
  }

  late final int length = _pdf.FPDF_GetPageCount(_document);

  /// The numbers printed on the pages, empty where the file has none.
  List<String> get labels => [
    for (var i = 0; i < length; i++)
      _read(
        (buffer, room) => _pdf.FPDF_GetPageLabel(_document, i, buffer, room),
      ).trim(),
  ];

  String? get title {
    final title = _about('Title');
    return _isTitle(title) ? title : null;
  }

  List<String> get authors {
    final author = _about('Author');
    return [if (author.isNotEmpty) author];
  }

  String _about(String name) => using(
    (arena) => oneLine(
      _read(
        (buffer, room) => _pdf.FPDF_GetMetaText(
          _document,
          name.toNativeUtf8(allocator: arena).cast(),
          buffer,
          room,
        ),
      ),
    ),
  );

  static String _read(int Function(Pointer<Void> buffer, int room) get) =>
      using((arena) {
        final length = get(nullptr, 0);
        if (length <= 2) return '';
        final buffer = arena<Uint8>(length + 2);
        get(buffer.cast(), length);
        return buffer.cast<Utf16>().toDartString(length: length ~/ 2 - 1);
      });

  /// The lines of text on a page.
  List<String> linesOf(int index) {
    final page = _pdf.FPDF_LoadPage(_document, index);
    if (page == nullptr) return const [];
    final text = _pdf.FPDFText_LoadPage(page);
    try {
      final count = text == nullptr ? 0 : _pdf.FPDFText_CountChars(text);
      if (count <= 0) return const [];
      return using((arena) {
        final buffer = arena<Uint16>(count * 2 + 2);
        final written = _pdf.FPDFText_GetText(text, 0, count, buffer.cast());
        if (written <= 1) return const [];
        return const LineSplitter().convert(
          String.fromCharCodes(buffer.asTypedList(written - 1)),
        );
      });
    } finally {
      if (text != nullptr) _pdf.FPDFText_ClosePage(text);
      _pdf.FPDF_ClosePage(page);
    }
  }

  /// A page as a picture, large enough to read small print in.
  PagePicture? pictureOf(int index) {
    // Older versions of Windows read no picture that is longer than 2600.
    const longest = 2500;
    final page = _pdf.FPDF_LoadPage(_document, index);
    if (page == nullptr) return null;
    try {
      final (wide, high) = (
        _pdf.FPDF_GetPageWidthF(page),
        _pdf.FPDF_GetPageHeightF(page),
      );
      if (wide <= 0 || high <= 0) return null;
      final scale = longest / math.max(wide, high);
      final width = math.max(1, (wide * scale).round());
      final height = math.max(1, (high * scale).round());
      return using((arena) {
        final grey = arena<Uint8>(width * height);
        final bitmap = _pdf.FPDFBitmap_CreateEx(
          width,
          height,
          FPDFBitmap_Gray,
          grey.cast(),
          width,
        );
        if (bitmap == nullptr) return null;
        grey.asTypedList(width * height).fillRange(0, width * height, 255);
        _pdf
          ..FPDF_RenderPageBitmap(bitmap, page, 0, 0, width, height, 0, 0)
          ..FPDFBitmap_Destroy(bitmap);
        return (
          grey: Uint8List.fromList(grey.asTypedList(width * height)),
          width: width,
          height: height,
        );
      });
    } finally {
      _pdf.FPDF_ClosePage(page);
    }
  }
}

BookText readPdf(Uint8List bytes, String fallback) {
  final pdf = PdfFile.open(bytes);
  try {
    final pages = [for (var i = 0; i < pdf.length; i++) pdf.linesOf(i)];
    final withWords = pages
        .where((lines) => lines.fold(0, (sum, line) => sum + line.length) > 50)
        .length;
    // A scan often has a title page or a stamp with text in it.
    if (withWords == 0 || pages.length >= 10 && withWords * 10 < pages.length) {
      throw const BookException(BookTrouble.noText);
    }
    return BookText(
      title: pdf.title ?? fallback,
      authors: pdf.authors,
      paragraphs: pdfParagraphs(pages, pdf.labels),
    );
  } finally {
    pdf.close();
  }
}

/// Programs often leave the name of a file where the title belongs.
bool _isTitle(String title) =>
    title.length > 2 &&
    !RegExp(
      r'^(microsoft word|untitled|sin título)|\.(docx?|indd|qx[dp]|pdf|rtf|tex|dvi)$',
      caseSensitive: false,
    ).hasMatch(title);

/// Puts the lines of [pages] together again as paragraphs. What stands at the
/// head or foot of many pages is left out.
List<Paragraph> pdfParagraphs(List<List<String>> pages, List<String> labels) {
  final own = [
    for (final lines in pages)
      [
        for (final line in lines)
          if (line.trim().isNotEmpty) line.trim(),
      ],
  ];
  String shape(String line) => line.replaceAll(RegExp(r'\d+'), '#');
  final edges = <String, int>{};
  for (final lines in own.where((lines) => lines.isNotEmpty)) {
    for (final line in {shape(lines.first), shape(lines.last)}) {
      edges[line] = (edges[line] ?? 0) + 1;
    }
  }
  bool isEdge(String line) => shape(line) == '#' || edges[shape(line)]! > 2;
  final found = <Paragraph>[];
  final words = StringBuffer();
  var start = 0;
  void end() {
    final text = oneLine('$words');
    words.clear();
    if (text.isEmpty) return;
    final label = labels[start];
    found.add((
      text: text,
      place: label.isEmpty ? 'page ${start + 1} of the PDF' : 'p. $label',
      page: start + 1,
    ));
  }

  for (final (i, lines) in own.indexed) {
    if (lines.isNotEmpty && isEdge(lines.first)) lines.removeAt(0);
    if (lines.isNotEmpty && isEdge(lines.last)) lines.removeLast();
    final full = lines.fold(0, (most, l) => l.length > most ? l.length : most);
    for (final line in lines) {
      if (words.isEmpty) start = i;
      final cut = _cutWord.firstMatch(line);
      if (cut != null) {
        words.write(line.substring(0, cut.start + 1));
        continue;
      }
      words.write('$line ');
      // A short line that ends a sentence ends the paragraph too.
      if (line.length < full * 0.85 && _sentenceEnd.hasMatch(line)) end();
    }
  }
  end();
  return found;
}

/// PDFium puts a sign of its own for the hyphen at the end of a line.
final _cutWord = RegExp(r'\p{L}[-\u00ad\u0002\ufffe]$', unicode: true);
final _sentenceEnd = RegExp(r'[.!?…:][»”"’)\]]*$');
