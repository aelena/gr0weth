import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../data/plain.dart';
import '../data/settings.dart';
import '../data/text_folder.dart';
import '../writing/writing_controller.dart';

/// A text in the folder.
class TextEntry {
  TextEntry(this.path, this.stored);

  final String path;

  /// What the file held when it was last read or written.
  StoredText stored;

  /// Made when the text is first opened, and kept so that undo still works
  /// after a look at another one.
  WritingController? writing;

  /// The content that was last compared with [stored].
  bool hasEdits = false;

  String get content => writing?.text ?? stored.content;
  late String title = titleOf(stored.content, path);
  late String _plainContent = plain(stored.content);

  void _refresh() {
    final now = content;
    title = titleOf(now, path);
    _plainContent = plain(now);
  }
}

typedef Found = ({TextEntry entry, String? excerpt});

/// The texts of a folder, the one that is open, and how they are saved.
class TextsController extends ChangeNotifier {
  TextsController(this._settings, {this.saveRest = const Duration(seconds: 1)});

  final Settings _settings;

  /// How long typing pauses before the text is saved. Without a pause it is
  /// saved after [saveMost].
  final Duration saveRest;
  static const saveMost = Duration(seconds: 5);
  static const _lookRest = Duration(milliseconds: 400);

  TextFolder? _folder;
  var _entries = <TextEntry>[];
  TextEntry? _open;
  String? _notice;
  var _words = '';
  var _isLoading = false;
  Timer? _saving;
  Timer? _savingAtMost;
  Timer? _looking;
  StreamSubscription<void>? _watching;
  Future<void> _last = Future.value();

  TextFolder? get folder => _folder;
  TextEntry? get open => _open;
  bool get isLoading => _isLoading;
  bool get isEmpty => _entries.isEmpty;

  /// Something the user has to know, such as a text that could not be saved.
  String? get notice => _notice;

  void dismissNotice() => _say(null);

  void _say(String? notice) {
    _notice = notice;
    notifyListeners();
  }

  // ---- The folder

  /// Opens the folder of last time, or nothing when it is gone.
  Future<void> start({String? fallback}) async {
    final folder = _settings.folder ?? fallback;
    if (folder == null || !await Directory(folder).exists()) return;
    await openFolder(folder);
  }

  Future<void> openFolder(String root) async {
    await flush();
    await _watching?.cancel();
    _folder = TextFolder(root);
    _isLoading = true;
    _entries = [];
    _open = null;
    _words = '';
    notifyListeners();
    await _look();
    _isLoading = false;
    _settings.remember(folder: root);
    _watching = _folder!.changes().listen(
      (_) => lookSoon(),
      onError: (Object _) {
        // Without it, the folder is looked at when the window comes back.
      },
    );
    final last = _settings.lastText;
    final entry =
        _entries.where((e) => e.path == last).firstOrNull ??
        _entries.firstOrNull;
    entry == null ? notifyListeners() : choose(entry);
  }

  void lookSoon() {
    _looking?.cancel();
    _looking = Timer(_lookRest, look);
  }

  /// Takes over what other programs changed.
  Future<void> look() => _inTurn(_look);

  Future<void> _look() async {
    final folder = _folder;
    if (folder == null) return;
    final List<String> paths;
    try {
      paths = await folder.list();
    } on FileSystemException {
      return _say('The folder cannot be read: ${folder.root}');
    }
    final known = {for (final entry in _entries) entry.path: entry};
    final unreadable = <String>[];
    final entries = <TextEntry>[];
    for (final path in paths) {
      final entry = known.remove(path);
      final StoredText? now;
      try {
        now = await folder.read(path);
      } on Exception {
        // It may be held by another program for a moment, so a text that is
        // here already stays.
        entry == null ? unreadable.add(p.basename(path)) : entries.add(entry);
        continue;
      }
      if (now == null) continue;
      if (entry == null) {
        entries.add(TextEntry(path, now));
        continue;
      }
      entries.add(entry);
      // With edits of its own it is settled when it is saved.
      if (now.content != entry.stored.content && !entry.hasEdits) {
        _takeOver(entry, now);
      }
    }
    // A text that is open or not saved yet is not taken from under the user.
    entries.addAll(known.values.where((e) => e == _open || e.hasEdits));
    _entries = entries;
    _sort();
    if (unreadable.isNotEmpty) {
      _notice = 'Not readable as text: ${unreadable.join(', ')}';
    }
    notifyListeners();
  }

  void _takeOver(TextEntry entry, StoredText now) {
    entry.stored = now;
    final writing = entry.writing;
    if (writing != null) {
      _isTakingOver = true;
      writing.takeOver(now.content);
      _isTakingOver = false;
    }
    entry._refresh();
  }

  var _isTakingOver = false;

  void _sort() => _entries.sort((a, b) {
    final order = plain(a.title).compareTo(plain(b.title));
    return order != 0 ? order : a.path.compareTo(b.path);
  });

  /// The folder inside the user's folder that holds [entry], when it is not
  /// the folder itself.
  String? placeOf(TextEntry entry) {
    final place = p.relative(p.dirname(entry.path), from: _folder!.root);
    return place == '.' ? null : place;
  }

  // ---- The open text

