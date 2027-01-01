import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../design/tokens.dart';
import '../features/spelling_controller.dart';
import 'markdown_look.dart';
import 'writing_controller.dart';

/// A line with its letters in place.
class _Laid {
  _Laid(this.line, this.painter, {required this.isPlain});

  final Line line;
  final TextPainter painter;

  /// Whether it is drawn as it reads, without the caret or an input method.
  final bool isPlain;
  double top = 0;

  double get height => painter.height;
  double get bottom => top + height;
}

/// Lays out and draws a text line by line. After an edit only the lines that
/// changed are laid out again, and only those on screen are drawn.
class RenderWriting extends RenderBox {
  RenderWriting({
    required this._controller,
    required this._look,
    required this._scroll,
    required this.caretShows,
    required this.focusNode,
    required this.label,
    required this._scaler,
    required this._spelling,
  });

  final ValueListenable<bool> caretShows;
  final FocusNode focusNode;
  final String label;

  WritingController _controller;
  set controller(WritingController value) {
    if (value == _controller) return;
    if (attached) {
      _controller.removeListener(_changed);
      value.addListener(_changed);
    }
    _controller = value;
    _changed();
  }

  MarkdownLook _look;
  set look(MarkdownLook value) {
    if (value.colors == _look.colors) return;
    _look = value;
    _forget();
  }

  ScrollController _scroll;
  set scroll(ScrollController value) => _scroll = value;

  /// Says where the mistakes are in the lines on screen.
  SpellingController? _spelling;
  set spelling(SpellingController? value) {
    if (value == _spelling) return;
    if (attached) {
      _spelling?.removeListener(markNeedsPaint);
      value?.addListener(markNeedsPaint);
    }
    _spelling = value;
    markNeedsPaint();
  }

  TextScaler _scaler;
  set scaler(TextScaler value) {
    if (value == _scaler) return;
    _scaler = value;
    _forget();
  }

  var _laid = <_Laid>[];
  double _width = -1;

  void _forget() {
    for (final laid in _laid) {
      laid.painter.dispose();
    }
    _laid = [];
    markNeedsLayout();
  }

  void _changed() {
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.addListener(_changed);
    caretShows.addListener(markNeedsPaint);
    _spelling?.addListener(markNeedsPaint);
    focusNode.addListener(_changed);
  }

  @override
  void detach() {
    _controller.removeListener(_changed);
    caretShows.removeListener(markNeedsPaint);
    _spelling?.removeListener(markNeedsPaint);
    focusNode.removeListener(_changed);
    super.detach();
  }

  @override
  void dispose() {
    for (final laid in _laid) {
      laid.painter.dispose();
    }
    super.dispose();
  }

