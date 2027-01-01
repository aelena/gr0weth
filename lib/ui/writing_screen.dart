import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../features/assistant_controller.dart';
import '../features/books_controller.dart';
import '../features/spelling_controller.dart';
import '../features/texts_controller.dart';
import '../writing/marks.dart';
import '../writing/writing_area.dart';
import '../writing/writing_controller.dart';
import 'assistant_margin.dart';
import 'find_line.dart';
import 'linked_from.dart';
import 'marks_margin.dart';
import 'texts_list.dart';
import 'word_button.dart';
import 'word_menu.dart';

/// The texts on the left, writing in the middle, the assistant on the right.
/// Only the writing stays while the user types.
class WritingScreen extends StatefulWidget {
  const WritingScreen({
    super.key,
    required this.texts,
    this.spelling,
    this.assistant,
    this.onChooseFolder,
    this.onExport,
    this.onOpen,
    this.onAddQuotes,
    this.books,
    this.onChooseBooks,
    this.blinks = true,
  });

  final TextsController texts;
  final SpellingController? spelling;

  final AssistantController? assistant;

  /// Null where the system has no folders to choose from.
  final Future<void> Function()? onChooseFolder;

  /// Asks for a place and writes there, the open text or all of them.
  final Future<void> Function({required bool isWhole})? onExport;

  /// Opens an address outside the app.
  final Future<void> Function(Uri address)? onOpen;

  /// Asks for exports of Scholion and takes them in.
  final Future<void> Function()? onAddQuotes;

  /// Null where there is no folder of books to read.
  final BooksController? books;
  final Future<void> Function()? onChooseBooks;
  final bool blinks;

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen> {
  final _focus = FocusNode(debugLabel: 'writing');
  final _findFocus = FocusNode(debugLabel: 'find');
  final _searchFocus = FocusNode(debugLabel: 'search');
  final _scroll = ScrollController();
  late final AppLifecycleListener _life;

  var _showsTexts = true;
  var _showsMargin = false;

  /// The marks take the place of the assistant.
  var _showsMarks = false;

  /// In a narrow window the list takes the place of the text.
  var _showsListOnly = false;
  var _isNaming = false;
  var _finds = false;
  var _findsFirst = '';

  /// Whether everything but the text is out of sight.
  final _isQuiet = ValueNotifier(false);
  TextEntry? _shown;
  int? _version;

  TextsController get _texts => widget.texts;
  WritingController? get _text => _texts.open?.writing;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(
      onResume: _texts.look,
      onInactive: _texts.settle,
      onExitRequested: () async {
        await _texts.settle();
        return AppExitResponse.exit;
      },
    );
    _texts.addListener(_textsChanged);
    _textsChanged();
  }

  @override
  void dispose() {
    _life.dispose();
    _texts.removeListener(_textsChanged);
    _shown?.writing?.removeListener(_typed);
    _focus.dispose();
    _findFocus.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    _isQuiet.dispose();
    super.dispose();
  }

  void _textsChanged() {
    final open = _texts.open;
    if (open == _shown) return;
    _shown?.writing?.removeListener(_typed);
    _shown = open;
    _version = _text?.version;
    _text?.addListener(_typed);
    _finds = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (open != null) _focus.requestFocus();
  }

  void _typed() {
    if (_text!.version == _version) return;
    _version = _text!.version;
    if (_focus.hasFocus) _isQuiet.value = true;
  }

  // ---- What the words and keys do

  void _choose(TextEntry entry) {
    final words = _texts.words.trim();
    _texts.choose(entry);
    setState(() {
      _showsListOnly = false;
      // A text found by its words opens at them.
      _finds = words.isNotEmpty;
      _findsFirst = words;
    });
    _focus.requestFocus();
  }

  void _toPassage(TextSelection place, {required bool isNarrow}) {
    if (isNarrow) setState(() => _showsMargin = false);
    _text!.select(place);
    _focus.requestFocus();
  }

  void _follow(String target) => switch (outsideAddress(target)) {
    final address? => widget.onOpen?.call(address),
    null => _texts.follow(target),
  };

  void _toggleAssistant() => setState(() {
    _showsMargin = _showsMarks || !_showsMargin;
    _showsMarks = false;
  });

  void _toMark(TextEntry entry, Mark mark, {required bool isNarrow}) {
    _texts.choose(entry);
    if (isNarrow) setState(() => _showsMarks = false);
    final sign = mark.kind.sign.length;
    entry.writing!.select(
      TextSelection(
        baseOffset: mark.start + sign,
        extentOffset: mark.end - sign,
      ),
    );
    _focus.requestFocus();
  }

  final _exportPlace = GlobalKey();

