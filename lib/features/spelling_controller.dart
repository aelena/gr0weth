import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/spelling.dart';
import '../writing/writing_controller.dart';

/// Finds the language of a text and the mistakes in the lines on screen.
class SpellingController extends ChangeNotifier {
  SpellingController(this._spelling);

  final Spelling _spelling;
  List<String>? _languages;

  /// What is known about a line. A line never changes, so this holds until the
  /// language or the user's dictionary does.
  var _mistakes = Expando<List<TextRange>>();
  WritingController? _text;
  String? _language;
  var _isSure = false;

  /// Null when the system has no dictionary for this text.
  String? get language => _language;

  /// Whether the language has been looked for.
  bool get isSure => _isSure;

  List<TextRange> mistakesIn(Line line) => _mistakes[line] ?? const [];

  /// More than this share of unknown words is another language.
  static const _mostUnknown = 0.35;
  static const _enoughWords = 5;
  static const _sampleLength = 1500;

  /// Looks at [lines], which are on screen, unless that was done already.
  Future<void> look(WritingController text, List<Line> lines) async {
    try {
      if (text != _text) {
        _text = text;
        _isSure = false;
        _language = null;
        _mistakes = Expando();
      }
      if (!_isSure) await _findLanguage(text);
      final language = _language;
      if (language == null || text != _text) return;
      final known = _mistakes;
      var isNew = false;
      for (final line in lines) {
        if (known[line] != null) continue;
        final skipped = _skipped(line);
        known[line] = line.isCode || line.text.trim().isEmpty
            ? const []
            : [
                for (final range in await _spelling.check(language, line.text))
                  if (!skipped.any(
                    (s) => range.start < s.end && range.end > s.start,
                  ))
                    range,
              ];
        isNew = true;
      }
      if (isNew && known == _mistakes) notifyListeners();
    } on PlatformException {
      // Writing goes on without it.
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _findLanguage(WritingController text) async {
    final languages = _languages ??= await _spelling.languages();
    final sample = StringBuffer();
    var words = 0;
    for (final line in text.lines) {
      if (sample.length > _sampleLength) break;
      if (line.isCode) continue;
      sample.writeln(line.text);
      words += line.words;
    }
    // Too little to tell. It is asked again with the next words.
    if (words < _enoughWords) return;
    String? best;
    var fewest = _mostUnknown;
    for (final language in languages) {
      final found = await _spelling.check(language, sample.toString());
      final share = found.length / words;
      if (share < fewest) (best, fewest) = (language, share);
    }
    if (text != _text) return;
    _language = best;
    _isSure = true;
    notifyListeners();
  }

  /// Addresses and code are in no dictionary.
  static final _noWords = RegExp(
    r'`[^`]*`|\]\([^()\s]*\)|(?:https?://|www\.)\S+|\S*[\p{N}@_]\S*',
    unicode: true,
  );

  static List<Match> _skipped(Line line) =>
      _noWords.allMatches(line.text).toList();

  Future<List<String>> suggest(String word) async =>
      _language == null ? const [] : await _spelling.suggest(_language!, word);

  Future<void> add(String word) async {
    if (_language == null) return;
    await _spelling.add(_language!, word);
    _mistakes = Expando();
    notifyListeners();
  }
}
