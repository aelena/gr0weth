/// The words that ask the assistant for something.
enum Help { correct, edit, parallels, deepen }

/// What the assistant says in the margin.
class Suggestion {
  const Suggestion(
    this.kind,
    this.words, {
    this.passage,
    this.correction,
    this.quote,
    this.place,
    this.model,
  });

  /// The word that asked for it, such as `edit`.
  final String kind;
  final String words;

  /// The words of the user's text that it is about.
  final String? passage;

  /// Takes the place of [passage], for an error of spelling, punctuation or
  /// grammar only.
  final String? correction;

  /// A passage from a source the app holds.
  final String? quote;

  /// Where [quote] is, or `unverified` for what a model only remembers.
  final String? place;

  /// The model that said it.
  final String? model;
}