  Future<void> _export() async {
    final box = _exportPlace.currentContext!.findRenderObject()! as RenderBox;
    final export = widget.onExport!;
    await showWordMenu(
      context,
      box.localToGlobal(box.size.bottomLeft(Offset.zero)),
      [
        (word: 'this text', isQuoted: false, act: () => export(isWhole: false)),
        (word: 'all texts', isQuoted: false, act: () => export(isWhole: true)),
      ],
    );
  }

  void _new() {
    if (_texts.folder == null) return;
    setState(() {
      _showsTexts = true;
      _showsListOnly = true;
      _isNaming = true;
    });
    _isQuiet.value = false;
  }

  void _find() {
    if (_text == null) return;
    final selection = _text!.selection;
    final words = _text!.textIn(selection.start, selection.end);
    setState(() {
      _finds = true;
      _showsListOnly = false;
      _findsFirst = words.contains('\n') ? '' : words;
    });
    _findFocus.requestFocus();
  }

  void _search() {
    setState(() {
      _showsTexts = true;
      _showsListOnly = true;
    });
    _isQuiet.value = false;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
  }

  void _closeFind() {
    setState(() => _finds = false);
    _focus.requestFocus();
  }

  static SingleActivator _key(LogicalKeyboardKey key, {bool shift = false}) {
    final isApple =
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.iOS;
    return SingleActivator(key, control: !isApple, meta: isApple, shift: shift);
  }

