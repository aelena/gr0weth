import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/plain.dart';
import '../design/tokens.dart';
import '../writing/writing_controller.dart';
import 'word_button.dart';
import 'word_field.dart';

/// Finds words in the open text and selects them one after the other.
class FindLine extends StatefulWidget {
  const FindLine({
    super.key,
    required this.text,
    required this.focusNode,
    required this.onClose,
    this.words = '',
  });

  final WritingController text;
  final FocusNode focusNode;
  final VoidCallback onClose;

  /// What to look for at first.
  final String words;

  @override
  State<FindLine> createState() => _FindLineState();
}

class _FindLineState extends State<FindLine> {
  late final _words = TextEditingController(text: widget.words);
  var _places = <int>[];
  var _at = -1;
  int? _version;
  String? _looked;

  @override
  void initState() {
    super.initState();
    if (widget.words.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _find());
    }
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  void _look() {
    final looked = plain(_words.text);
    if (looked == _looked && widget.text.version == _version) return;
    _looked = looked;
    _version = widget.text.version;
    _places = [];
    if (looked.isEmpty) return;
    final text = plain(widget.text.text);
    for (
      var at = text.indexOf(looked);
      at >= 0;
      at = text.indexOf(looked, at + looked.length)
    ) {
      _places.add(at);
    }
  }

  /// The first place from the caret on.
  void _find() {
    if (!mounted) return;
    setState(() {
      _look();
      final from = widget.text.selection.start;
      final next = _places.indexWhere((place) => place >= from);
      _at = _places.isEmpty ? -1 : (next < 0 ? 0 : next);
    });
    _show();
  }

  void _step(int by) {
    setState(() {
      _look();
      _at = _places.isEmpty ? -1 : (_at + by) % _places.length;
    });
    _show();
    widget.focusNode.requestFocus();
  }

  void _show() {
    if (_at < 0) return;
    widget.text.select(
      TextSelection(
        baseOffset: _places[_at],
        extentOffset: _places[_at] + _words.text.length,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      const SingleActivator(LogicalKeyboardKey.enter, shift: true): () =>
          _step(-1),
    },
    child: Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: Space.m,
      children: [
        SizedBox(
          width: WritingMetrics.findWidth,
          child: WordField(
            hint: 'find in this text',
            controller: _words,
            focusNode: widget.focusNode,
            autofocus: true,
            onChanged: (_) => _find(),
            onSubmitted: (_) => _step(1),
          ),
        ),
        Text(
          _words.text.isEmpty
              ? ''
              : _places.isEmpty
              ? 'none'
              : '${_at + 1} of ${_places.length}',
          style: AppType.mono.copyWith(color: AppColors.of(context).inkFaint),
        ),
        WordButton('previous', onPressed: () => _step(-1)),
        WordButton('next', onPressed: () => _step(1)),
        WordButton('close', onPressed: widget.onClose),
      ],
    ),
  );
}
