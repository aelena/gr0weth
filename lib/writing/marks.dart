/// The working marks and the links between texts, as they stand in Markdown.
library;

enum MarkKind {
  /// A phrase that needs revising.
  revise('##'),

  /// Something that needs a source or a check.
  check('??'),

  /// A note to oneself.
  note('%%');

  const MarkKind(this.sign);

  final String sign;

  /// A mark touches what it encloses on both sides, and does not begin inside a
  /// word. So neither `## Title` nor `¿¿cómo??` is one.
  RegExp get pattern => _patterns[this]!;

  static final _patterns = {
    for (final kind in values)
      kind: () {
        final one = RegExp.escape(kind.sign[0]);
        final both = RegExp.escape(kind.sign);
        return RegExp(
          '(?<![\\p{L}\\p{N}\\\\$one])($both)(?=[^\\s$one])(.+?)(?<=\\S)$both(?!$one)',
          unicode: true,
        );
      }(),
  };
}

typedef Mark = ({MarkKind kind, int start, int end, String words});

/// `[[target]]` or `[[target|other words]]`.
typedef TextLink = ({int start, int end, String target, String words});

final textLinkPattern = RegExp(r'\[\[([^\[\]|\n]+)(?:\|([^\[\]|\n]*))?\]\]');

/// `[words](address)`
final webLinkPattern = RegExp(r'!?\[([^\[\]]+)\](\([^()\s]+\))');
final addressPattern = RegExp(r'(?:https?://|www\.)[^\s<>]*[^\s<>.,;:!?)]');

final codeSpanPattern = RegExp(r'(`+)([^`]+)\1(?!`)');
final _heading = RegExp(r'^ {0,3}#{1,6}[ \t]+');
final _fence = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// Each line that is not code, with spaces in place of everything in it that is
/// not read, and where it starts.
Iterable<(int, String)> _prose(String text) sync* {
  String? fence;
  var from = 0;
  for (final line in text.split('\n')) {
    final own = _fence.firstMatch(line)?[1];
    if (fence != null) {
      if (own != null && own.startsWith(fence) && line.trim() == own) {
        fence = null;
      }
    } else if (own != null) {
      fence = own;
    } else {
      String blank(Match match) => ' ' * (match.end - match.start);
      yield (
        from,
        line
            .replaceFirstMapped(_heading, blank)
            .replaceAllMapped(codeSpanPattern, blank),
      );
    }
    from += line.length + 1;
  }
}

/// The marks in [text], in the order they stand in it.
List<Mark> marksIn(String text) {
  final found = <Mark>[];
  for (final (from, line) in _prose(text)) {
    for (final kind in MarkKind.values) {
      for (final match in kind.pattern.allMatches(line)) {
        found.add((
          kind: kind,
          start: from + match.start,
          end: from + match.end,
          // From the text itself, because code in it was blanked.
          words: text.substring(
            from + match.start + kind.sign.length,
            from + match.end - kind.sign.length,
          ),
        ));
      }
    }
  }
  return found..sort((a, b) => a.start.compareTo(b.start));
}

List<TextLink> linksIn(String text) => [
  for (final (from, line) in _prose(text))
    for (final match in textLinkPattern.allMatches(line))
      (
        start: from + match.start,
        end: from + match.end,
        target: match[1]!.trim(),
        words: switch (match[2]?.trim()) {
          final words? when words.isNotEmpty => words,
          _ => match[1]!.trim(),
        },
      ),
];

/// The address that [target] is, when it leads out of the app to a place that
/// is safe to open.
Uri? outsideAddress(String target) {
  final address = Uri.tryParse(
    target.startsWith('www.') ? 'https://$target' : target,
  );
  const safe = {'http', 'https', 'mailto', 'scholion'};
  return address != null && safe.contains(address.scheme) ? address : null;
}

/// A [title] as it can stand between the brackets of a link.
String linkableTitle(String title) =>
    title.replaceAll(RegExp(r'[\[\]|\s]+'), ' ').trim();

/// The start of a link that is being typed just before [caret] in a [line]:
/// where its words begin, and the words so far.
({int start, String words})? openLinkAt(String line, int caret) {
  if (caret < 2 || caret > line.length) return null;
  final start = line.lastIndexOf('[[', caret - 2);
  if (start < 0) return null;
  final words = line.substring(start + 2, caret);
  return words.contains(RegExp(r'[\[\]|]'))
      ? null
      : (start: start + 2, words: words);
}

/// [text] for others to read: without working marks and private notes, and with
/// ordinary links. [addressOf] gives the address of a linked text, or null to
/// leave only the words.
String cleanMarkdown(
  String text, {
  String? Function(String target)? addressOf,
}) {
  var clean = withoutNotes(text);
  for (final link in linksIn(clean).reversed) {
    final address = addressOf?.call(link.target);
    clean = clean.replaceRange(
      link.start,
      link.end,
      address == null ? link.words : '[${link.words}]($address)',
    );
  }
  // A mark can stand in another, so again until none is left.
  for (var marks = marksIn(clean); marks.isNotEmpty; marks = marksIn(clean)) {
    final mark = marks.last;
    clean = clean.replaceRange(mark.start, mark.end, mark.words);
  }
  return clean;
}

/// [text] without the user's notes to themselves.
String withoutNotes(String text) {
  // From the end, so that the other places stay right.
  for (final note in marksIn(text).reversed) {
    if (note.kind == MarkKind.note) {
      text = _without(text, note.start, note.end);
    }
  }
  return text;
}

/// Takes a note out with the room it took. One that was a paragraph of its own
/// leaves no empty lines behind.
String _without(String text, int start, int end) {
  final lineStart = start == 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  final next = text.indexOf('\n', end);
  final lineEnd = next < 0 ? text.length : next;
  final before = text.substring(lineStart, start);
  final after = text.substring(end, lineEnd);
  if (before.trim().isEmpty && after.trim().isEmpty) {
    var to = lineEnd;
    final isParagraph = lineStart == 0 || text.startsWith('\n', lineStart - 2);
    for (var i = 0; i < (isParagraph ? 2 : 1) && to < text.length; i++) {
      if (text[to] == '\n') to++;
    }
    return text.replaceRange(lineStart, to, '');
  }
  if (before.endsWith(' ') &&
      (after.isEmpty || after.startsWith(RegExp(r'[\s.,;:!?)]')))) {
    start--;
  }
  if (before.trim().isEmpty && after.startsWith(' ')) end++;
  return text.replaceRange(start, end, '');
}
