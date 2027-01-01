import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../samples.dart';
import '../writing/writing_area.dart';
import '../writing/writing_controller.dart';
import 'suggestion_margin.dart';
import 'word_button.dart';

/// The texts on the left, writing in the middle, the assistant on the right.
/// Only the writing stays while the user types.
class WritingScreen extends StatefulWidget {
  const WritingScreen({super.key, required this.texts, this.blinks = true});

  final List<SampleText> texts;
  final bool blinks;

  @override
  State<WritingScreen> createState() => _WritingScreenState();
}

class _WritingScreenState extends State<WritingScreen> {
  late final _written = [
    for (final text in widget.texts) WritingController(text.body),
  ];
  final _focus = FocusNode(debugLabel: 'writing');
  final _scroll = ScrollController();
  var _chosen = 0;
  var _showsTexts = true;
  var _showsMargin = true;

  /// Whether everything but the text is out of sight.
  final _isQuiet = ValueNotifier(false);
  late int _length = _text.length;

  WritingController get _text => _written[_chosen];

  @override
  void initState() {
    super.initState();
    for (final text in _written) {
      text.addListener(_typed);
    }
  }

  @override
  void dispose() {
    for (final text in _written) {
      text.dispose();
    }
    _focus.dispose();
    _scroll.dispose();
    _isQuiet.dispose();
    super.dispose();
  }

  void _typed() {
    if (_text.length == _length) return;
    _length = _text.length;
    _isQuiet.value = true;
  }

  void _choose(int index) {
    setState(() => _chosen = index);
    _length = _text.length;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: MouseRegion(
      onHover: (_) => _isQuiet.value = false,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => _layout(constraints.maxWidth),
        ),
      ),
    ),
  );

  Widget _layout(double width) {
    final isWide = width >= WritingMetrics.wideFrom;
    final isMedium = width >= WritingMetrics.mediumFrom;
    // In a narrow window one side takes the place of the other.
    final showsMargin = _showsMargin && isMedium && _hasSuggestions;
    final showsTexts = _showsTexts && (isWide || (isMedium && !showsMargin));
    return Column(
      children: [
        _Quiet(
          isQuiet: _isQuiet,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.xl, Space.m, Space.xl, 0),
            child: Row(
              children: [
                if (isMedium)
                  WordButton(
                    'texts',
                    isOn: showsTexts,
                    label: 'Show the list of texts',
                    onPressed: () => setState(() {
                      _showsTexts = !showsTexts;
                      if (!isWide && _showsTexts) _showsMargin = false;
                    }),
                  ),
                const Spacer(),
                if (isMedium && _hasSuggestions)
                  WordButton(
                    'margin',
                    isOn: showsMargin,
                    label: 'Show the suggestions',
                    onPressed: () =>
                        setState(() => _showsMargin = !showsMargin),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isWide || showsTexts)
                SizedBox(
                  width: WritingMetrics.texts + Space.xl,
                  child: showsTexts
                      ? _Quiet(isQuiet: _isQuiet, child: _texts())
                      : null,
                ),
              Expanded(child: _writing(isMedium ? Space.xl : Space.l)),
              if (isWide || showsMargin)
                SizedBox(
                  width: WritingMetrics.margin + Space.xl,
                  child: showsMargin
                      ? _Quiet(
                          isQuiet: _isQuiet,
                          child: SuggestionMargin(
                            key: ValueKey(_chosen),
                            suggestions: widget.texts[_chosen].suggestions,
                          ),
                        )
                      : null,
                ),
            ],
          ),
        ),
        _Quiet(
          isQuiet: _isQuiet,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.m),
            child: ListenableBuilder(
              listenable: _text,
              builder: (context, _) => Text(
                '${_text.words} words',
                style: AppType.mono.copyWith(
                  color: AppColors.of(context).inkFaint,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  bool get _hasSuggestions => widget.texts[_chosen].suggestions.isNotEmpty;

  Widget _writing(double side) => LayoutBuilder(
    builder: (context, constraints) {
      // The sides belong to the text, so that the wheel scrolls it there too.
      final free = (constraints.maxWidth - WritingMetrics.column) / 2;
      return WritingArea(
        controller: _text,
        focusNode: _focus,
        scrollController: _scroll,
        label: widget.texts[_chosen].title,
        blinks: widget.blinks,
        padding: EdgeInsets.fromLTRB(
          free < side ? side : free,
          Space.xl,
          free < side ? side : free,
          Space.xxl,
        ),
      );
    },
  );

  Widget _texts() {
    final colors = AppColors.of(context);
    return Semantics(
      label: 'Texts',
      container: true,
      explicitChildNodes: true,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Space.xl, Space.xl, 0, Space.xl),
        children: [
          for (final (i, text) in widget.texts.indexed)
            _TextEntry(
              title: text.title,
              isChosen: i == _chosen,
              color: i == _chosen ? colors.accent : colors.inkSoft,
              onPressed: () => _choose(i),
            ),
        ],
      ),
    );
  }
}

class _TextEntry extends StatelessWidget {
  const _TextEntry({
    required this.title,
    required this.isChosen,
    required this.color,
    required this.onPressed,
  });

  final String title;
  final bool isChosen;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isChosen,
    child: InkWell(
      onTap: onPressed,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: Targets.listWord),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s),
          child: Text(title, style: AppType.body.copyWith(color: color)),
        ),
      ),
    ),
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
