import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_flutter/pdfium_flutter.dart';

import 'book_text.dart';

/// PDFium allows one caller at a time, so only the reading of the books, which
/// does one after another, may use this.
BookText readPdf(Uint8List bytes, String fallback) => using((arena) {
  final pdf = getPdfium()..FPDF_InitLibrary();
  // From memory, so that no name of a file can be a problem.
  final data = arena<Uint8>(bytes.length);
  data.asTypedList(bytes.length).setAll(0, bytes);
  final document = pdf.FPDF_LoadMemDocument64(
    data.cast(),
    bytes.length,
    nullptr,
  );
  if (document == nullptr) {
    throw BookException(
      pdf.FPDF_GetLastError() == FPDF_ERR_PASSWORD
          ? BookTrouble.protected
          : BookTrouble.damaged,
    );
  }
  try {
    String read(int Function(Pointer<Void> buffer, int length) get) {
      final length = get(nullptr, 0);
      if (length <= 2) return '';
      final buffer = arena<Uint8>(length + 2);
      get(buffer.cast(), length);
      return buffer.cast<Utf16>().toDartString(length: length ~/ 2 - 1);
    }

    String about(String name) => oneLine(
      read(
        (buffer, length) => pdf.FPDF_GetMetaText(
          document,
          name.toNativeUtf8(allocator: arena).cast(),
          buffer,
          length,
        ),
      ),
    );

    final pages = <List<String>>[];
    final labels = <String>[];
    for (var i = 0; i < pdf.FPDF_GetPageCount(document); i++) {
      pages.add(const LineSplitter().convert(_pageText(pdf, document, i)));
      labels.add(
        read(
          (buffer, length) =>
              pdf.FPDF_GetPageLabel(document, i, buffer, length),
        ).trim(),
      );
    }
    final withWords = pages
        .where((lines) => lines.fold(0, (sum, line) => sum + line.length) > 50)
        .length;
    // A scan often has a title page or a stamp with text in it.
    if (withWords == 0 || pages.length >= 10 && withWords * 10 < pages.length) {
      throw const BookException(BookTrouble.noText);
    }
    final title = about('Title');
    final author = about('Author');
    return BookText(
      title: _isTitle(title) ? title : fallback,
      authors: [if (author.isNotEmpty) author],
      paragraphs: pdfParagraphs(pages, labels),
    );
  } finally {
    pdf.FPDF_CloseDocument(document);
  }
});

String _pageText(PDFium pdf, FPDF_DOCUMENT document, int index) {
  final page = pdf.FPDF_LoadPage(document, index);
  if (page == nullptr) return '';
  final text = pdf.FPDFText_LoadPage(page);
  try {
    final count = text == nullptr ? 0 : pdf.FPDFText_CountChars(text);
    if (count <= 0) return '';
    return using((arena) {
      final buffer = arena<Uint16>(count * 2 + 2);
      final written = pdf.FPDFText_GetText(text, 0, count, buffer.cast());
      if (written <= 1) return '';
      return String.fromCharCodes(buffer.asTypedList(written - 1));
    });
  } finally {
    if (text != nullptr) pdf.FPDFText_ClosePage(text);
    pdf.FPDF_ClosePage(page);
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
