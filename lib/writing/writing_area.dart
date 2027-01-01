import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../features/spelling_controller.dart';
import '../ui/word_menu.dart';
import 'markdown_look.dart';
import 'marks.dart';
import 'render_writing.dart';
import 'writing_controller.dart';

/// Where a text is written. It lays out one paragraph at a time, because a
/// [TextField] does the whole text again for every letter: see
/// docs/decisions/long-texts.md.
class WritingArea extends StatefulWidget {
  const WritingArea({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.label,
    this.scrollController,
    this.padding = EdgeInsets.zero,
    this.blinks = true,
    this.spelling,
    this.titlesFor,
    this.onFollow,
    this.below,
  });

  final WritingController controller;
  final FocusNode focusNode;

  /// What a screen reader calls it.
  final String label;
  final ScrollController? scrollController;
  final EdgeInsets padding;

  /// Off in tests that draw pictures.
  final bool blinks;

  /// Null where the system has no spell checker for the app.
  final SpellingController? spelling;

  /// The titles that a link being typed can mean.
  final List<String> Function(String words)? titlesFor;

  /// Opens the text that a link means.
  final ValueChanged<String>? onFollow;

  /// What stands under the text and scrolls with it.
  final Widget? below;

  @override
  State<WritingArea> createState() => _WritingAreaState();
}

class _WritingAreaState extends State<WritingArea> with TextInputClient {
  final _page = GlobalKey();
  late final _ownScroll = ScrollController();
  TextInputConnection? _input;

  /// What the system's keyboard knows: the lines around the caret, not the
  /// whole text, which would cost more with every page.
  TextEditingValue _sent = TextEditingValue.empty;
  int _sentFrom = 0;

  Timer? _blink;
  final _caretShows = ValueNotifier(false);

  /// Where the caret wants to be while it moves up and down.
  double? _goalX;
  bool _moving = false;
  TextSelection? _dragFrom;
  var _taps = 1;

  WritingController get _text => widget.controller;
  ScrollController get _scroll => widget.scrollController ?? _ownScroll;
  RenderWriting get _render =>
      _page.currentContext!.findRenderObject()! as RenderWriting;

  @override
  void initState() {
    super.initState();
    _text.addListener(_changed);
    widget.focusNode.addListener(_focusChanged);
    _scroll.addListener(_spellSoon);
    widget.spelling?.addListener(_dictionaryChanged);
    _spellSoon();
  }

