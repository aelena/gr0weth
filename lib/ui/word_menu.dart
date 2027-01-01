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
  final chosen = await showGeneralDialog<MenuWord>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => CustomSingleChildLayout(
      delegate: BesidePlace(place),
      child: PaperBox(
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
  );
  await chosen?.act();
}

/// A piece of paper that lies over the page.
class PaperBox extends StatelessWidget {
  const PaperBox({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.paper,
        border: Border.all(
          color: colors.lineStrong,
          width: WritingMetrics.hairline,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.m,
            vertical: Space.xs,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Puts its child at [place], or as near as the window allows.
class BesidePlace extends SingleChildLayoutDelegate {
  const BesidePlace(this.place, {this.above = 0});

  final Offset place;

  /// How much to keep free above [place], for a child that has to go there
  /// because there is no room below.
  final double above;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: WritingMetrics.menu,
        maxWidth: above > 0 ? WritingMetrics.margin : WritingMetrics.menu,
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final fits = place.dy + childSize.height <= size.height;
    final top = fits || above == 0
        ? place.dy
        : place.dy - above - childSize.height;
    return Offset(
      place.dx.clamp(0, size.width - childSize.width),
      top.clamp(0, size.height - childSize.height),
    );
  }

  @override
  bool shouldRelayout(BesidePlace old) =>
      old.place != place || old.above != above;
}