  void choose(TextEntry entry) {
    if (entry == _open) return;
    unawaited(flush());
    if (entry.writing == null) {
      final writing = WritingController(entry.stored.content);
      var version = writing.version;
      writing.addListener(() {
        if (writing.version == version) return;
        version = writing.version;
        if (!_isTakingOver) _edited(entry);
      });
      entry.writing = writing;
    }
    _open = entry;
    _settings.remember(lastText: entry.path);
    notifyListeners();
  }

  Future<void> create(String title) async {
    final folder = _folder;
    if (folder == null) return;
    final name = title.trim();
    try {
      final path = await folder.freePath(fileNameFor(name));
      final text = StoredText(name.isEmpty ? '' : '# $name\n\n');
      await folder.write(path, text);
      final entry = TextEntry(path, text);
      _entries.add(entry);
      _sort();
      _words = '';
      choose(entry);
      entry.writing!.select(
        TextSelection.collapsed(offset: text.content.length),
      );
    } on FileSystemException catch (error) {
      _say('Could not make the text: ${_reason(error)}');
    }
  }

  void _edited(TextEntry entry) {
    entry.hasEdits = true;
    _saving?.cancel();
    _saving = Timer(saveRest, flush);
    _savingAtMost ??= Timer(saveMost, flush);
  }

  // ---- Saving

  /// Saves what is not saved yet. Safe to call at any time.
  Future<void> flush() {
    _saving?.cancel();
    _savingAtMost?.cancel();
    _savingAtMost = null;
    return _inTurn(() async {
      for (final entry in [..._entries]) {
        if (entry.hasEdits) await _save(entry);
      }
    });
  }

  /// One thing at a time touches the files.
  Future<void> _inTurn(Future<void> Function() act) =>
      _last = _last.then((_) => act());

  Future<void> _save(TextEntry entry) async {
    final folder = _folder!;
    final content = entry.writing!.text;
    entry.hasEdits = false;
    if (content == entry.stored.content) return;
    String? notice;
    try {
      StoredText? onDisk;
      try {
        onDisk = await folder.read(entry.path);
      } on FormatException {
        throw const FileSystemException('It is no longer readable as text');
      }
      if (onDisk == null) {
        notice = '“${entry.title}” had been removed, and is saved again.';
      } else if (onDisk.content != entry.stored.content &&
          onDisk.content != content) {
        final name = p.basenameWithoutExtension(entry.path);
        final other = await folder.freePath(
          '$name (other version)',
          folder: p.dirname(entry.path),
        );
        await folder.write(other, onDisk);
        _entries.add(TextEntry(other, onDisk));
        notice =
            'Another program changed “${entry.title}” too. '
            'Its version is in “${p.basenameWithoutExtension(other)}”.';
      }
      final text = (onDisk ?? entry.stored).withContent(content);
      await folder.write(entry.path, text);
      entry
        ..stored = text
        .._refresh();
      _sort();
      _notice = notice ?? (_failed ? null : _notice);
      _failed = false;
    } on FileSystemException catch (error) {
      entry.hasEdits = true;
      _failed = true;
      _notice = 'Not saved: ${_reason(error)} It will be tried again.';
      _saving?.cancel();
      _saving = Timer(saveMost, flush);
    }
    if (!_isDisposed) notifyListeners();
  }

  var _failed = false;

  static String _reason(FileSystemException error) {
    final said = error.osError?.message ?? error.message;
    return said.endsWith('.') ? said : '$said.';
  }

  // ---- Searching the folder

  String get words => _words;

  set words(String value) {
    if (value == _words) return;
    _words = value;
    // What is being written is found too.
    _open?._refresh();
    notifyListeners();
  }

  /// The texts with [words] in them, those with them in the title first.
  List<Found> get found {
    final looked = plain(_words.trim());
    if (looked.isEmpty) {
      return [for (final entry in _entries) (entry: entry, excerpt: null)];
    }
    final inTitle = <Found>[];
    final inText = <Found>[];
    for (final entry in _entries) {
      if (plain(entry.title).contains(looked)) {
        inTitle.add((entry: entry, excerpt: null));
        continue;
      }
      final at = entry._plainContent.indexOf(looked);
      if (at < 0) continue;
      inText.add((
        entry: entry,
        excerpt: _excerpt(entry.content, at, looked.length),
      ));
    }
    return [...inTitle, ...inText];
  }

  static final _signs = RegExp(
    r'^[ \t]*(?:#{1,6}|>)[ \t]+|##|\?\?|%%|\[\[|\]\]|[*`]+',
    multiLine: true,
  );

  static String _excerpt(String content, int at, int length) {
    const around = 30;
    var from = at - around;
    var to = at + length + around;
    if (from <= 0) {
      from = 0;
    } else {
      final space = content.indexOf(RegExp(r'\s'), from);
      if (space >= 0 && space < at) from = space + 1;
    }
    if (to >= content.length) {
      to = content.length;
    } else {
      final space = content.lastIndexOf(RegExp(r'\s'), to);
      if (space > at + length) to = space;
    }
    final words = content
        .substring(from, to)
        .replaceAll(_signs, '')
        .replaceAll(RegExp(r'\s+'), ' ');
    return '${from > 0 ? '… ' : ''}${words.trim()}${to < content.length ? ' …' : ''}';
  }

  var _isDisposed = false;

  @override
  void dispose() {
    _isDisposed = true;
    _saving?.cancel();
    _savingAtMost?.cancel();
    _looking?.cancel();
    _watching?.cancel();
    for (final entry in _entries) {
      entry.writing?.dispose();
    }
    super.dispose();
  }
}
