/// A text of about this many words, with Markdown and working marks in it.
String longText(int words) {
  const paragraph =
      'Bacon asks the reader to weigh **before** agreeing or objecting, and '
      'Husserl later makes a discipline of the same gesture: ##set the judgment '
      'aside##, and what remains is the *thing* itself, seen once more from '
      '[[the margin]] of the page.';
  final each = paragraph.split(' ').length;
  return List.filled(words ~/ each, paragraph).join('\n\n');
}
