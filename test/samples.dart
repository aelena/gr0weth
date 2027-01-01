/// Sample texts and suggestions for the pictures of the writing screen.
library;

import 'package:gr0weth/data/passages.dart';
import 'package:gr0weth/features/suggestion.dart';

class SampleText {
  const SampleText(this.title, this.body, [this.suggestions = const []]);

  final String title;
  final String body;
  final List<Suggestion> suggestions;
}

List<SampleText> sampleTexts() => const [
  SampleText('Leer sin veredicto', _first, [
    Suggestion(
      'correct',
      'El inciso va entre comas.',
      passage: 'y solo entonces mira',
      correction: 'y, solo entonces, mira',
    ),
    Suggestion(
      'quotes',
      'Pide lo mismo que tu primer párrafo, con otro verbo: sopesar.',
      source: Passage(
        id: 'bacon',
        text: 'Read not to contradict and confute; but to weigh and consider.',
        title: 'The Essays',
        authors: ['Bacon'],
        page: 204,
      ),
    ),
    Suggestion(
      'edit',
      'El segundo párrafo pasa de la lectura al margen sin decir por qué. '
          'Falta el paso intermedio.',
      passage: 'El margen es el lugar para practicarla.',
    ),
    Suggestion(
      'deepen',
      'Si suspender el juicio es un ejercicio, ¿cuándo termina? Un lector que '
          'nunca decide también ha decidido algo.',
    ),
    Suggestion(
      'parallels',
      'Montaigne escribía en los márgenes de sus libros un juicio general al '
          'acabarlos. Haría de contrapunto.',
      place: 'unverified: Montaigne, Essais',
    ),
  ]),
  SampleText('La atención es una elección', _second),
  SampleText('Elogio del margen', _third),
];

const _first = '''
# Leer sin veredicto

Hay una manera de leer que consiste en esperar. El lector **no discute todavía**: deja que la frase termine, y solo entonces mira qué ha quedado en pie. ##Es una paciencia que se parece mucho a la cortesía.##

El margen es el lugar para practicarla. Una nota al margen puede ser una pregunta, y no tiene por qué ganar. ??Los copistas medievales dejaban márgenes más anchos en los libros de estudio.?? Véase [[La atención es una elección]].

## Lo que queda

> Read not to contradict and confute; nor to believe and take for granted; but to weigh and consider.

Husserl haría después una disciplina del mismo gesto: poner el juicio *entre paréntesis* para ver la cosa misma. %%Comprobar si conviene citar aquí Ideas o dejarlo para el final.%%

- leer despacio
- anotar sin responder
- volver al día siguiente
''';

const _second = '''
# La atención es una elección

Atender es dejar fuera. Quien mira una cosa ha decidido, a menudo sin saberlo, no mirar las demás.

##Falta un ejemplo que no sea el de siempre.##
''';

const _third = '''
# Elogio del margen

El margen es lo único de la página que el autor deja al lector.
''';
