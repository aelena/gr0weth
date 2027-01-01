import 'package:material_ui/material_ui.dart';

import '../data/model_api.dart';
import '../design/tokens.dart';
import '../features/assistant_controller.dart';
import '../features/books_controller.dart';
import '../features/suggestion.dart';
import '../features/texts_controller.dart';
import 'books_part.dart';
import 'word_button.dart';
import 'word_field.dart';

/// Where the assistant is asked, and what it said: beside the text and never
/// in it.
class AssistantMargin extends StatefulWidget {
  const AssistantMargin({
    super.key,
    required this.assistant,
    required this.texts,
    required this.onPassage,
    this.onOpen,
    this.onAddQuotes,
    this.books,
    this.onChooseBooks,
  });

  final AssistantController assistant;
  final TextsController texts;

  /// Shows the words that a suggestion is about.
  final ValueChanged<TextSelection> onPassage;
  final Future<void> Function(Uri address)? onOpen;
  final Future<void> Function()? onAddQuotes;
  final BooksController? books;
  final Future<void> Function()? onChooseBooks;

  @override
  State<AssistantMargin> createState() => _AssistantMarginState();
}

class _AssistantMarginState extends State<AssistantMargin> {
  var _isSettingUp = false;
  var _showsSent = false;
  var _showsBooks = false;

  AssistantController get _assistant => widget.assistant;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      _assistant,
      widget.books,
      widget.texts,
      widget.texts.open?.writing,
    ]),
    builder: (context, _) {
      final colors = AppColors.of(context);
      return Semantics(
        label: 'Assistant',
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
              Space.m,
              Space.l,
              Space.xl,
            ),
            children: _isSettingUp
                ? [
                    _SetUp(
                      assistant: _assistant,
                      onDone: () => setState(() => _isSettingUp = false),
                    ),
                  ]
                : _parts(colors, widget.texts.open!),
          ),
        ),
      );
    },
  );

  List<Widget> _parts(AppColors colors, TextEntry entry) {
    final hint = AppType.hint.copyWith(color: colors.inkFaint);
    final asked = _assistant.askedFor(entry);
    final found = _assistant.of(entry);
    final sent = _assistant.sentFor(entry);
    final hasSelection = !(entry.writing?.selection.isCollapsed ?? true);
    return [
      Wrap(
        spacing: Space.m,
        children: [
          for (final help in Help.values)
            WordButton(
              help.name,
              isOn: asked == help,
              // Quotes are found without a model too.
              onPressed: () {
                setState(() => _showsBooks = false);
                _assistant.place == null && help != Help.quotes
                    ? setState(() => _isSettingUp = true)
                    : _assistant.ask(help, entry);
              },
            ),
        ],
      ),
      Text(
        [
          hasSelection ? 'about the selection' : 'about the text',
          // So that it is not forgotten.
          if (widget.books?.chosen case final chosen? when chosen.isNotEmpty)
            'with ${chosen.map((path) => path.split('/').last).join(', ')}',
        ].join(', '),
        style: hint,
      ),
      Wrap(
        spacing: Space.m,
        children: [
          WordButton(
            _assistant.place?.service.title ?? 'no provider',
            label: 'Change the provider',
            style: AppType.hint,
            onPressed: () => setState(() => _isSettingUp = true),
          ),
          if (widget.onAddQuotes case final add?)
            WordButton(
              'add quotes',
              label: 'Add what Scholion exported',
              style: AppType.hint,
              onPressed: add,
            ),
          if (widget.books != null)
            WordButton(
              'books',
              label: 'The books to look for quotes in',
              isOn: _showsBooks,
              style: AppType.hint,
              onPressed: () => setState(() => _showsBooks = !_showsBooks),
            ),
          if (sent != null)
            WordButton(
              'sent',
              label: 'Show what was sent',
              isOn: _showsSent,
              style: AppType.hint,
              onPressed: () => setState(() => _showsSent = !_showsSent),
            ),
        ],
      ),
      const SizedBox(height: Space.s),
      if (_assistant.trouble case final trouble?)
        Semantics(
          liveRegion: true,
          child: Text(
            trouble,
            style: AppType.body.copyWith(color: colors.accent),
          ),
        ),
      if (_assistant.added case final added?)
        Semantics(liveRegion: true, child: Text(added, style: hint)),
      if (_assistant.isAsking)
        Row(
          children: [
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  asked == null ? 'Reading another text…' : 'Reading…',
                  style: hint,
                ),
              ),
            ),
            WordButton('stop', onPressed: _assistant.callOff),
          ],
        ),
      if ((_showsBooks, widget.books, widget.onChooseBooks) case (
        true,
        final books?,
        final choose?,
      ))
        BooksPart(books: books, onChoose: choose)
      else if (_showsSent && sent != null) ...[
        SelectableText(
          sent,
          style: AppType.mono.copyWith(color: colors.inkSoft),
        ),
        Text('The key is sent too, and not shown.', style: hint),
      ] else if (found != null) ...[
        if (found.isEmpty && asked == null)
          Text('Nothing to say.', style: hint),
        for (final (i, suggestion) in found.indexed) ...[
          if (i > 0)
            Divider(
              height: Space.l,
              thickness: WritingMetrics.hairline,
              color: colors.line,
            ),
          _entry(colors, entry, suggestion),
        ],
      ],
    ];
  }

  Widget _entry(AppColors colors, TextEntry entry, Suggestion suggestion) {
    final place = _assistant.find(entry, suggestion);
    final faint = AppType.hint.copyWith(color: colors.inkFaint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(suggestion.kind, style: faint),
        const SizedBox(height: Space.xs),
        if (suggestion.source case final source?) ...[
          Text.rich(
            TextSpan(
              text: source.text,
              style: TextStyle(backgroundColor: colors.ochre),
            ),
            style: AppType.body.copyWith(color: colors.ink),
          ),
          const SizedBox(height: Space.xs),
          Text(
            source.reference,
            style: AppType.mono.copyWith(color: colors.inkFaint),
          ),
        ],
        if (suggestion.correction case final correction?)
          Text(
            '${suggestion.passage} → $correction',
            style: AppType.body.copyWith(color: colors.ink),
          )
        else if (suggestion.passage case final passage?)
          Text(
            passage,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppType.bodyItalic.copyWith(color: colors.inkFaint),
          ),
        const SizedBox(height: Space.xs),
        if (suggestion.words.isNotEmpty)
          Text(
            suggestion.words,
            style: AppType.body.copyWith(color: colors.inkSoft),
          ),
        if (suggestion.place case final from?) ...[
          const SizedBox(height: Space.xs),
          Text(from, style: AppType.mono.copyWith(color: colors.inkFaint)),
        ],
        if (suggestion.correction != null && place == null)
          Text('Not in the text just once, so not applied here.', style: faint),
        Wrap(
          spacing: Space.m,
          children: [
            if (suggestion.correction != null && place != null)
              WordButton(
                'apply',
                onPressed: () => _assistant.apply(entry, suggestion),
              ),
            if (suggestion.source != null)
              WordButton(
                'insert',
                onPressed: () => _assistant.insert(entry, suggestion),
              ),
            if ((suggestion.source?.link, widget.onOpen) case (
              final link?,
              final open?,
            ))
              WordButton(
                'open',
                label: 'Open the book at this passage',
                onPressed: () => open(link),
              ),
            if (place != null)
              WordButton('show', onPressed: () => widget.onPassage(place)),
            WordButton(
              _assistant.isKept(suggestion) ? 'kept' : 'keep',
              isOn: _assistant.isKept(suggestion),
              onPressed: () =>
                  _assistant.keep(widget.texts.folder!, entry, suggestion),
            ),
            WordButton(
              'dismiss',
              onPressed: () => _assistant.dismiss(entry, suggestion),
            ),
          ],
        ),
      ],
    );
  }
}

