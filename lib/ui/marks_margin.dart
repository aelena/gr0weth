import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../features/texts_controller.dart';
import '../writing/markdown_look.dart';
import '../writing/marks.dart';
import 'word_button.dart';

/// Every mark in the open text, or in the whole folder, and the way to each.
class MarksMargin extends StatefulWidget {
  const MarksMargin({super.key, required this.texts, required this.onChosen});

  final TextsController texts;
  final void Function(TextEntry entry, Mark mark) onChosen;

  @override
  State<MarksMargin> createState() => _MarksMarginState();
}

class _MarksMarginState extends State<MarksMargin> {
  /// Null for all of them.
  MarkKind? _kind;
  var _isWhole = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.texts, widget.texts.open?.writing]),
    builder: (context, _) => _list(AppColors.of(context)),
  );

  Widget _list(AppColors colors) {
    final open = widget.texts.open;
    final all = _isWhole
        ? widget.texts.marks
        : [
            if (open != null)
              for (final mark in open.marks) (open, mark),
          ];
    final shown = [
      for (final one in all)
        if (_kind == null || one.$2.kind == _kind) one,
    ];
    int count(MarkKind kind) => all.where((one) => one.$2.kind == kind).length;
    return Semantics(
      label: 'Marks',
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color: colors.line,
              width: WritingMetrics.hairline,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: Space.m,
                children: [
                  WordButton(
                    'this text',
                    isOn: !_isWhole,
                    onPressed: () => setState(() => _isWhole = false),
                  ),
                  WordButton(
                    'all texts',
                    isOn: _isWhole,
                    onPressed: () => setState(() => _isWhole = true),
                  ),
                ],
              ),
              Wrap(
                spacing: Space.m,
                children: [
                  for (final kind in MarkKind.values)
                    WordButton(
                      '${kind.name} ${count(kind)}',
                      isOn: _kind == kind,
                      style: AppType.hint,
                      onPressed: () =>
                          setState(() => _kind = _kind == kind ? null : kind),
                    ),
                ],
              ),
              const SizedBox(height: Space.s),
              Expanded(
                child: shown.isEmpty
                    ? Text(
                        'No marks.',
                        style: AppType.hint.copyWith(color: colors.inkFaint),
                      )
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, i) => _Entry(
                          mark: shown[i].$2,
                          title:
                              _isWhole &&
                                  (i == 0 || shown[i - 1].$1 != shown[i].$1)
                              ? shown[i].$1.title
                              : null,
                          onPressed: () =>
                              widget.onChosen(shown[i].$1, shown[i].$2),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.mark,
    required this.title,
    required this.onPressed,
  });

  final Mark mark;

  /// The text it is in, above the first of each.
  final String? title;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title case final title?)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: Text(
              title,
              style: AppType.body.copyWith(color: colors.inkSoft),
            ),
          ),
        Semantics(
          button: true,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    mark.kind.name,
                    style: AppType.hint.copyWith(color: colors.inkFaint),
                  ),
                  Text.rich(
                    TextSpan(
                      text: mark.words,
                      style: markStyle(colors, mark.kind),
                    ),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.body.copyWith(color: colors.ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
