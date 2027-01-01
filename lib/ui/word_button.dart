import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// An action, as a lowercase word. Underlined while it is on.
class WordButton extends StatefulWidget {
  const WordButton(
    this.word, {
    super.key,
    required this.onPressed,
    this.isOn = false,
    this.label,
    this.style = AppType.action,
  });

  final String word;
  final VoidCallback onPressed;
  final bool isOn;

  final TextStyle style;

  /// For screen readers, when the word alone says too little.
  final String? label;

  @override
  State<WordButton> createState() => _WordButtonState();
}

class _WordButtonState extends State<WordButton> {
  var _isNear = false;
  var _hasFocus = false;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color = _hasFocus
        ? colors.accent
        : _isNear || widget.isOn
        ? colors.ink
        : colors.inkSoft;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (on) => setState(() => _isNear = on),
      onShowFocusHighlight: (on) => setState(() => _hasFocus = on),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        label: widget.label ?? widget.word,
        excludeSemantics: true,
        onTap: widget.onPressed,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: Targets.action,
              minWidth: Targets.minWidth,
            ),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: widget.isOn ? colors.ink : Colors.transparent,
                      width: WritingMetrics.hairline,
                    ),
                  ),
                ),
                child: Text(
                  widget.word,
                  style: widget.style.copyWith(color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
