import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../design/tokens.dart';
import '../features/texts_controller.dart';
import 'word_button.dart';
import 'word_field.dart';

/// The texts of the folder, with a line to search them.
class TextsList extends StatefulWidget {
  const TextsList({
    super.key,
    required this.texts,
    required this.searchFocus,
    required this.isNaming,
    required this.onNaming,
    required this.onChosen,
    this.onChooseFolder,
    this.left = Space.xl,
  });

  final double left;

  final TextsController texts;
  final FocusNode searchFocus;

  /// Whether a new text is being given its title.
  final bool isNaming;
  final ValueChanged<bool> onNaming;
  final ValueChanged<TextEntry> onChosen;

  /// Null where the system has no folders to choose from.
  final VoidCallback? onChooseFolder;

  @override
  State<TextsList> createState() => _TextsListState();
}

class _TextsListState extends State<TextsList> {
  late final _words = TextEditingController(text: widget.texts.words);
  final _title = TextEditingController();

  @override
  void dispose() {
    _words.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final title = _title.text;
    _title.clear();
    widget.onNaming(false);
    await widget.texts.create(title);
    _words.clear();
    if (widget.texts.open case final entry?) widget.onChosen(entry);
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final texts = widget.texts;
    if (texts.words.isEmpty && _words.text.isNotEmpty) _words.clear();
    final found = texts.found;
    return Semantics(
      label: 'Texts',
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: EdgeInsets.only(left: widget.left, top: Space.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () {
                  _words.clear();
                  texts.words = '';
                },
              },
              child: WordField(
                hint: 'search texts',
                controller: _words,
                focusNode: widget.searchFocus,
                onChanged: (words) => texts.words = words,
                onSubmitted: (_) {
                  if (found.isNotEmpty) widget.onChosen(found.first.entry);
                },
              ),
            ),
            const SizedBox(height: Space.s),
            if (widget.isNaming)
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      widget.onNaming(false),
                },
                child: WordField(
                  hint: 'title',
                  controller: _title,
                  autofocus: true,
                  onSubmitted: (_) => _create(),
                ),
              )
            else
              WordButton(
                'new',
                label: 'New text',
                onPressed: () => widget.onNaming(true),
              ),
            const SizedBox(height: Space.s),
            Expanded(
              child: found.isEmpty
                  ? Text(
                      texts.isLoading ? 'Opening…' : 'Nothing here yet.',
                      style: AppType.hint.copyWith(color: colors.inkFaint),
                    )
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, i) => _Entry(
                        title: found[i].entry.title,
                        below:
                            found[i].excerpt ?? texts.placeOf(found[i].entry),
                        isChosen: found[i].entry == texts.open,
                        onPressed: () => widget.onChosen(found[i].entry),
                      ),
                    ),
            ),
            if (widget.onChooseFolder case final choose?)
              Tooltip(
                message: texts.folder!.root,
                child: WordButton(
                  p.basename(texts.folder!.root),
                  label: 'Choose another folder',
                  style: AppType.hint,
                  onPressed: choose,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.title,
    required this.below,
    required this.isChosen,
    required this.onPressed,
  });

  final String title;
  final String? below;
  final bool isChosen;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      selected: isChosen,
      child: InkWell(
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: Targets.listWord),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.s),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppType.body.copyWith(
                    color: isChosen ? colors.accent : colors.inkSoft,
                  ),
                ),
                if (below case final below?)
                  Text(
                    below,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.hint.copyWith(color: colors.inkFaint),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
