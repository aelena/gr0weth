import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Every colour, type size and spacing in the app. Widgets use no literals.
///
/// Values come from Scholion, whose docs/DESIGN.md holds here too.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.paper,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.line,
    required this.lineStrong,
    required this.accent,
    required this.selection,
    required this.ochre,
    required this.rose,
    required this.slate,
  });

  final Color paper;
  final Color ink;
  final Color inkSoft;

  /// The faintest colour allowed for text.
  final Color inkFaint;
  final Color line;
  final Color lineStrong;

  /// Only for the current selection, focus and errors that need action.
  final Color accent;

  /// Laid over selected text.
  final Color selection;

  /// Behind a phrase to revise, `##…##`, and behind quotes.
  final Color ochre;

  /// Behind what needs a source, `??…??`.
  final Color rose;

  /// Behind a note to oneself, `%%…%%`.
  final Color slate;

  static const light = AppColors(
    paper: Color(0xFFF7F6F3),
    ink: Color(0xFF1C1B19),
    inkSoft: Color(0xFF5C5A55),
    inkFaint: Color(0xFF6F6C66),
    line: Color(0xFFDDDCD8),
    lineStrong: Color(0xFF8A867E),
    accent: Color(0xFF8A4B2F),
    selection: Color(0x408A4B2F),
    ochre: Color(0xFFECD9A3),
    rose: Color(0xFFE7CAC4),
    slate: Color(0xFFC7D1DB),
  );

  static const dark = AppColors(
    paper: Color(0xFF1A1917),
    ink: Color(0xFFE8E6E1),
    inkSoft: Color(0xFFAAA69D),
    inkFaint: Color(0xFF8F8B82),
    line: Color(0xFF3A3835),
    lineStrong: Color(0xFF7E7D7B),
    accent: Color(0xFFD09A78),
    selection: Color(0x4DD09A78),
    ochre: Color(0xFF5E4C20),
    rose: Color(0xFF633F38),
    slate: Color(0xFF3B4A5A),
  );

  static AppColors of(BuildContext context) =>
      Theme.of(context).extension<AppColors>()!;

  @override
  AppColors copyWith() => this;

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      paper: mix(paper, other.paper),
      ink: mix(ink, other.ink),
      inkSoft: mix(inkSoft, other.inkSoft),
      inkFaint: mix(inkFaint, other.inkFaint),
      line: mix(line, other.line),
      lineStrong: mix(lineStrong, other.lineStrong),
      accent: mix(accent, other.accent),
      selection: mix(selection, other.selection),
      ochre: mix(ochre, other.ochre),
      rose: mix(rose, other.rose),
      slate: mix(slate, other.slate),
    );
  }
}

/// Type styles without colour. Add one with `copyWith(color: ...)`.
///
/// Each sets its letter spacing, because Material's default would otherwise
/// widen the text and break ligatures.
abstract final class AppType {
  static const _display = 'Cormorant Garamond';
  static const _text = 'EB Garamond';
  static const _mono = 'IBM Plex Mono';

  /// Uppercase is for screen titles only. The caller supplies uppercase text.
  static const screenTitle = TextStyle(
    fontFamily: _display,
    fontSize: 32,
    height: 1.1,
    letterSpacing: 32 * 0.12,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const bookTitle = TextStyle(
    fontFamily: _display,
    fontWeight: FontWeight.w500,
    fontSize: 23,
    height: 1.2,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const detailTitle = TextStyle(
    fontFamily: _display,
    fontSize: 34,
    height: 1.1,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const noteTitle = TextStyle(
    fontFamily: _display,
    fontSize: 44,
    height: 1.08,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// The user's own notes, which are read like a page.
  static const noteBody = TextStyle(
    fontFamily: _text,
    fontSize: 19,
    height: 1.6,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const noteCode = TextStyle(
    fontFamily: _mono,
    fontSize: 15,
    height: 1.6,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// Markup that has to stay in a text but is not to be seen.
  static const hiddenMark = TextStyle(fontSize: 0.01, letterSpacing: 0);
  static const body = TextStyle(
    fontFamily: _text,
    fontSize: 17,
    height: 1.5,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const bodyItalic = TextStyle(
    fontFamily: _text,
    fontStyle: FontStyle.italic,
    fontSize: 17,
    height: 1.5,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const hint = TextStyle(
    fontFamily: _text,
    fontStyle: FontStyle.italic,
    fontSize: 15,
    height: 1.5,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// Where a quoted passage is, below it.
  static const place = TextStyle(
    fontFamily: _text,
    fontSize: 15,
    height: 1.5,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static const action = TextStyle(
    fontFamily: _text,
    fontWeight: FontWeight.w500,
    fontSize: 16,
    height: 1.5,
    letterSpacing: 16 * 0.06,
    leadingDistribution: TextLeadingDistribution.even,
  );
  static const mono = TextStyle(
    fontFamily: _mono,
    fontSize: 12,
    height: 1.5,
    letterSpacing: 0,
    leadingDistribution: TextLeadingDistribution.even,
  );
}

/// Spacing steps. When unsure, use the larger.
abstract final class Space {
  static const double xs = 4;
  static const double s = 8;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 40;
  static const double xxl = 64;
}

/// Heights of anything that can be pressed.
abstract final class Targets {
  static const double _touch = 48;

  static bool get _isTouch => switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => true,
    _ => false,
  };

  /// A word in a vertical list. The drawn 36 is for a mouse; fingers get 48.
  static double get listWord => _isTouch ? _touch : 36;

  /// Short words get extra width for fingers.
  static double get minWidth => _isTouch ? _touch : 0;

  /// A word standing on its own, such as `import`.
  static double get action => _isTouch ? _touch : 44;
}

/// Measurements of the writing screen.
abstract final class WritingMetrics {
  static const double hairline = 1;

  /// About 65 characters of the text's letters.
  static const double column = 560;
  static const double texts = 220;
  static const double margin = 300;

  /// Width from which both sides fit beside the column.
  static const double wideFrom = 1240;

  /// Width from which the texts fit beside the column.
  static const double mediumFrom = 880;
  static const double caret = 1.5;

  /// The dots under a mistake: how thick, and from one to the next.
  static const double dot = 0.9;
  static const double dotStep = 4;

  /// A list of words over the text, such as the one on a right click.
  static const double menu = 200;
  static const double findWidth = 260;

  /// How many titles are offered for a link.
  static const int offered = 7;

  /// Room kept for the texts that link here, below a short text.
  static const double linksHere = 200;
}

abstract final class Motion {
  static const fade = Duration(milliseconds: 200);

  /// How long typing or scrolling pauses before spelling is looked at.
  static const spellingRest = Duration(milliseconds: 400);
  static const blink = Duration(milliseconds: 530);

  /// [fade], or nothing when the system asks for reduced motion.
  static Duration fadeOf(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : fade;
}
