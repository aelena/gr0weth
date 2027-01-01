import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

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
          if (books.isReading)
            Text(
              step == null
                  ? 'Looking for new books…'
                  : 'Reading ${step.done + 1} of ${step.all}: ${step.name}',
              style: hint,
            ),
          Wrap(
            spacing: Space.m,
            children: [
              if (books.isReading)
                WordButton('stop', onPressed: books.stop)
              else ...[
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
          if (count != null && count.troubles.isNotEmpty) ...[
            const SizedBox(height: Space.m),
            Text(
              '${_many(count.troubles.length, 'file')} without words to find',
              style: body,
            ),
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

  static String _many(int count, String what) {
    final digits = '$count'.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => ',',
    );
    return '$digits $what${count == 1 ? '' : 's'}';
  }
}