/// Which service answers, with which model and key.
class _SetUp extends StatefulWidget {
  const _SetUp({required this.assistant, required this.onDone});

  final AssistantController assistant;
  final VoidCallback onDone;

  @override
  State<_SetUp> createState() => _SetUpState();
}

class _SetUpState extends State<_SetUp> {
  Service? _service;
  final _address = TextEditingController();
  final _model = TextEditingController();
  final _key = TextEditingController();
  var _hasKey = false;

  Place get _place => (
    service: _service!,
    address: _address.text.trim(),
    model: _model.text.trim(),
  );

  @override
  void initState() {
    super.initState();
    if (widget.assistant.place case final place?) {
      _service = place.service;
      _address.text = place.address;
      _model.text = place.model;
      _lookForKey();
    }
  }

  @override
  void dispose() {
    _address.dispose();
    _model.dispose();
    _key.dispose();
    super.dispose();
  }

  void _choose(Service service) {
    setState(() {
      _service = service;
      _address.text = service.address;
      _model.text = service.model;
      _key.clear();
      _hasKey = false;
    });
    _lookForKey();
  }

  Future<void> _lookForKey() async {
    final service = _service;
    final has = await widget.assistant.hasKey(_place);
    if (mounted && _service == service) setState(() => _hasKey = has);
  }

  Future<void> _save() async {
    if (_model.text.trim().isEmpty) return;
    await widget.assistant.choose(_place, key: _key.text);
    if (mounted && widget.assistant.trouble == null) widget.onDone();
  }

  Future<void> _forget() async {
    await widget.assistant.forgetKey(_place);
    await _lookForKey();
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final hint = AppType.hint.copyWith(color: colors.inkFaint);
    final service = _service;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Who should read along?',
          style: AppType.bodyItalic.copyWith(color: colors.inkSoft),
        ),
        for (final one in Service.values)
          WordButton(
            one.title,
            isOn: one == service,
            onPressed: () => _choose(one),
          ),
        if (service != null) ...[
          const SizedBox(height: Space.m),
          if (service.hasAddress) ...[
            Text('address', style: hint),
            WordField(
              hint: service.address,
              controller: _address,
              onChanged: (_) => _lookForKey(),
            ),
            const SizedBox(height: Space.m),
          ],
          Text('model', style: hint),
          WordField(
            hint: 'the name of a model',
            controller: _model,
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: Space.m),
          if (service.takesKey) ...[
            Text(_hasKey ? 'key, kept already' : 'key', style: hint),
            WordField(
              hint: _hasKey ? 'a new one' : 'your own key',
              controller: _key,
              isSecret: true,
              onSubmitted: (_) => _save(),
            ),
            const SizedBox(height: Space.m),
          ],
          Text(
            service == Service.ollama
                ? 'Your text stays where Ollama runs.'
                : 'Your text goes to this service, and only when you ask. '
                      'Passages from your books go with it, except to '
                      'correct and edit. '
                      'The key stays in the secure storage of this device.',
            style: hint,
          ),
        ],
        if (widget.assistant.trouble case final trouble?)
          Text(trouble, style: AppType.body.copyWith(color: colors.accent)),
        Wrap(
          spacing: Space.m,
          children: [
            if (service != null) WordButton('save', onPressed: _save),
            if (_hasKey) WordButton('forget key', onPressed: _forget),
            WordButton('cancel', onPressed: widget.onDone),
          ],
        ),
      ],
    );
  }
}
