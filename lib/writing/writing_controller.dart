import 'package:flutter/widgets.dart';

import 'formatting.dart';
import 'marks.dart';

/// One line of the source, which is one paragraph on the page.
///
/// Lines never change. An edit puts new ones in place of those it touches, so
/// whoever holds something worked out for a line knows when to do it again.
class Line {
  Line(this.text, this.fenceBefore);

  final String text;

  /// The mark of the code block that is open where this line starts.
  final String? fenceBefore;

  static final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');
  static final _word = RegExp(
    r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*",
    unicode: true,
  );

  late final String? _ownFence = _fence.firstMatch(text)?[1];

  late final bool isCode = fenceBefore != null || _ownFence != null;

  late final String? fenceAfter = switch ((fenceBefore, _ownFence)) {
    (null, final own) => own,
    (final open?, final own?) when own.startsWith(open) && text.trim() == own =>
      null,
    (final open, _) => open,
  };

  late final int words = _word.allMatches(text).length;
}

typedef _Change = ({
  int start,
  String removed,
  String added,
  TextSelection before,
  TextSelection after,
});

/// A text being written, kept line by line so that an edit in a long text costs
/// no more than one in a short text.
class WritingController extends ChangeNotifier {
  WritingController([String text = '']) {
    _put(0, 0, text);
  }

  var _lines = <Line>[Line('', null)];
  var _starts = <int>[0];
  var _selection = const TextSelection.collapsed(offset: 0);
  var _composing = TextRange.empty;
  final _done = <_Change>[];
  final _undone = <_Change>[];
  var _joins = false;
  var _composes = false;

  /// Another number after every change of the text itself.
  int get version => _version;
  var _version = 0;

  List<Line> get lines => _lines;
  TextSelection get selection => _selection;
  TextRange get composing => _composing;
  int get length => _starts.last + _lines.last.text.length;
  int get words => _lines.fold(0, (sum, line) => sum + line.words);
  bool get canUndo => _done.isNotEmpty;
  bool get canRedo => _undone.isNotEmpty;

  /// The whole text. Put together when asked, so not for every letter.
  String get text => _lines.map((line) => line.text).join('\n');

  set text(String value) {
    _put(0, length, value);
    _selection = const TextSelection.collapsed(offset: 0);
    _composing = TextRange.empty;
    _done.clear();
    _undone.clear();
    notifyListeners();
  }

  /// Puts a text from elsewhere in place of this one. Only what differs is
  /// replaced, so the caret stays with its words, and undo brings it back.
  void takeOver(String value) {
    final now = text;
    if (value == now) return;
    final shorter = now.length < value.length ? now.length : value.length;
    var start = 0;
    while (start < shorter &&
        now.codeUnitAt(start) == value.codeUnitAt(start)) {
      start++;
    }
    var tail = 0;
    while (tail < shorter - start &&
        now.codeUnitAt(now.length - 1 - tail) ==
            value.codeUnitAt(value.length - 1 - tail)) {
      tail++;
    }
    final end = now.length - tail;
    final added = value.substring(start, value.length - tail);
    int moved(int at) => at <= start
        ? at
        : at >= end
        ? at + added.length - (end - start)
        : start + added.length;
    replace(
      start,
      end,
      added,
      selection: TextSelection(
        baseOffset: moved(_selection.baseOffset),
        extentOffset: moved(_selection.extentOffset),
      ),
    );
  }

  int startOf(int line) => _starts[line];
  int endOf(int line) => _starts[line] + _lines[line].text.length;

