import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';

/// A line to write a few words on.
class WordField extends StatelessWidget {
  const WordField({
    super.key,
    required this.hint,
    required this.controller,
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.isSecret = false,
  });

  final String hint;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool isSecret;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    UnderlineInputBorder line(Color color) => UnderlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: BorderSide(color: color, width: WritingMetrics.hairline),
    );
    return TextField(
      controller: controller,
      focusNode: focusNode,
      autofocus: autofocus,
      obscureText: isSecret,
      autocorrect: !isSecret,
      enableSuggestions: !isSecret,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      // Enter must not take the focus away: see the find line.
      onEditingComplete: () {},
      style: AppType.body.copyWith(color: colors.ink),
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: Space.s),
        hintText: hint,
        hintStyle: AppType.bodyItalic.copyWith(color: colors.inkFaint),
        enabledBorder: line(colors.lineStrong),
        focusedBorder: line(colors.accent),
      ),
    );
  }
}