  // ---- The screen

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      _key(LogicalKeyboardKey.keyN): _new,
      _key(LogicalKeyboardKey.keyF): _find,
      _key(LogicalKeyboardKey.keyF, shift: true): _search,
      _key(LogicalKeyboardKey.keyS): _texts.flush,
      if (widget.assistant != null)
        _key(LogicalKeyboardKey.keyJ): _toggleAssistant,
    },
    child: Scaffold(
      body: MouseRegion(
        onHover: (_) => _isQuiet.value = false,
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _texts,
            builder: (context, _) => _texts.folder == null
                ? _noFolder()
                : LayoutBuilder(
                    builder: (context, constraints) =>
                        _layout(constraints.maxWidth),
                  ),
          ),
        ),
      ),
    ),
  );

  Widget _noFolder() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Your texts are files in a folder of yours.',
          style: AppType.bodyItalic.copyWith(
            color: AppColors.of(context).inkSoft,
          ),
        ),
        const SizedBox(height: Space.s),
        if (widget.onChooseFolder case final choose?)
          WordButton('choose folder', onPressed: choose),
      ],
    ),
  );

  Widget _layout(double width) {
    final isWide = width >= WritingMetrics.wideFrom;
    final isMedium = width >= WritingMetrics.mediumFrom;
    // In a narrow window one side takes the place of the other.
    final showsMarks = _showsMarks && _text != null;
    final hasSide =
        showsMarks || _showsMargin && _text != null && widget.assistant != null;
    final showsMargin = hasSide && isMedium;
    final showsTexts = _showsTexts && (isWide || (isMedium && !showsMargin));
    final showsListOnly = !isMedium && (_showsListOnly || _text == null);
    final showsSideOnly = !isMedium && hasSide && !showsListOnly;
    return Column(
      children: [
        _Quiet(
          isQuiet: _isQuiet,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              isMedium ? Space.xl : Space.l,
              Space.m,
              isMedium ? Space.xl : Space.l,
              0,
            ),
            child: Row(
              children: [
                WordButton(
                  'texts',
                  isOn: showsTexts || showsListOnly,
                  label: 'Show the list of texts',
                  onPressed: () => setState(() {
                    if (!isMedium) {
                      _showsListOnly = !showsListOnly;
                      return;
                    }
                    _showsTexts = !showsTexts;
                    if (!isWide && _showsTexts) {
                      _showsMargin = false;
                      _showsMarks = false;
                    }
                  }),
                ),
                const Spacer(),
                if (_text != null && !showsListOnly && widget.onExport != null)
                  WordButton('export', key: _exportPlace, onPressed: _export),
                SizedBox(width: isMedium ? Space.l : Space.m),
                if (_text != null && !showsListOnly)
                  WordButton(
                    'marks',
                    isOn: showsMarks,
                    label: 'Show the marks',
                    onPressed: () => setState(() => _showsMarks = !showsMarks),
                  ),
                SizedBox(width: isMedium ? Space.l : Space.m),
                if (_text != null && !showsListOnly)
                  WordButton(
                    'find',
                    isOn: _finds,
                    label: 'Find in this text',
                    onPressed: _finds ? _closeFind : _find,
                  ),
                if (_text != null &&
                    !showsListOnly &&
                    widget.assistant != null) ...[
                  const SizedBox(width: Space.l),
                  WordButton(
                    'ask',
                    isOn: hasSide && !showsMarks,
                    label: 'Show the assistant',
                    onPressed: _toggleAssistant,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (_texts.notice case final notice?) _notice(notice),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showsListOnly)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: Space.l),
                    child: _list(Space.l),
                  ),
                ),
              if (isWide || showsTexts)
                SizedBox(
                  width: WritingMetrics.texts + Space.xl,
                  child: showsTexts
                      ? _Quiet(isQuiet: _isQuiet, child: _list())
                      : null,
                ),
              if (showsSideOnly) Expanded(child: _side(isNarrow: true)),
              if (!showsListOnly && !showsSideOnly)
                Expanded(
                  child: Column(
                    children: [
                      if (_finds && _text != null)
                        FindLine(
                          key: ValueKey((_shown, _findsFirst)),
                          text: _text!,
                          focusNode: _findFocus,
                          words: _findsFirst,
                          onClose: _closeFind,
                        ),
                      Expanded(child: _writing(isMedium ? Space.xl : Space.l)),
                    ],
                  ),
                ),
              if (isWide || showsMargin)
                SizedBox(
                  width: WritingMetrics.margin + Space.xl,
                  child: showsMargin
                      ? _Quiet(isQuiet: _isQuiet, child: _side(isNarrow: false))
                      : null,
                ),
            ],
          ),
        ),
        if (!showsListOnly) _Quiet(isQuiet: _isQuiet, child: _foot()),
      ],
    );
  }

  Widget _notice(String notice) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.l),
    child: Semantics(
      liveRegion: true,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.l,
        children: [
          Text(
            notice,
            style: AppType.body.copyWith(color: AppColors.of(context).accent),
          ),
          WordButton('dismiss', onPressed: _texts.dismissNotice),
        ],
      ),
    ),
  );

  Widget _list([double left = Space.xl]) => TextsList(
    left: left,
    texts: _texts,
    searchFocus: _searchFocus,
    isNaming: _isNaming,
    onNaming: (on) => setState(() => _isNaming = on),
    onChosen: _choose,
    onChooseFolder: widget.onChooseFolder,
  );

  Widget _side({required bool isNarrow}) => _showsMarks
      ? MarksMargin(
          texts: _texts,
          onChosen: (entry, mark) => _toMark(entry, mark, isNarrow: isNarrow),
        )
      : AssistantMargin(
          assistant: widget.assistant!,
          texts: _texts,
          onOpen: widget.onOpen,
          onAddQuotes: widget.onAddQuotes,
          books: widget.books,
          onChooseBooks: widget.onChooseBooks,
          onPassage: (place) => _toPassage(place, isNarrow: isNarrow),
        );

  Widget _foot() {
    final text = _text;
    if (text == null) return const SizedBox.shrink();
    final spelling = widget.spelling;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.m),
      child: ListenableBuilder(
        listenable: Listenable.merge([text, spelling]),
        builder: (context, _) => Text(
          [
            '${text.words} words',
            if (spelling != null && spelling.isSure)
              spelling.language ?? 'no dictionary for this language',
          ].join(' · '),
          style: AppType.mono.copyWith(color: AppColors.of(context).inkFaint),
        ),
      ),
    );
  }

  Widget _writing(double side) => LayoutBuilder(
    builder: (context, constraints) {
      final text = _text;
      if (text == null) return const SizedBox.shrink();
      // The sides belong to the text, so that the wheel scrolls it there too.
      final free = (constraints.maxWidth - WritingMetrics.column) / 2;
      final around = free < side ? side : free;
      final linkedFrom = _texts.linkedFrom(_texts.open!);
      return WritingArea(
        controller: text,
        focusNode: _focus,
        scrollController: _scroll,
        label: _texts.open!.title,
        blinks: widget.blinks,
        spelling: widget.spelling,
        titlesFor: _texts.titlesFor,
        onFollow: _follow,
        below: linkedFrom.isEmpty
            ? null
            : LinkedFrom(found: linkedFrom, onChosen: _choose, side: around),
        padding: EdgeInsets.fromLTRB(around, Space.xl, around, Space.xxl),
      );
    },
  );
}

/// Fades its child away while the user types.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.isQuiet, required this.child});

  final ValueNotifier<bool> isQuiet;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: isQuiet,
    builder: (context, quiet, child) => AnimatedOpacity(
      opacity: quiet ? 0 : 1,
      duration: Motion.fadeOf(context),
      // Out of sight, but still there for a screen reader and the Tab key.
      alwaysIncludeSemantics: true,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (on) {
          if (on) isQuiet.value = false;
        },
        child: child!,
      ),
    ),
    child: child,
  );
}