  // ---- Layout

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    if (width != _width) {
      _width = width;
      for (final laid in _laid) {
        laid.painter.layout(minWidth: width, maxWidth: width);
      }
    }
    _laid = _layLines(_controller.lines);
    var top = 0.0;
    for (final laid in _laid) {
      laid.top = top;
      top += laid.height;
    }
    size = constraints.constrain(Size(width, top));
  }

  List<_Laid> _layLines(List<Line> lines) {
    final old = _laid;
    final shorter = math.min(old.length, lines.length);
    var head = 0;
    while (head < shorter && identical(old[head].line, lines[head])) {
      head++;
    }
    var tail = 0;
    while (tail < shorter - head &&
        identical(
          old[old.length - 1 - tail].line,
          lines[lines.length - 1 - tail],
        )) {
      tail++;
    }
    for (var i = head; i < old.length - tail; i++) {
      old[i].painter.dispose();
    }
    final caretLine = focusNode.hasFocus
        ? _controller.lineAt(_controller.selection.extentOffset)
        : -1;
    return [
      for (var i = 0; i < lines.length; i++)
        _lay(
          i < head
              ? old[i]
              : i >= lines.length - tail
              ? old[i - lines.length + old.length]
              : null,
          i,
          hasCaret: i == caretLine,
        ),
    ];
  }

  _Laid _lay(_Laid? old, int index, {required bool hasCaret}) {
    if (old != null && old.isPlain && !hasCaret) return old;
    old?.painter.dispose();
    final line = _controller.lines[index];
    final composing = _controller.composing;
    final from = _controller.startOf(index);
    int within(int offset) => (offset - from).clamp(0, line.text.length);
    final painter = TextPainter(
      text: _look.spanOf(
        line,
        hasCaret: hasCaret,
        composing: hasCaret && composing.isValid
            ? TextRange(
                start: within(composing.start),
                end: within(composing.end),
              )
            : TextRange.empty,
      ),
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
    )..layout(minWidth: _width, maxWidth: _width);
    return _Laid(line, painter, isPlain: !hasCaret);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _laid.fold(0, (h, l) => h + l.height)),
  );

  // ---- Places. All of them in this box, and up to date after layout only.

  int _indexAt(double y) {
    var (low, high) = (0, _laid.length - 1);
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_laid[middle].top <= y) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// The offset in the text nearest to [place].
  /// Without the empty room that may follow the last line.
  double get textHeight =>
      _laid.isEmpty ? 0 : _laid.last.top + _laid.last.height;

  int offsetAt(Offset place) {
    final index = _indexAt(place.dy);
    final laid = _laid[index];
    final inside = Offset(
      place.dx,
      (place.dy - laid.top).clamp(0, math.max(0, laid.height - 0.1)),
    );
    return _controller.startOf(index) +
        laid.painter.getPositionForOffset(inside).offset;
  }

  (int, _Laid, TextPosition) _find(int offset) {
    final index = math.min(_controller.lineAt(offset), _laid.length - 1);
    return (
      index,
      _laid[index],
      TextPosition(offset: offset - _controller.startOf(index)),
    );
  }

  Rect caretRect(int offset) {
    final (_, laid, position) = _find(offset);
    final at = laid.painter.getOffsetForCaret(position, Rect.zero);
    final height = laid.painter.getFullHeightForCaret(position, Rect.zero);
    return Rect.fromLTWH(at.dx, laid.top + at.dy, WritingMetrics.caret, height);
  }

  /// The start or the end of the row on the page that holds [offset].
  int rowEdge(int offset, {required bool end}) {
    final (index, laid, position) = _find(offset);
    final row = laid.painter.getLineBoundary(position);
    return _controller.startOf(index) + (end ? row.end : row.start);
  }

  /// The middle of the row above or below the one that holds [offset]. Outside
  /// this box when there is none.
  double rowBeside(int offset, {required bool below}) {
    final (_, laid, position) = _find(offset);
    final caret = laid.painter.getOffsetForCaret(position, Rect.zero).dy;
    final middle =
        caret + laid.painter.getFullHeightForCaret(position, Rect.zero) / 2;
    var row = Rect.fromLTRB(0, 0, 0, laid.height);
    var top = 0.0;
    for (final metrics in laid.painter.computeLineMetrics()) {
      if (middle >= top && middle <= top + metrics.height) {
        row = Rect.fromLTRB(0, top, 0, top + metrics.height);
        break;
      }
      top += metrics.height;
    }
    const inside = 2.0;
    return laid.top + (below ? row.bottom + inside : row.top - inside);
  }

  /// The lines on screen, from the first to the one after the last.
  (int, int) visibleLines() {
    if (_laid.isEmpty || !_scroll.hasClients) return (0, 0);
    final position = _scroll.position;
    final first = _indexAt(position.pixels - position.viewportDimension / 2);
    final last = _indexAt(position.pixels + position.viewportDimension);
    return (first, last + 1);
  }

  /// A row of dots under each mistake, but not under a word being typed.
  void _paintMistakes(Canvas canvas, int index, Offset place) {
    final laid = _laid[index];
    final mistakes = _spelling?.mistakesIn(laid.line) ?? const [];
    if (mistakes.isEmpty) return;
    final caret =
        _controller.selection.extentOffset - _controller.startOf(index);
    final paint = Paint()..color = _look.colors.accent;
    for (final range in mistakes) {
      if (!laid.isPlain && caret == range.end) continue;
      final boxes = laid.painter.getBoxesForSelection(
        TextSelection(baseOffset: range.start, extentOffset: range.end),
      );
      for (final box in boxes) {
        final y = place.dy + box.bottom - WritingMetrics.dot;
        for (
          var x = place.dx + box.left + WritingMetrics.dot;
          x < place.dx + box.right;
          x += WritingMetrics.dotStep
        ) {
          canvas.drawCircle(Offset(x, y), WritingMetrics.dot, paint);
        }
      }
    }
  }

  // ---- Drawing

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    var (from, to) = (0.0, size.height);
    if (_scroll.hasClients) {
      // Where the screen starts in this box, padding included.
      final seen = _scroll.position.viewportDimension;
      from = _scroll.position.pixels - seen;
      to = _scroll.position.pixels + seen;
    }
    final selection = _controller.selection;
    final selected = Paint()..color = _look.colors.selection;
    for (var i = _indexAt(from); i < _laid.length && _laid[i].top <= to; i++) {
      final laid = _laid[i];
      final place = offset + Offset(0, laid.top);
      laid.painter.paint(canvas, place);
      _paintMistakes(canvas, i, place);
      final start = _controller.startOf(i);
      final end = _controller.endOf(i);
      if (selection.isCollapsed ||
          selection.start > end ||
          selection.end < start) {
        continue;
      }
      if (laid.line.text.isEmpty) {
        if (selection.end > end) {
          canvas.drawRect(place & Size(Space.s, laid.height), selected);
        }
        continue;
      }
      final boxes = laid.painter.getBoxesForSelection(
        TextSelection(
          baseOffset: math.max(0, selection.start - start),
          extentOffset: math.min(end, selection.end) - start,
        ),
        boxHeightStyle: .max,
      );
      for (final box in boxes) {
        canvas.drawRect(box.toRect().shift(place), selected);
      }
    }
    if (caretShows.value && selection.isCollapsed) {
      canvas.drawRect(
        caretRect(selection.extentOffset).shift(offset),
        Paint()..color = _look.colors.ink,
      );
    }
  }

  // ---- Screen readers hear the paragraph with the caret, as it is written.

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final line = _controller.lineAt(_controller.selection.extentOffset);
    final start = _controller.startOf(line);
    final text = _controller.lines[line].text;
    config
      ..isSemanticBoundary = true
      ..textDirection = TextDirection.ltr
      ..isTextField = true
      ..isMultiline = true
      ..isFocused = focusNode.hasFocus
      ..label = label
      ..value = text
      ..textSelection = TextSelection(
        baseOffset: (_controller.selection.baseOffset - start).clamp(
          0,
          text.length,
        ),
        extentOffset: _controller.selection.extentOffset - start,
      )
      ..onTap = focusNode.requestFocus;
  }
}
