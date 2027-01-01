import 'dart:io';

/// Windows lets go of a watched folder a moment after the watching ends.
Future<void> removeFolder(Directory folder) async {
  for (var tries = 1; ; tries++) {
    try {
      return folder.deleteSync(recursive: true);
    } on FileSystemException {
      if (tries == 20) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
