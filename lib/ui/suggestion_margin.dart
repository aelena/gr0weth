import 'package:material_ui/material_ui.dart';

import '../design/tokens.dart';
import '../features/suggestion.dart';
import 'word_button.dart';

/// What the assistant said, beside the text and never in it.
class SuggestionMargin extends StatefulWidget {
  const SuggestionMargin({super.key, required this.suggestions});

  final List<Suggestion> suggestions;

  @override
  State<SuggestionMargin> createState() => _SuggestionMarginState();
}

class _SuggestionMarginState extends State<SuggestionMargin> {
  late final _shown = [...widget.suggestions];
  final _kept = <Suggestion>{};

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      label: 'Suggestions',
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
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            Space.l,
            Space.xl,
            Space.xl,
            Space.xl,
          ),
          children: [
            if (_shown.isEmpty)
              Text(
                'Nothing here now.',
                style: AppType.hint.copyWith(color: colors.inkFaint),
              ),
            for (final (i, suggestion) in _shown.indexed) ...[
              if (i > 0)
                Divider(
                  height: Space.l,
                  thickness: WritingMetrics.hairline,
                  color: colors.line,
                ),
              _entry(colors, suggestion),
            ],
          ],
        ),
      ),
    );
  }

  Widget _entry(AppColors colors, Suggestion suggestion) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        suggestion.kind,
        style: AppType.hint.copyWith(color: colors.inkFaint),
      ),
      const SizedBox(height: Space.xs),
      if (suggestion.quote case final quote?) ...[
        Text.rich(
          TextSpan(
            text: quote,
            style: TextStyle(backgroundColor: colors.ochre),
          ),
          style: AppType.body.copyWith(color: colors.ink),
        ),
        const SizedBox(height: Space.xs),
      ],
      if (suggestion.place case final place?)
        Text(place, style: AppType.mono.copyWith(color: colors.inkFaint)),
      if (suggestion.place != null) const SizedBox(height: Space.s),
      Text(
        suggestion.words,
        style: AppType.body.copyWith(color: colors.inkSoft),
      ),
      Row(
        children: [
          if (_kept.contains(suggestion))
            Text('kept', style: AppType.hint.copyWith(color: colors.inkFaint))
          else ...[
            WordButton(
              'keep',
              onPressed: () => setState(() => _kept.add(suggestion)),
            ),
            const SizedBox(width: Space.l),
            WordButton(
              'dismiss',
              onPressed: () => setState(() => _shown.remove(suggestion)),
            ),
          ],
        ],
      ),
    ],
  );
}
