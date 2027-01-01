import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../data/book_index.dart';
import '../data/meaning.dart';
import '../design/tokens.dart';
import '../features/books_controller.dart';
import 'word_button.dart';

/// Which books quotes are looked for in, and which of them have no words.
class BooksPart extends StatelessWidget {
  const BooksPart({super.key, required this.books, required this.onChoose});

  final BooksController books;
  final Future<void> Function() onChoose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: books,
    builder: (context, _) {
      final colors = AppColors.of(context);
      final hint = AppType.hint.copyWith(color: colors.inkFaint);
      final body = AppType.body.copyWith(color: colors.inkSoft);
      final (folder, count, step) = (books.folder, books.count, books.step);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            folder == null
                ? 'Where are your books?'
                : 'Books in ${p.basename(folder)}',
            style: AppType.bodyItalic.copyWith(color: colors.inkSoft),
          ),
          const SizedBox(height: Space.xs),
          if (folder == null)
            Text(
              'EPUB and PDF, in folders of any depth. They are only read, and '
              'their words stay on this computer until you ask a provider '
              'for quotes.',
              style: hint,
            ),
          if (count != null)
            Text(
              '${_many(count.books, 'book')}, '
              '${_many(count.passages, 'passage')}',
              style: body,
            ),
          if (books.trouble case final trouble?)
            Text(trouble, style: AppType.body.copyWith(color: colors.accent)),
          if (books.work == BookWork.reading)
            Text(
              step == null
                  ? 'Looking for new books…'
                  : 'Reading ${step.done + 1} of ${step.all}: ${step.name}',
              style: hint,
            ),
          Wrap(
            spacing: Space.m,
            children: [
              if (books.work == BookWork.reading)
                WordButton('stop', onPressed: books.stop)
              else if (books.work == null) ...[
                WordButton(
                  folder == null ? 'choose folder' : 'change folder',
                  onPressed: onChoose,
                ),
                if (folder != null)
                  WordButton(
                    'look again',
                    label: 'Look for new books',
                    onPressed: books.read,
                  ),
              ],
            ],
          ),
          if (count != null && count.shelves.length > 1) ...[
            const SizedBox(height: Space.m),
            Text(
              books.chosen.isEmpty ? 'Looking in all folders' : 'Looking in',
              style: body,
            ),
            Wrap(
              spacing: Space.m,
              children: [
                for (final shelf in count.shelves)
                  WordButton(
                    p.posix.basename(shelf.path),
                    label: '${shelf.path}, ${_many(shelf.books, 'book')}',
                    isOn: books.chosen.contains(shelf.path),
                    style: AppType.hint,
                    onPressed: () => books.toggle(shelf.path),
                  ),
              ],
            ),
          ],
          if (folder != null && count != null && count.passages > 0)
            ..._meaning(count, hint, body, colors),
          if (count != null && count.troubles.isNotEmpty) ...[
            const SizedBox(height: Space.m),
            Text(
              '${_many(count.troubles.length, 'file')} without words to find',
              style: body,
            ),
            ..._scans(hint),
            for (final (:path, :trouble) in count.troubles) ...[
              const SizedBox(height: Space.s),
              Text(path, style: AppType.mono.copyWith(color: colors.inkSoft)),
              Text(trouble.words, style: hint),
            ],
          ],
        ],
      );
    },
  );

  List<Widget> _scans(TextStyle hint) => [
    if (books.work == BookWork.scans) ...[
      if (books.step case final step?)
        Text(
          'Reading scan ${step.done + 1} of ${step.all}: ${step.name}',
          style: hint,
        ),
      WordButton('stop', onPressed: books.stop),
    ] else if (books.work == null && books.hasScans) ...[
      Text(
        'This computer can make out the words of the scanned ones by itself. '
        'It takes a while, and you can stop and go on.',
        style: hint,
      ),
      WordButton('read the scans', onPressed: books.readScans),
    ],
  ];

  List<Widget> _meaning(
    BookCount count,
    TextStyle hint,
    TextStyle body,
    AppColors colors,
  ) {
    final understood = books.work == BookWork.meaning
        ? books.step?.done ?? count.understood
        : count.understood;
    final isAll = understood >= count.passages;
    final left = books.left;
    return [
      const SizedBox(height: Space.m),
      Text(
        isAll
            ? 'Found by meaning too'
            : understood == 0
            ? 'Found by words only'
            : 'By meaning: ${_digits(understood)} '
                  'of ${_digits(count.passages)}',
        style: body,
      ),
      if (understood == 0 && books.work != BookWork.meaning)
        Text(
          'By meaning, a text finds what says the same in other words or '
          'another language. It needs Ollama on this computer, and the first '
          'time takes hours. You can stop and go on whenever you like.',
          style: hint,
        ),
      if (left != null) Text('about ${_time(left)} left', style: hint),
      if (books.fetched case final part?)
        Text('Fetching the model: ${(part * 100).round()}%', style: hint),
      if (books.meaningTrouble case final trouble?)
        Text(switch (trouble) {
          MeaningTrouble.notRunning =>
            'Ollama does not answer. Get it from ollama.com and start it.',
          MeaningTrouble.noModel =>
            'Ollama is there, but not the model for this.',
          MeaningTrouble.failed =>
            'Ollama did not manage. What is done so far is kept.',
        }, style: AppType.body.copyWith(color: colors.accent)),
      if (books.work == BookWork.meaning)
        WordButton('stop', onPressed: books.stop)
      else if (books.work == null && books.fetched == null)
        if (books.meaningTrouble == MeaningTrouble.noModel)
          WordButton(
            'get it, ${Meaning.modelSize}',
            label: 'Let Ollama get the model, ${Meaning.modelSize}',
            onPressed: books.fetchModel,
          )
        else if (!isAll)
          WordButton(
            understood == 0 ? 'find by meaning' : 'go on',
            label: 'Go on with finding by meaning',
            onPressed: books.understand,
          ),
    ];
  }

  static String _time(Duration left) => left.inMinutes < 90
      ? _many(left.inMinutes + 1, 'minute')
      : _many((left.inMinutes / 60).round(), 'hour');

  static String _many(int count, String what) {
    return '${_digits(count)} $what${count == 1 ? '' : 's'}';
  }

  static String _digits(int count) =>
      '$count'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');
}