  /// The line that holds [offset].
  int lineAt(int offset) {
    var (low, high) = (0, _starts.length - 1);
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_starts[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  String textIn(int start, int end) {
    if (start >= end) return '';
    final (first, last) = (lineAt(start), lineAt(end));
    if (first == last) {
      return _lines[first].text.substring(
        start - _starts[first],
        end - _starts[first],
      );
    }
    return [
      _lines[first].text.substring(start - _starts[first]),
      for (var i = first + 1; i < last; i++) _lines[i].text,
      _lines[last].text.substring(0, end - _starts[last]),
    ].join('\n');
  }

  void select(
    TextSelection selection, {
    TextRange composing = TextRange.empty,
  }) {
    if (selection == _selection && composing == _composing) return;
    _selection = selection.copyWith(
      baseOffset: selection.baseOffset.clamp(0, length),
      extentOffset: selection.extentOffset.clamp(0, length),
    );
    _composing = composing;
    _joins = false;
    notifyListeners();
  }

  /// Puts [added] in place of what is between [start] and [end].
  void replace(
    int start,
    int end,
    String added, {
    TextSelection? selection,
    TextRange composing = TextRange.empty,
  }) {
    added = added.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final removed = textIn(start, end);
    final change = (
      start: start,
      removed: removed,
      added: added,
      before: _selection,
      after: selection ?? TextSelection.collapsed(offset: start + added.length),
    );
    _put(start, end, added);
    _selection = change.after;
    _composing = composing;
    _remember(change);
    notifyListeners();
  }

  void replaceSelection(String added) =>
      replace(_selection.start, _selection.end, added);

  /// What Enter does, which goes on with a list or a quote.
  void newLine() {
    final line = lineAt(_selection.start);
    final from = _starts[line];
    final next = _selection.isCollapsed && !_lines[line].isCode
        ? continueLine(_lines[line].text, _selection.start - from)
        : null;
    if (next == null) return replaceSelection('\n');
    replace(
      from,
      endOf(line),
      next.text,
      selection: TextSelection.collapsed(offset: from + next.start),
    );
  }

  /// Puts [mark] around the selection, or takes it away again.
  void toggleMark(String mark) {
    final (first, last) = (lineAt(_selection.start), lineAt(_selection.end));
    // A mark holds within one paragraph only.
    if (first != last) return;
    final from = _starts[first];
    final edited = toggleAround(
      _lines[first].text,
      _selection.start - from,
      _selection.end - from,
      mark,
    );
    replace(
      from,
      endOf(first),
      edited.text,
      selection: TextSelection(
        baseOffset: from + edited.start,
        extentOffset: from + edited.end,
      ),
    );
  }

  static final _lineStart = RegExp(
    r'^[ \t]*(?:#{1,6}[ \t]+|(?:>[ \t]?)+|(?:[-*+]|\d{1,9}[.)])[ \t]+)?',
  );
  static final _sentenceEnd = RegExp(r'[.!?…]+["»”’)\]]*(?=\s)');

  /// Marks the selection, or else the sentence with the caret. In a mark of the
  /// same kind already, it takes that away. A note to oneself is new words, so
  /// without a selection it makes room for them.
  void mark(MarkKind kind) {
    final index = lineAt(_selection.start);
    if (index != lineAt(_selection.end)) return;
    final from = _starts[index];
    final line = _lines[index].text;
    final sign = kind.sign;
    final (start, end) = (_selection.start - from, _selection.end - from);
    for (final own in marksIn(line)) {
      if (own.kind == kind && own.start <= start && own.end >= end) {
        int moved(int at) =>
            from +
            own.start +
            (at - own.start - sign.length).clamp(0, own.words.length);
        replace(
          from + own.start,
          from + own.end,
          own.words,
          selection: TextSelection(
            baseOffset: moved(start),
            extentOffset: moved(end),
          ),
        );
        return;
      }
    }
    if (!_selection.isCollapsed) return toggleMark(sign);
    if (kind == MarkKind.note) {
      final gap = start > 0 && line[start - 1].trim().isNotEmpty ? ' ' : '';
      replace(
        _selection.start,
        _selection.start,
        '$gap$sign$sign',
        selection: TextSelection.collapsed(
          offset: _selection.start + gap.length + sign.length,
        ),
      );
      return;
    }
    var first = _lineStart.firstMatch(line)!.end;
    var last = line.trimRight().length;
    for (final stop in _sentenceEnd.allMatches(line)) {
      if (stop.end < start) {
        first = stop.end;
      } else {
        last = stop.end;
        break;
      }
    }
    while (first < last && line[first].trim().isEmpty) {
      first++;
    }
    if (first >= last) return;
    replace(
      from + first,
      from + last,
      '$sign${line.substring(first, last)}$sign',
      selection: TextSelection.collapsed(
        offset: from + start.clamp(first, last) + sign.length,
      ),
    );
  }

  void undo() => _step(_done, _undone, back: true);
  void redo() => _step(_undone, _done, back: false);

  void _step(List<_Change> from, List<_Change> to, {required bool back}) {
    if (from.isEmpty) return;
    final change = from.removeLast();
    to.add(change);
    final (now, then) = back
        ? (change.added, change.removed)
        : (change.removed, change.added);
    _put(change.start, change.start + now.length, then);
    _selection = back ? change.before : change.after;
    _composing = TextRange.empty;
    _joins = false;
    notifyListeners();
  }

  /// Letters typed one after the other are undone word by word. So is what an
  /// input method puts together from several keys.
  void _remember(_Change change) {
    _undone.clear();
    final last = _joins && _done.isNotEmpty ? _done.last : null;
    final typed = change.added.length == 1 && change.removed.isEmpty;
    final composed = _composes || !_composing.isCollapsed;
    final from = last == null ? -1 : change.start - last.start;
    final to = from + change.removed.length;
    if (last != null &&
        from >= 0 &&
        to <= last.added.length &&
        (composed || (typed && change.added.trim().isNotEmpty))) {
      _done.last = (
        start: last.start,
        removed: last.removed,
        added: last.added.replaceRange(from, to, change.added),
        before: last.before,
        after: change.after,
      );
    } else {
      _done.add(change);
    }
    _composes = !_composing.isCollapsed;
    _joins = typed || composed;
  }

  void _put(int start, int end, String added) {
    _version++;
    final (first, last) = (lineAt(start), lineAt(end));
    final whole =
        _lines[first].text.substring(0, start - _starts[first]) +
        added +
        _lines[last].text.substring(end - _starts[last]);
    var fence = _lines[first].fenceBefore;
    final fresh = <Line>[];
    for (final text in whole.split('\n')) {
      final line = Line(text, fence);
      fresh.add(line);
      fence = line.fenceAfter;
    }
    // A code block that opens or closes changes the lines after it.
    var next = last + 1;
    while (next < _lines.length && _lines[next].fenceBefore != fence) {
      final line = Line(_lines[next].text, fence);
      fresh.add(line);
      fence = line.fenceAfter;
      next++;
    }
    _lines = [..._lines.take(first), ...fresh, ..._lines.skip(next)];
    var at = 0;
    _starts = [
      for (final line in _lines)
        () {
          final start = at;
          at += line.text.length + 1;
          return start;
        }(),
    ];
  }
}
