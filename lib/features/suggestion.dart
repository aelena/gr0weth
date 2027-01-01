import '../data/passages.dart';

/// The words that ask the assistant for something.
enum Help { correct, edit, quotes, parallels, deepen }

/// What the assistant says in the margin.
class Suggestion {
  const Suggestion(
    this.kind,
    this.words, {
    this.passage,
    this.correction,
    this.source,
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

  /// A quote, which the app holds itself and no model wrote.
  final Passage? source;

  /// What a model only remembers, which begins with `unverified`.
  final String? place;

  /// The model that said it.
  final String? model;
}
