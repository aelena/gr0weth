import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// A text as it is on disk. The editor works with plain line ends, and
/// [encode] gives the file back the ones it had.
@immutable
class StoredText {
  const StoredText(this.content, {this.hasBom = false, this.hasCrlf = false});

  /// Throws a [FormatException] for anything but UTF-8, which the editor would
  /// spoil by saving.
  factory StoredText.decode(List<int> bytes) {
    final hasBom =
        bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF;
    final raw = const Utf8Decoder().convert(bytes, hasBom ? 3 : 0);
    return StoredText(
      raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
      hasBom: hasBom,
      hasCrlf: raw.contains('\r\n'),
    );
  }

  final String content;
  final bool hasBom;
  final bool hasCrlf;

  StoredText withContent(String content) =>
      StoredText(content, hasBom: hasBom, hasCrlf: hasCrlf);

  List<int> encode() => [
    if (hasBom) ...const [0xEF, 0xBB, 0xBF],
    ...utf8.encode(hasCrlf ? content.replaceAll('\n', '\r\n') : content),
  ];
}

/// The title of a text: its first line when that is a heading, and the name of
/// its file otherwise.
String titleOf(String content, String path) {
  final end = content.indexOf('\n');
  final first = end < 0 ? content : content.substring(0, end);
  final heading = RegExp(r'^ {0,3}#[ \t]+(.+?)(?:[ \t]+#+)?[ \t]*$');
  return heading.firstMatch(first)?[1] ?? p.basenameWithoutExtension(path);
}

/// A name that every system accepts for a file.
String fileNameFor(String title) {
  final plain = title
      .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (plain.isEmpty) return 'Untitled';
  final reserved = RegExp(
    r'^(con|prn|aux|nul|com\d|lpt\d)$',
    caseSensitive: false,
  );
  final short = plain.length > 100 ? plain.substring(0, 100).trim() : plain;
  return reserved.hasMatch(short) ? '$short text' : short;
}

/// The user's folder of Markdown files, which is the only truth about them.
class TextFolder {
  const TextFolder(this.root);

  final String root;

  /// Notes kept beside a text belong to it and are no text of their own.
  static bool isText(String path) {
    final name = p.basename(path).toLowerCase();
    return name.endsWith('.md') &&
        !name.endsWith('.notes.md') &&
        !name.startsWith('.');
  }

  /// Every text in the folder and those inside it, except hidden ones.
  Future<List<String>> list() async {
    final found = <String>[];
    Future<void> look(Directory folder) async {
      await for (final entry in folder.list(followLinks: false)) {
        final name = p.basename(entry.path);
        if (name.startsWith('.') || name == 'node_modules') continue;
        if (entry is Directory) {
          try {
            await look(entry);
          } on FileSystemException {
            // A folder that may not be read is as good as not there.
          }
        } else if (entry is File && isText(entry.path)) {
          found.add(entry.path);
        }
      }
    }

    await look(Directory(root));
    return found;
  }

  /// Null when the file is gone.
  Future<StoredText?> read(String path) async {
    try {
      return StoredText.decode(await File(path).readAsBytes());
    } on PathNotFoundException {
      return null;
    }
  }

  /// Writes beside the file first and then takes its place, so that a crash
  /// leaves either the old text or the new one.
  Future<void> write(String path, StoredText text) async {
    final beside = File(p.join(p.dirname(path), '.${p.basename(path)}.saving'));
    try {
      await beside.writeAsBytes(text.encode(), flush: true);
      await beside.rename(path);
    } on FileSystemException {
      if (await beside.exists()) await beside.delete();
      rethrow;
    }
  }

  /// A path in [folder] that no file has yet.
  Future<String> freePath(String name, {String? folder}) async {
    for (var number = 1; ; number++) {
      final path = p.join(
        folder ?? root,
        number == 1 ? '$name.md' : '$name ($number).md',
      );
      if (!await File(path).exists()) return path;
    }
  }

  /// Says when something in the folder may have changed. Phones have no such
  /// thing, and look again when the app comes back instead.
  Stream<void> changes() => FileSystemEntity.isWatchSupported
      ? Directory(root)
            .watch(recursive: true)
            .where((event) => isText(event.path) || event.isDirectory)
      : const Stream.empty();
}