  @override
  void didUpdateWidget(WritingArea old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      _text.addListener(_changed);
      _tellKeyboard();
      _spellSoon();
    }
    if (old.focusNode != widget.focusNode) {
      old.focusNode.removeListener(_focusChanged);
      widget.focusNode.addListener(_focusChanged);
      _focusChanged();
    }
  }

  @override
  void dispose() {
    _text.removeListener(_changed);
    widget.focusNode.removeListener(_focusChanged);
    _blink?.cancel();
    _spell?.cancel();
    _scroll.removeListener(_spellSoon);
    widget.spelling?.removeListener(_dictionaryChanged);
    _input?.close();
    _caretShows.dispose();
    _ownScroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (!_moving) _goalX = null;
    _tellKeyboard();
    _restartBlink();
    _showCaret();
    _spellSoon();
    _offerTitles();
  }

  // ---- Links

  final _offer = OverlayPortalController();
  var _titles = <String>[];
  var _chosenTitle = 0;

  /// The link that was closed with Escape, so that it stays closed.
  int? _refused;

  ({int start, String words})? _openLink() {
    final selection = _text.selection;
    if (!selection.isCollapsed || !widget.focusNode.hasFocus) return null;
    final index = _text.lineAt(selection.start);
    if (_text.lines[index].isCode) return null;
    final from = _text.startOf(index);
    final link = openLinkAt(_text.lines[index].text, selection.start - from);
    return link == null ? null : (start: from + link.start, words: link.words);
  }

  void _offerTitles() {
    final titles = widget.titlesFor;
    final link = titles == null ? null : _openLink();
    if (link == null) _refused = null;
    final found = link == null || link.start == _refused
        ? const <String>[]
        : titles!(link.words).take(WritingMetrics.offered).toList();
    if (found.isEmpty) {
      if (_offer.isShowing) _offer.hide();
      _titles = [];
      return;
    }
    setState(() {
      if (!listEquals(found, _titles)) _chosenTitle = 0;
      _titles = found;
    });
    // The caret's place is known after the text is laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _titles.isNotEmpty) _offer.show();
    });
  }

  void _takeTitle(String title) {
    final link = _openLink();
    if (link == null) return;
    final end = _text.selection.start;
    final after = _text.textIn(end, math.min(end + 2, _text.length));
    _text.replace(link.start, after == ']]' ? end + 2 : end, '$title]]');
    widget.focusNode.requestFocus();
  }

  KeyEventResult _offerKey(FocusNode node, KeyEvent event) {
    if (!_offer.isShowing || _titles.isEmpty || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    void move(int by) =>
        setState(() => _chosenTitle = (_chosenTitle + by) % _titles.length);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        move(1);
      case LogicalKeyboardKey.arrowUp:
        move(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.tab:
        _takeTitle(_titles[_chosenTitle]);
      case LogicalKeyboardKey.escape:
        _refused = _openLink()?.start;
        _offerTitles();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _offered(BuildContext context) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final caret = _render.caretRect(_text.selection.extentOffset);
    final place = _render.localToGlobal(caret.bottomLeft, ancestor: overlay);
    final colors = AppColors.of(context);
    return CustomSingleChildLayout(
      delegate: BesidePlace(place, above: caret.height),
      child: TextFieldTapRegion(
        child: PaperBox(
          children: [
            for (final (i, title) in _titles.indexed)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _takeTitle(title),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.xs),
                  child: Text(
                    title,
                    style: AppType.body.copyWith(
                      color: i == _chosenTitle ? colors.accent : colors.inkSoft,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// What the link at [offset] means, or null.
  String? _linkAt(int offset) {
    final index = _text.lineAt(offset);
    final at = offset - _text.startOf(index);
    final line = _text.lines[index].text;
    bool holds(int start, int end) => start <= at && end >= at;
    for (final link in linksIn(line)) {
      if (holds(link.start, link.end)) return link.target;
    }
    for (final link in webLinkPattern.allMatches(line)) {
      final address = link[2]!.substring(1, link[2]!.length - 1);
      if (holds(link.start, link.end)) {
        return outsideAddress(address) == null ? null : address;
      }
    }
    for (final address in addressPattern.allMatches(line)) {
      if (holds(address.start, address.end)) return address[0];
    }
    return null;
  }

  void _followCaret() {
    if (_linkAt(_text.selection.extentOffset) case final target?) {
      widget.onFollow?.call(target);
    }
  }

  // ---- Spelling

  Timer? _spell;

  void _spellSoon() {
    if (widget.spelling == null) return;
    _spell?.cancel();
    _spell = Timer(Motion.spellingRest, _lookAtSpelling);
  }

  void _lookAtSpelling() {
    if (!mounted) return;
    final (first, last) = _render.visibleLines();
    widget.spelling!.look(_text, _text.lines.sublist(first, last));
  }

  String? _checkedIn;
  var _wasSure = false;

  /// A word was added, or the language found: the lines are looked at again.
  void _dictionaryChanged() {
    final spelling = widget.spelling!;
    if (spelling.language == _checkedIn && spelling.isSure == _wasSure) return;
    _checkedIn = spelling.language;
    _wasSure = spelling.isSure;
    _spellSoon();
  }

  // ---- The words on a right click

  Future<void> _openMenu(Offset place) async {
    final offset = _render.offsetAt(_render.globalToLocal(place));
    final selection = _text.selection;
    if (selection.isCollapsed ||
        offset < selection.start ||
        offset > selection.end) {
      _text.select(TextSelection.collapsed(offset: offset));
    }
    final index = _text.lineAt(offset);
    final from = _text.startOf(index);
    final spelling = widget.spelling;
    final mistake = spelling
        ?.mistakesIn(_text.lines[index])
        .where((m) => from + m.start <= offset && from + m.end >= offset)
        .firstOrNull;
    final word = mistake?.textInside(_text.lines[index].text);
    final better = word == null
        ? const <String>[]
        : await spelling!.suggest(word);
    if (!mounted) return;
    final version = _text.version;
    final target = widget.onFollow == null ? null : _linkAt(offset);
    final hasWords = !_text.selection.isCollapsed;
    await showWordMenu(context, place, [
      for (final other in better)
        (
          word: other,
          isQuoted: true,
          act: () {
            if (_text.version != version) return;
            _text.replace(from + mistake!.start, from + mistake.end, other);
          },
        ),
      if (word != null)
        (
          word: 'add to dictionary',
          isQuoted: false,
          act: () async {
            await spelling!.add(word);
            _spellSoon();
          },
        ),
      if (target != null)
        (
          word: 'open link',
          isQuoted: false,
          act: () => widget.onFollow!(target),
        ),
      for (final kind in MarkKind.values)
        (word: kind.name, isQuoted: false, act: () => _text.mark(kind)),
      if (hasWords) ...[
        (word: 'cut', isQuoted: false, act: () => _copy(cuts: true)),
        (word: 'copy', isQuoted: false, act: () => _copy(cuts: false)),
      ],
      (word: 'paste', isQuoted: false, act: _paste),
      (
        word: 'select all',
        isQuoted: false,
        act: () => _text.select(
          TextSelection(baseOffset: 0, extentOffset: _text.length),
        ),
      ),
    ]);
  }

  // ---- Focus and the caret

  void _focusChanged() {
    if (widget.focusNode.hasFocus) {
      _attach();
    } else {
      _input?.close();
      _input = null;
      if (!_text.composing.isCollapsed) _text.select(_text.selection);
    }
    _restartBlink();
  }

  void _restartBlink() {
    _blink?.cancel();
    _caretShows.value = widget.focusNode.hasFocus;
    if (!widget.focusNode.hasFocus || !widget.blinks) return;
    _blink = Timer.periodic(
      Motion.blink,
      (_) => _caretShows.value = !_caretShows.value,
    );
  }

  void _showCaret() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final caret = _render.caretRect(_text.selection.extentOffset);
      final position = _scroll.position;
      final top = caret.top + widget.padding.top;
      final bottom = caret.bottom + widget.padding.top;
      const room = Space.xxl;
      if (top - room < position.pixels) {
        _scroll.jumpTo(math.max(0, top - room));
      } else if (bottom + room > position.pixels + position.viewportDimension) {
        _scroll.jumpTo(
          math.min(
            position.maxScrollExtent,
            bottom + room - position.viewportDimension,
          ),
        );
      }
      _tellPlace();
    });
  }

  // ---- The system's keyboard

  void _attach() {
    if (_input?.attached ?? false) return;
    _input = TextInput.attach(
      this,
      TextInputConfiguration(
        viewId: View.of(context).viewId,
        inputType: TextInputType.multiline,
        inputAction: TextInputAction.newline,
        textCapitalization: TextCapitalization.sentences,
        keyboardAppearance: Theme.of(context).brightness,
      ),
    );
    _sent = TextEditingValue.empty;
    _tellKeyboard(always: true);
    _input!.show();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tellPlace());
  }

  /// The lines of the selection, and the one before, so that a phone's keyboard
  /// can delete backwards over the start of a line.
  (int, TextEditingValue) _window() {
    final selection = _text.selection;
    final first = math.max(0, _text.lineAt(selection.start) - 1);
    final last = _text.lineAt(selection.end);
    final from = _text.startOf(first);
    final composing = _text.composing;
    return (
      from,
      TextEditingValue(
        text: _text.textIn(from, _text.endOf(last)),
        selection: TextSelection(
          baseOffset: selection.baseOffset - from,
          extentOffset: selection.extentOffset - from,
        ),
        composing: composing.isValid
            ? TextRange(
                start: composing.start - from,
                end: composing.end - from,
              )
            : TextRange.empty,
      ),
    );
  }

  void _tellKeyboard({bool always = false}) {
    if (!(_input?.attached ?? false)) return;
    final (from, value) = _window();
    _sentFrom = from;
    if (value == _sent && !always) return;
    _sent = value;
    _input!.setEditingState(value);
  }

  /// Where the caret is, so that an input method opens beside it.
  void _tellPlace() {
    if (!mounted || !(_input?.attached ?? false)) return;
    final render = _render;
    final caret = render.caretRect(_text.selection.extentOffset);
    _input!
      ..setEditableSizeAndTransform(render.size, render.getTransformTo(null))
      ..setCaretRect(caret)
      ..setComposingRect(caret);
  }

  @override
  TextEditingValue get currentTextEditingValue => _sent;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    final old = _sent;
    final from = _sentFrom;
    _sent = value;
    TextRange shifted(TextRange range) => range.isValid
        ? TextRange(start: range.start + from, end: range.end + from)
        : TextRange.empty;
    final selection = value.selection.isValid
        ? TextSelection(
            baseOffset: value.selection.baseOffset + from,
            extentOffset: value.selection.extentOffset + from,
          )
        : _text.selection;
    if (value.text == old.text) {
      _text.select(selection, composing: shifted(value.composing));
      return;
    }
    final shorter = math.min(old.text.length, value.text.length);
    // What is the same before the caret has not changed, even when the letter
    // typed is the same as the one after it.
    final most = value.selection.isValid
        ? math.min(
            shorter,
            math.min(value.selection.start, old.selection.start),
          )
        : shorter;
    var start = 0;
    while (start < most && old.text[start] == value.text[start]) {
      start++;
    }
    var tail = 0;
    while (tail < shorter - start &&
        old.text[old.text.length - 1 - tail] ==
            value.text[value.text.length - 1 - tail]) {
      tail++;
    }
    final added = value.text.substring(start, value.text.length - tail);
    final (first, last) = (from + start, from + old.text.length - tail);
    if (added == '\n') {
      _text
        ..select(TextSelection(baseOffset: first, extentOffset: last))
        ..newLine();
      return;
    }
    _text.replace(
      first,
      last,
      added,
      selection: selection,
      composing: shifted(value.composing),
    );
  }

  @override
  void performAction(TextInputAction action) {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _input?.connectionClosedReceived();
    _input = null;
    widget.focusNode.unfocus();
  }

  /// How macOS says which key was pressed.
  @override
  void performSelector(String selectorName) {
    final intent = intentForMacOSSelector(selectorName);
    final context = primaryFocus?.context;
    if (intent != null && context != null) Actions.invoke(context, intent);
  }

  // ---- Keys

  void _moveTo(int offset, {required bool collapse, bool keepsGoal = false}) {
    _moving = keepsGoal;
    _text.select(
      collapse
          ? TextSelection.collapsed(offset: offset)
          : TextSelection(
              baseOffset: _text.selection.baseOffset,
              extentOffset: offset,
            ),
    );
    _moving = false;
  }

  int _letter(int at, {required bool forward}) {
    final line = _text.lineAt(at);
    final from = _text.startOf(line);
    if (forward) {
      final after = _text.textIn(at, _text.endOf(line));
      if (after.isEmpty) return math.min(at + 1, _text.length);
      return at + after.characters.first.length;
    }
    final before = _text.textIn(from, at);
    if (before.isEmpty) return math.max(at - 1, 0);
    return at - before.characters.last.length;
  }

  static final _wordOrSigns = RegExp(
    r"[\p{L}\p{N}_'’]+|[^\p{L}\p{N}_'’\s]+",
    unicode: true,
  );

  /// The start of the word before [at], or the end of the one after.
  int _word(int at, {required bool forward}) {
    final line = _text.lineAt(at);
    final from = _text.startOf(line);
    final words = _wordOrSigns.allMatches(_text.lines[line].text);
    if (forward) {
      for (final word in words) {
        if (from + word.end > at) return from + word.end;
      }
      final end = _text.endOf(line);
      return at < end ? end : math.min(at + 1, _text.length);
    }
    for (final word in words.toList().reversed) {
      if (from + word.start < at) return from + word.start;
    }
    return at > from ? from : math.max(at - 1, 0);
  }

  void _vertically(
    double Function(Rect caret) target, {
    required bool collapse,
  }) {
    final at = _text.selection.extentOffset;
    final caret = _render.caretRect(at);
    final x = _goalX ?? caret.left;
    final y = target(caret);
    final offset = y < 0
        ? 0
        : y > _render.textHeight
        ? _text.length
        : _render.offsetAt(Offset(x, y));
    _moveTo(offset, collapse: collapse, keepsGoal: true);
    _goalX = x;
  }

  void _byLetter(ExtendSelectionByCharacterIntent intent) {
    final selection = _text.selection;
    // An arrow leaves a selection at the side it points to.
    final to = intent.collapseSelection && !selection.isCollapsed
        ? (intent.forward ? selection.end : selection.start)
        : _letter(selection.extentOffset, forward: intent.forward);
    _moveTo(to, collapse: intent.collapseSelection);
  }

  void _delete(int Function(int at) edge) {
    final selection = _text.selection;
    if (!selection.isCollapsed) return _text.replaceSelection('');
    final (at, to) = (selection.start, edge(selection.start));
    if (at != to) _text.replace(math.min(at, to), math.max(at, to), '');
  }

  void _copy({required bool cuts}) {
    final selection = _text.selection;
    if (selection.isCollapsed) return;
    Clipboard.setData(
      ClipboardData(text: _text.textIn(selection.start, selection.end)),
    );
    if (cuts) _text.replaceSelection('');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text case final text? when mounted) _text.replaceSelection(text);
  }

  static CallbackAction<T> _on<T extends Intent>(void Function(T) act) =>
      CallbackAction<T>(
        onInvoke: (intent) {
          act(intent);
          return null;
        },
      );

  late final _actions = <Type, Action<Intent>>{
    DeleteCharacterIntent: _on<DeleteCharacterIntent>(
      (i) => _delete((at) => _letter(at, forward: i.forward)),
    ),
    DeleteToNextWordBoundaryIntent: _on<DeleteToNextWordBoundaryIntent>(
      (i) => _delete((at) => _word(at, forward: i.forward)),
    ),
    DeleteToLineBreakIntent: _on<DeleteToLineBreakIntent>(
      (i) => _delete((at) => _render.rowEdge(at, end: i.forward)),
    ),
    ExtendSelectionByCharacterIntent: _on<ExtendSelectionByCharacterIntent>(
      _byLetter,
    ),
    ExtendSelectionToNextWordBoundaryIntent:
        _on<ExtendSelectionToNextWordBoundaryIntent>(
          (i) => _moveTo(
            _word(_text.selection.extentOffset, forward: i.forward),
            collapse: i.collapseSelection,
          ),
        ),
    ExtendSelectionToNextWordBoundaryOrCaretLocationIntent:
        _on<ExtendSelectionToNextWordBoundaryOrCaretLocationIntent>(
          (i) => _moveTo(
            _word(_text.selection.extentOffset, forward: i.forward),
            collapse: i.collapseSelection,
          ),
        ),
    ExtendSelectionToLineBreakIntent: _on<ExtendSelectionToLineBreakIntent>(
      (i) => _moveTo(
        _render.rowEdge(_text.selection.extentOffset, end: i.forward),
        collapse: i.collapseSelection,
      ),
    ),
    ExpandSelectionToLineBreakIntent: _on<ExpandSelectionToLineBreakIntent>(
      (i) => _moveTo(
        _render.rowEdge(_text.selection.extentOffset, end: i.forward),
        collapse: false,
      ),
    ),
    ExtendSelectionToDocumentBoundaryIntent:
        _on<ExtendSelectionToDocumentBoundaryIntent>(
          (i) => _moveTo(
            i.forward ? _text.length : 0,
            collapse: i.collapseSelection,
          ),
        ),
    ExpandSelectionToDocumentBoundaryIntent:
        _on<ExpandSelectionToDocumentBoundaryIntent>(
          (i) => _moveTo(i.forward ? _text.length : 0, collapse: false),
        ),
    ExtendSelectionVerticallyToAdjacentLineIntent:
        _on<ExtendSelectionVerticallyToAdjacentLineIntent>(
          (i) => _vertically(
            (caret) => _render.rowBeside(
              _text.selection.extentOffset,
              below: i.forward,
            ),
            collapse: i.collapseSelection,
          ),
        ),
    ExtendSelectionVerticallyToAdjacentPageIntent:
        _on<ExtendSelectionVerticallyToAdjacentPageIntent>((i) {
          final page = _scroll.position.viewportDimension - Space.xxl;
          _vertically(
            (caret) => caret.center.dy + (i.forward ? page : -page),
            collapse: i.collapseSelection,
          );
        }),
    SelectAllTextIntent: _on<SelectAllTextIntent>(
      (_) => _text.select(
        TextSelection(baseOffset: 0, extentOffset: _text.length),
      ),
    ),
    CopySelectionTextIntent: _on<CopySelectionTextIntent>(
      (i) => _copy(cuts: i.collapseSelection),
    ),
    PasteTextIntent: _on<PasteTextIntent>((_) => _paste()),
    UndoTextIntent: _on<UndoTextIntent>((_) => _text.undo()),
    RedoTextIntent: _on<RedoTextIntent>((_) => _text.redo()),
    _SignIntent: _on<_SignIntent>((i) => _text.toggleMark(i.sign)),
    _MarkIntent: _on<_MarkIntent>((i) => _text.mark(i.kind)),
    _FollowIntent: _on<_FollowIntent>((_) => _followCaret()),
  };

  static final _shortcuts = <ShortcutActivator, Intent>{
    for (final (key, intent) in const [
      (LogicalKeyboardKey.keyB, _SignIntent('**')),
      (LogicalKeyboardKey.keyI, _SignIntent('*')),
      (LogicalKeyboardKey.digit1, _MarkIntent(MarkKind.revise)),
      (LogicalKeyboardKey.digit2, _MarkIntent(MarkKind.check)),
      (LogicalKeyboardKey.digit3, _MarkIntent(MarkKind.note)),
      (LogicalKeyboardKey.enter, _FollowIntent()),
    ])
      if (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.iOS)
        SingleActivator(key, meta: true): intent
      else
        SingleActivator(key, control: true): intent,
  };

  // ---- Mouse and fingers

  TextSelection _around(int offset) {
    if (_taps == 1) return TextSelection.collapsed(offset: offset);
    final line = _text.lineAt(offset);
    final from = _text.startOf(line);
    if (_taps == 2) {
      for (final word in _wordOrSigns.allMatches(_text.lines[line].text)) {
        if (from + word.start <= offset && from + word.end >= offset) {
          return TextSelection(
            baseOffset: from + word.start,
            extentOffset: from + word.end,
          );
        }
      }
      return TextSelection.collapsed(offset: offset);
    }
    return TextSelection(baseOffset: from, extentOffset: _text.endOf(line));
  }

  void _pressed(TapDragDownDetails details) {
    widget.focusNode.requestFocus();
    _attachAgain();
    _taps = (details.consecutiveTapCount - 1) % 3 + 1;
    final offset = _render.offsetAt(
      _render.globalToLocal(details.globalPosition),
    );
    if (_taps == 1 && HardwareKeyboard.instance.isShiftPressed) {
      _dragFrom = TextSelection.collapsed(offset: _text.selection.baseOffset);
      _moveTo(offset, collapse: false);
      return;
    }
    final keys = HardwareKeyboard.instance;
    if (_taps == 1 && (keys.isControlPressed || keys.isMetaPressed)) {
      if (_linkAt(offset) case final target?) {
        _dragFrom = null;
        widget.onFollow?.call(target);
        return;
      }
    }
    _dragFrom = _around(offset);
    _text.select(_dragFrom!);
  }

  /// A phone's keyboard can be closed while the text keeps the focus.
  void _attachAgain() {
    if (!widget.focusNode.hasFocus) return;
    _attach();
    _input?.show();
  }

  void _dragged(TapDragUpdateDetails details) {
    final from = _dragFrom;
    if (from == null) return;
    final to = _around(
      _render.offsetAt(_render.globalToLocal(details.globalPosition)),
    );
    _text.select(
      to.start < from.start
          ? TextSelection(baseOffset: from.end, extentOffset: to.start)
          : TextSelection(
              baseOffset: from.start,
              extentOffset: math.max(from.end, to.end),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Actions(
      actions: _actions,
      child: Shortcuts(
        shortcuts: _shortcuts,
        child: Focus(
          focusNode: widget.focusNode,
          onKeyEvent: _offerKey,
          child: OverlayPortal(
            controller: _offer,
            overlayChildBuilder: _offered,
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                controller: _scroll,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: math.max(
                          0,
                          constraints.maxHeight -
                              (widget.below == null
                                  ? 0
                                  : WritingMetrics.linksHere),
                        ),
                      ),
                      child: _pressable(colors),
                    ),
                    ?widget.below,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The text with the room around it, where it can be pressed.
  Widget _pressable(AppColors colors) => MouseRegion(
    cursor: SystemMouseCursors.text,
    child: RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        TapAndPanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapAndPanGestureRecognizer>(
              () => TapAndPanGestureRecognizer(
                supportedDevices: const {
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              (it) => it
                ..dragStartBehavior = DragStartBehavior.down
                ..onTapDown = _pressed
                ..onDragUpdate = _dragged,
            ),
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(
                supportedDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                },
              ),
              (it) => it.onLongPressStart = (details) {
                widget.focusNode.requestFocus();
                _taps = 2;
                _text.select(
                  _around(
                    _render.offsetAt(
                      _render.globalToLocal(details.globalPosition),
                    ),
                  ),
                );
                _openMenu(details.globalPosition);
              },
            ),
        // A finger that moves scrolls, and one that rests writes.
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(
                supportedDevices: const {
                  PointerDeviceKind.touch,
                  PointerDeviceKind.stylus,
                  PointerDeviceKind.mouse,
                  PointerDeviceKind.trackpad,
                },
              ),
              (it) => it
                ..onSecondaryTapUp = (details) {
                  widget.focusNode.requestFocus();
                  _openMenu(details.globalPosition);
                }
                ..onTapUp = (details) {
                  // The mouse has done its work when it was pressed.
                  if (details.kind == PointerDeviceKind.mouse ||
                      details.kind == PointerDeviceKind.trackpad) {
                    return;
                  }
                  widget.focusNode.requestFocus();
                  _attachAgain();
                  _moveTo(
                    _render.offsetAt(
                      _render.globalToLocal(details.globalPosition),
                    ),
                    collapse: true,
                  );
                },
            ),
      },
      child: Padding(
        padding: widget.padding,
        child: _Page(
          key: _page,
          controller: _text,
          look: MarkdownLook(colors),
          scroll: _scroll,
          caretShows: _caretShows,
          focusNode: widget.focusNode,
          label: widget.label,
          scaler: MediaQuery.textScalerOf(context),
          spelling: widget.spelling,
        ),
      ),
    ),
  );
}

class _SignIntent extends Intent {
  const _SignIntent(this.sign);

  final String sign;
}

class _MarkIntent extends Intent {
  const _MarkIntent(this.kind);

  final MarkKind kind;
}

class _FollowIntent extends Intent {
  const _FollowIntent();
}

class _Page extends LeafRenderObjectWidget {
  const _Page({
    super.key,
    required this.controller,
    required this.look,
    required this.scroll,
    required this.caretShows,
    required this.focusNode,
    required this.label,
    required this.scaler,
    required this.spelling,
  });

  final WritingController controller;
  final MarkdownLook look;
  final ScrollController scroll;
  final ValueListenable<bool> caretShows;
  final FocusNode focusNode;
  final String label;
  final TextScaler scaler;
  final SpellingController? spelling;

  @override
  RenderWriting createRenderObject(BuildContext context) => RenderWriting(
    controller: controller,
    look: look,
    scroll: scroll,
    caretShows: caretShows,
    focusNode: focusNode,
    label: label,
    scaler: scaler,
    spelling: spelling,
  );

  @override
  void updateRenderObject(BuildContext context, RenderWriting render) => render
    ..controller = controller
    ..look = look
    ..scroll = scroll
    ..scaler = scaler
    ..spelling = spelling;
}
