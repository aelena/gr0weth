import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show FrameTiming;

import 'package:gr0weth/data/page_reader.dart';
import 'package:gr0weth/data/spelling.dart';
import 'package:gr0weth/design/theme.dart';
import 'package:gr0weth/design/tokens.dart';
import 'package:gr0weth/writing/writing_area.dart';
import 'package:gr0weth/writing/writing_controller.dart';
import 'package:material_ui/material_ui.dart';

import 'long_text.dart';

/// Types into a text of 50,000 words and writes down how long each letter takes,
/// in the app's own editor and in a plain [TextField].
///
///     flutter build windows --release -t tool/measure_typing.dart
///     set GR0WETH_REPORT=report.json, then start the .exe
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final report = <String, Object>{};
  final body = longText(50000);

  final text = WritingController(body);
  final focus = FocusNode();
  report['own editor'] = await _measure(
    WritingArea(controller: text, focusNode: focus, label: 'text'),
    focus,
    place: (at) => text.select(TextSelection.collapsed(offset: at)),
    type: () => text.replaceSelection('x'),
    length: body.length,
  );

  final plain = TextEditingController(text: body);
  final plainFocus = FocusNode();
  report['plain TextField'] = await _measure(
    TextField(
      controller: plain,
      focusNode: plainFocus,
      maxLines: null,
      expands: true,
      style: AppType.noteBody,
    ),
    plainFocus,
    place: (at) => plain.selection = TextSelection.collapsed(offset: at),
    type: () {
      final at = plain.selection.start;
      plain.value = TextEditingValue(
        text: plain.text.replaceRange(at, at, 'x'),
        selection: TextSelection.collapsed(offset: at + 1),
      );
    },
    length: body.length,
  );

  // The spell checker of Windows, over the same road as in the app.
  if (Spelling.ofSystem() case final spelling?) {
    const sentence = 'The reader wieghs the sentence.';
    final found = await spelling.check('en-US', sentence);
    report['spelling'] = {
      'languages': await spelling.languages(),
      'found': [for (final range in found) range.textInside(sentence)],
      'better': await spelling.suggest('en-US', 'wieghs'),
    };
  }

  // The text recognition of the system, as the scanned books use it.
  if (PageReader.ofSystem() case final reader?) {
    final page = await _pictureOf('The margin is a courtesy\nof the printer.');
    final time = Stopwatch()..start();
    try {
      report['scan'] = {
        'found': reader.read(page).join(' '),
        'ms': time.elapsedMilliseconds,
      };
    } on NoPageReader {
      report['scan'] = {'found': 'no language'};
    }
  }

  const pretty = JsonEncoder.withIndent('  ');
  final path = Platform.environment['GR0WETH_REPORT'] ?? 'report.json';
  File(path).writeAsStringSync(pretty.convert(report), flush: true);
  exit(0);
}

Future<PagePicture> _pictureOf(String text) async {
  const width = 1700;
  const height = 2400;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawPaint(Paint()..color = Colors.white);
  TextPainter(
      text: TextSpan(
        text: text,
        style: AppType.noteBody.copyWith(color: Colors.black, fontSize: 60),
      ),
      textDirection: TextDirection.ltr,
    )
    ..layout()
    ..paint(canvas, const Offset(200, 300));
  final image = await recorder.endRecording().toImage(width, height);
  final points = (await image.toByteData())!.buffer.asUint8List();
  return (
    grey: Uint8List.fromList([
      for (var i = 0; i < points.length; i += 4) points[i],
    ]),
    width: width,
    height: height,
  );
}

Future<Map<String, Object>> _measure(
  Widget editor,
  FocusNode focus, {
  required void Function(int at) place,
  required void Function() type,
  required int length,
}) async {
  final binding = WidgetsBinding.instance;
  final opening = Stopwatch()..start();
  runApp(
    MaterialApp(
      theme: appTheme(Brightness.light),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: WritingMetrics.column, child: editor),
        ),
      ),
    ),
  );
  await binding.endOfFrame;
  opening.stop();
  focus.requestFocus();
  await binding.endOfFrame;

  final result = <String, Object>{'opening_ms': opening.elapsedMilliseconds};
  for (final (name, at) in [
    ('start', 200),
    ('middle', length ~/ 2),
    ('end', length),
  ]) {
    place(at);
    await binding.endOfFrame;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final drawing = <double>[];
    void note(List<FrameTiming> timings) => drawing.addAll(
      timings.map((t) => t.rasterDuration.inMicroseconds / 1000),
    );
    binding.addTimingsCallback(note);
    final working = <double>[];
    for (var i = 0; i < 60; i++) {
      // The edit and the frame that shows it. Waiting for the screen to be
      // ready for the next frame is not part of it.
      final edit = Stopwatch()..start();
      type();
      edit.stop();
      final frame = Stopwatch();
      binding.scheduleFrameCallback((_) => frame.start());
      await binding.endOfFrame;
      frame.stop();
      working.add(
        (edit.elapsedMicroseconds + frame.elapsedMicroseconds) / 1000,
      );
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    binding.removeTimingsCallback(note);
    result[name] = {
      'working_ms': _spread(working),
      'drawing_ms': _spread(drawing),
    };
  }
  return result;
}

Map<String, double> _spread(List<double> times) {
  if (times.isEmpty) return {};
  final sorted = [...times]..sort();
  double at(double share) => sorted[((sorted.length - 1) * share).round()];
  return {'middle': at(0.5), 'slowest in 20': at(0.95), 'slowest': sorted.last};
}
