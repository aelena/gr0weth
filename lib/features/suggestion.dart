/// What the assistant says in the margin.
class Suggestion {
  const Suggestion(this.kind, this.words, {this.quote, this.place});

  /// The word that asked for it, such as `edit`.
  final String kind;
  final String words;

  /// A passage from a source the app holds.
  final String? quote;

  /// Where [quote] is, or `unverified` for what a model only remembers.
  final String? place;
}
