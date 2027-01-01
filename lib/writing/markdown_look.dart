import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import 'writing_controller.dart';

typedef _Part = ({int from, int to, TextStyle style});

/// Shows a line of Markdown as it will read. Its signs are only seen while the
/// caret is in the line. From Scholion, with the working marks added.
class MarkdownLook {
  MarkdownLook(this.colors)
    : base = AppType.noteBody.copyWith(color: colors.ink);

  final AppColors colors;
  final TextStyle base;

  /// Every letter has to stay in the text, so a sign that is not to be seen
  /// takes up no room instead.
  static final _hidden = AppType.hiddenMark.copyWith(color: Colors.transparent);
  static const _underlined = TextStyle(decoration: TextDecoration.underline);
  static const _strong = TextStyle(fontWeight: FontWeight.w500);
  static const _emphasis = TextStyle(fontStyle: FontStyle.italic);
  static const _struck = TextStyle(decoration: TextDecoration.lineThrough);
  late final _faint = TextStyle(color: colors.inkFaint);
  late final _code = AppType.noteCode.copyWith(
    height: null,
    color: colors.inkSoft,
  );
  late final _link = TextStyle(
    decoration: TextDecoration.underline,
    decorationColor: colors.lineStrong,
  );

  static final _heading = RegExp(r'^ {0,3}(#{1,6})[ \t]+');
  static final _quote = RegExp(r'^ {0,3}(?:>[ \t]?)+');
  static final _entry = RegExp(r'^[ \t]*(?:[-*+]|\d{1,9}[.)])[ \t]+');
  static final _codeSpan = RegExp(r'(`+)([^`]+)\1(?!`)');
  static final _textLink = RegExp(r'\[\[([^\[\]|\n]+)(?:\|([^\[\]|\n]*))?\]\]');
  static final _webLink = RegExp(r'!?\[([^\[\]]+)\](\([^()\s]+\))');
  static final _address = RegExp(r'(?:https?://|www\.)[^\s<>]*[^\s<>.,;:!?)]');

  /// A working mark touches what it encloses on both sides, and does not begin
  /// inside a word. So neither `## Title` nor `¿¿cómo??` is one.
  static RegExp _working(String sign) {
    final one = RegExp.escape(sign[0]);
    final both = RegExp.escape(sign);
    return RegExp(
      '(?<![\\p{L}\\p{N}\\\\$one])($both)(?=[^\\s$one])(.+?)(?<=\\S)$both(?!$one)',
      unicode: true,
    );
  }

  late final _marks = [
    (_working('##'), TextStyle(backgroundColor: colors.ochre)),
    (_working('??'), TextStyle(backgroundColor: colors.rose)),
    (
      _working('%%'),
      TextStyle(backgroundColor: colors.slate, fontStyle: FontStyle.italic),
    ),
  ];

  /// Most signs first, so that `**` is never taken for two `*`.
  static final _inline = [
    (RegExp(r'(\*\*\*|___)(?=\S)(.+?)(?<=\S)\1'), _strong.merge(_emphasis)),
    (RegExp(r'(\*\*|__)(?=\S)(.+?)(?<=\S)\1'), _strong),
    (RegExp(r'(~~)(?=\S)(.+?)(?<=\S)\1'), _struck),
    (RegExp(r'(?<![\w*])(\*)(?=[^\s*])(.+?)(?<=[^\s*])\1(?!\*)'), _emphasis),
    (RegExp(r'(?<![\w_])(_)(?=[^\s_])(.+?)(?<=[^\s_])\1(?![\w_])'), _emphasis),
  ];

  TextSpan spanOf(
    Line line, {
    required bool hasCaret,
    TextRange composing = TextRange.empty,
  }) {
    final text = line.text;
    if (text.isEmpty) return TextSpan(text: '', style: base);
    final parts = <_Part>[];
    if (line.isCode) {
      parts.add((from: 0, to: text.length, style: _code));
    } else {
      _read(text, parts, hidesSigns: !hasCaret);
    }
    if (composing.isValid && !composing.isCollapsed) {
      parts.add((from: composing.start, to: composing.end, style: _underlined));
    }
    return TextSpan(style: base, children: _cut(text, parts));
  }

  void _read(String line, List<_Part> parts, {required bool hidesSigns}) {
    final sign = hidesSigns ? _hidden : _faint;
    final signs = <_Part>[];
    // The letters that are done with, so nothing in them counts again.
    final rest = line.split('');
    void take(int from, int to) => rest.fillRange(from, to, ' ');
    void hide(int from, int to) {
      signs.add((from: from, to: to, style: sign));
      take(from, to);
    }

    if (_heading.firstMatch(line) case final heading?) {
      final style = switch (heading[1]!.length) {
        1 => AppType.detailTitle,
        2 => AppType.bookTitle,
        _ => _strong,
      };
      parts.add((from: 0, to: line.length, style: style));
      hide(0, heading.end);
    } else if (_quote.firstMatch(line) case final quote?) {
      // Without its sign it would look like any other line.
      parts
        ..add((from: 0, to: line.length, style: _emphasis))
        ..add((from: 0, to: quote.end, style: _faint));
      take(0, quote.end);
    } else if (_entry.firstMatch(line) case final entry?) {
      parts.add((from: 0, to: entry.end, style: _faint));
      take(0, entry.end);
    }

    for (final match in _codeSpan.allMatches(rest.join())) {
      final length = match[1]!.length;
      parts.add((from: match.start, to: match.end, style: _code));
      hide(match.start, match.start + length);
      hide(match.end - length, match.end);
      take(match.start, match.end);
    }
    void around(RegExp pattern, TextStyle style) {
      for (final match in pattern.allMatches(rest.join())) {
        final length = match[1]!.length;
        parts.add((
          from: match.start + length,
          to: match.end - length,
          style: style,
        ));
        hide(match.start, match.start + length);
        hide(match.end - length, match.end);
      }
    }

    for (final (pattern, style) in _marks) {
      around(pattern, style);
    }
    for (final link in _textLink.allMatches(rest.join())) {
      parts.add((from: link.start + 2, to: link.end - 2, style: _link));
      hide(link.start, link.start + 2);
      // Other words stand for the title in front of them.
      if (link[2] case final words? when words.trim().isNotEmpty) {
        hide(link.start + 2, link.end - 2 - words.length);
      }
      hide(link.end - 2, link.end);
      take(link.start, link.end);
    }
    for (final link in _webLink.allMatches(rest.join())) {
      final end = link.end - link[2]!.length - 1;
      final start = end - link[1]!.length;
      parts.add((from: start, to: end, style: _link));
      hide(link.start, start);
      hide(end, link.end);
    }
    for (final address in _address.allMatches(rest.join())) {
      parts.add((from: address.start, to: address.end, style: _link));
      take(address.start, address.end);
    }
    for (final (pattern, style) in _inline) {
      around(pattern, style);
    }
    // Last, so that nothing makes them visible again.
    parts.addAll(signs);
  }

  /// Cuts [line] wherever a part starts or ends, and puts the styles together.
  static List<InlineSpan> _cut(String line, List<_Part> parts) {
    final places = {
      0,
      line.length,
      for (final part in parts) ...[part.from, part.to],
    }.toList()..sort();
    return [
      for (var i = 0; i + 1 < places.length; i++)
        TextSpan(
          text: line.substring(places[i], places[i + 1]),
          style: parts
              .where((p) => p.from <= places[i] && p.to >= places[i + 1])
              .fold<TextStyle?>(
                null,
                (style, part) => style?.merge(part.style) ?? part.style,
              ),
        ),
    ];
  }
}
