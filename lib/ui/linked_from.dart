import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../features/texts_controller.dart';

/// The texts that link to the open one, under it.
class LinkedFrom extends StatelessWidget {
  const LinkedFrom({
    super.key,
    required this.found,
    required this.onChosen,
    required this.side,
  });

  final List<Found> found;
  final ValueChanged<TextEntry> onChosen;
  final double side;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(side, 0, side, Space.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(
            height: WritingMetrics.hairline,
            thickness: WritingMetrics.hairline,
            color: colors.line,
          ),
          const SizedBox(height: Space.l),
          Text(
            'linked from',
            style: AppType.hint.copyWith(color: colors.inkFaint),
          ),
          for (final one in found)
            Semantics(
              button: true,
              child: InkWell(
                onTap: () => onChosen(one.entry),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        one.entry.title,
                        style: AppType.body.copyWith(color: colors.ink),
                      ),
                      Text(
                        one.excerpt!,
                        style: AppType.hint.copyWith(color: colors.inkFaint),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
