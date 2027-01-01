import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../data/model_api.dart';
import '../data/secrets.dart';
import '../data/settings.dart';
import '../data/text_folder.dart';
import 'asking.dart';
import 'suggestion.dart';
import 'texts_controller.dart';

/// Asks when the user says so, and holds the answers for each text. It changes
/// a text only through [apply].
class AssistantController extends ChangeNotifier {
  AssistantController(this._settings, this._secrets) {
    _place = _settings.place;
  }

  final Settings _settings;
  final Secrets _secrets;

  Place? _place;
  Asking? _asking;
  Help? _asked;
  TextEntry? _about;
  String? _trouble;
  final _answers = <TextEntry, List<Suggestion>>{};
  final _sent = <TextEntry, Question>{};
  final _kept = <Suggestion>{};

  /// Null until the user has chosen one.
  Place? get place => _place;

  /// What is being asked about [entry].
  Help? askedFor(TextEntry entry) => _about == entry ? _asked : null;
  bool get isAsking => _asked != null;
  String? get trouble => _trouble;

  /// Null when nothing was asked yet.
  List<Suggestion>? of(TextEntry entry) => _answers[entry];
  bool isKept(Suggestion suggestion) => _kept.contains(suggestion);

  /// The last that was sent about [entry], for the user to read.
  String? sentFor(TextEntry entry) {
    final sent = _sent[entry];
    if (sent == null) return null;
    final body = const JsonEncoder.withIndent('  ')
        .convert(jsonDecode(sent.body));
    return [
      'POST ${sent.to}',
      for (final MapEntry(:key, :value) in sent.headers.entries) '$key: $value',
      '',
      // So that the text reads as a text.
      body.replaceAll(r'\n', '\n'),
    ].join('\n');
  }

  static String _secret(Place place) =>
      '${place.service.name} ${Uri.tryParse(place.address)?.host ?? ''}';

  Future<bool> hasKey(Place place) async {
    try {
      return await _secrets.read(_secret(place)) != null;
    } on PlatformException {
      return false;
    }
  }

  /// An empty [key] leaves the one that is there.
  Future<void> choose(Place place, {String key = ''}) async {
    _trouble = null;
    try {
      if (key.trim().isNotEmpty) {
        await _secrets.write(_secret(place), key.trim());
      }
      _place = place;
      _settings.rememberPlace(place);
    } on PlatformException {
      _trouble = 'The system did not keep the key, so nothing was changed.';
    }
    notifyListeners();
  }

  Future<void> forgetKey(Place place) async {
    try {
      await _secrets.write(_secret(place), null);
    } on PlatformException {
      _trouble = 'The system did not remove the key.';
    }
    notifyListeners();
  }

  /// Asks about the selection in [entry], or else the whole text.
  Future<void> ask(Help help, TextEntry entry) async {
    final place = _place;
    final writing = entry.writing;
    if (isAsking || place == null || writing == null) return;
    final selection = writing.selection;
    final text = selection.isCollapsed
        ? writing.text
        : writing.textIn(selection.start, selection.end);
    _trouble = null;
    if (text.trim().isEmpty) return;
    final asking = Asking();
    _asking = asking;
    _asked = help;
    _about = entry;
    notifyListeners();
    try {
      final key = place.service.takesKey
          ? await _secrets.read(_secret(place))
          : null;
      // A compatible service on the user's own computer may want none.
      if (key == null && place.service.takesKey && !place.service.hasAddress) {
        throw NoAnswer('There is no key for ${place.service.title} yet.');
      }
      if (asking.isOff) return;
      final question = questionFor(help, place, text);
      _sent[entry] = question;
      final answer = await asking.send(place, question, key);
      if (asking.isOff) return;
      final found = suggestionsIn(
        answer.words,
        help,
        text: text,
        model: answer.model,
      );
      _answers[entry] = [
        ...found,
        // The same word asked again takes the place of its last answer.
        ...?_answers[entry]?.where((s) => s.kind != help.name),
      ];
    } on NoAnswer catch (error) {
      if (!asking.isOff) _trouble = error.why;
    } on PlatformException {
      _trouble = 'The system does not give the key.';
    } finally {
      if (_asking == asking) {
        _asking = null;
        _asked = null;
        _about = null;
      }
      if (!_isGone) notifyListeners();
    }
  }

  @visibleForTesting
  void show(TextEntry entry, List<Suggestion> suggestions) {
    _answers[entry] = [...suggestions];
    notifyListeners();
  }

  void callOff() => _asking?.callOff();

  void dismiss(TextEntry entry, Suggestion suggestion) {
    _answers[entry]?.remove(suggestion);
    notifyListeners();
  }

  /// Where the passage stands now, or null when it is not there just once.
  TextSelection? find(TextEntry entry, Suggestion suggestion) {
    final passage = suggestion.passage;
    if (passage == null) return null;
    final text = entry.content;
    final at = text.indexOf(passage);
    if (at < 0 || text.indexOf(passage, at + 1) >= 0) return null;
    return TextSelection(baseOffset: at, extentOffset: at + passage.length);
  }

  /// Puts one error right.
  void apply(TextEntry entry, Suggestion suggestion) {
    final place = find(entry, suggestion);
    final (passage, correction) = (suggestion.passage, suggestion.correction);
    if (place == null || passage == null || correction == null) return;
    final change = difference(passage, correction);
    entry.writing!.replace(
      place.start + change.start,
      place.start + change.before,
      correction.substring(change.start, change.after),
    );
    dismiss(entry, suggestion);
  }

  Future<void> _keeping = Future.value();

  /// Writes [suggestion] into the notes beside the text.
  Future<void> keep(TextFolder folder, TextEntry entry, Suggestion suggestion) {
    if (!_kept.add(suggestion)) return _keeping;
    notifyListeners();
    return _keeping = _keeping.then((_) async {
      final path = notesPath(entry.path);
      try {
        final now = await folder.read(path);
        final before = now?.content ?? '# Notes on ${entry.title}\n';
        final content =
            '${before.trimRight()}\n\n${_note(suggestion, DateTime.now())}\n';
        await folder.write(
          path,
          now?.withContent(content) ??
              StoredText(content, hasBom: false, hasCrlf: false),
        );
      } on Exception {
        _kept.remove(suggestion);
        _trouble = 'Not kept: ${p.basename(path)} cannot be written.';
        if (!_isGone) notifyListeners();
      }
    });
  }

  static String notesPath(String path) =>
      '${p.withoutExtension(path)}.notes.md';

  static String _note(Suggestion suggestion, DateTime now) => [
    '## ${now.toIso8601String().substring(0, 10)} · ${suggestion.kind}'
        '${suggestion.model == null ? '' : ' · ${suggestion.model}'}',
    if (suggestion.passage case final passage?)
      '> ${passage.replaceAll('\n', '\n> ')}',
    if (suggestion.correction case final correction?) '→ $correction',
    if (suggestion.words.isNotEmpty) suggestion.words,
    ?suggestion.place,
  ].join('\n\n');

  var _isGone = false;

  @override
  void dispose() {
    _isGone = true;
    callOff();
    super.dispose();
  }
}
