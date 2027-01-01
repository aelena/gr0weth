import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'word_button.dart';

/// Something the menu can do. A quoted word is put into the text as it stands,
/// so it reads like the text and not like an action.
typedef MenuWord = ({
  String word,
  bool isQuoted,
  FutureOr<void> Function() act,
});

/// A short list of words at [place]. Anything else pressed closes it.
Future<void> showWordMenu(
  BuildContext context,
  Offset place,
  List<MenuWord> words,
) async {
  final colors = AppColors.of(context);
  final chosen = await showGeneralDialog<MenuWord>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => CustomSingleChildLayout(
      delegate: _Beside(place),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.paper,
          border: Border.all(
            color: colors.lineStrong,
            width: WritingMetrics.hairline,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Space.m,
              vertical: Space.xs,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final word in words)
                  WordButton(
                    word.word,
                    style: word.isQuoted ? AppType.body : AppType.action,
                    onPressed: () => Navigator.pop(context, word),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await chosen?.act();
}

class _Beside extends SingleChildLayoutDelegate {
  const _Beside(this.place);

  final Offset place;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: WritingMetrics.menu,
        maxWidth: WritingMetrics.menu,
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) => Offset(
    place.dx.clamp(0, size.width - childSize.width),
    place.dy.clamp(0, size.height - childSize.height),
  );

  @override
  bool shouldRelayout(_Beside old) => old.place != place;
}
