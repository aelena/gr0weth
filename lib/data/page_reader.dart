import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// A page as a picture, one byte of grey for each point.
typedef PagePicture = ({Uint8List grey, int width, int height});

/// There is nothing on this computer that reads the user's languages.
class NoPageReader implements Exception {
  const NoPageReader();
}

/// Makes out the words in the picture of a page.
abstract interface class PageReader {
  /// The lines from top to bottom, and none when there are no words.
  List<String> read(PagePicture page);

  /// The one of this system, which needs no connection, or null.
  static PageReader? ofSystem() =>
      Platform.isWindows || Platform.isMacOS ? const _SystemPageReader() : null;
}

typedef _Native = Int32 Function(
  Pointer<Uint8>,
  Int32,
  Int32,
  Pointer<Uint8>,
  Int32,
);
typedef _Read = int Function(Pointer<Uint8>, int, int, Pointer<Uint8>, int);

/// The other side is windows/runner/page_reader.cpp and
/// macos/Runner/PageReader.swift. It answers only when it is done, so this must
/// not run where the interface does.
class _SystemPageReader implements PageReader {
  const _SystemPageReader();

  static final _read = DynamicLibrary.executable()
      .lookupFunction<_Native, _Read>('gr0weth_read_page');

  /// More than any page has.
  static const _room = 1 << 18;

  @override
  List<String> read(PagePicture page) => using((arena) {
    final grey = arena<Uint8>(page.grey.length);
    grey.asTypedList(page.grey.length).setAll(0, page.grey);
    final words = arena<Uint8>(_room);
    final length = _read(grey, page.width, page.height, words, _room);
    if (length == -1) throw const NoPageReader();
    if (length <= 0) return const [];
    return const LineSplitter().convert(
      utf8.decode(words.asTypedList(length), allowMalformed: true),
    );
  });
}
