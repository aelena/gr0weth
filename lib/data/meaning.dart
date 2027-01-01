import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// Why there is no meaning to search by.
enum MeaningTrouble { notRunning, noModel, failed }

class MeaningException implements Exception {
  const MeaningException(this.trouble);

  final MeaningTrouble trouble;
}

/// What a text is about, as a direction: texts that say the same, in other
/// words or in another language, point nearly the same way.
typedef Direction = ({Int8List parts, double length});

/// Asks Ollama what texts are about. Only ever on this computer, so the address
/// is no setting.
class Meaning {
  const Meaning({this.address = 'http://127.0.0.1:11434'});

  final String address;

  static const model = 'qwen3-embedding:0.6b';
  static const modelSize = '639 MB';

  /// The model puts what matters most first, so the rest can be left out.
  static const parts = 768;

  /// The directions of passages.
  Future<List<Direction>> ofPassages(List<String> texts) => _ask(texts);

  /// The directions of what to look for. The model wants to be told.
  Future<List<Direction>> ofQueries(List<String> texts) => _ask([
    for (final text in texts)
      'Instruct: Given a part of a text that someone is writing, retrieve '
          'passages from books that support it, oppose it or open it up\n'
          'Query:$text',
  ]);

  Future<List<Direction>> _ask(List<String> texts) => _post(
    '/api/embed',
    {'model': model, 'input': texts, 'keep_alive': '10m'},
    (response) async {
      final answer = jsonDecode(await utf8.decodeStream(response)) as Map;
      final found = [
        for (final numbers in answer['embeddings'] as List)
          directionOf([...(numbers as List).cast<num>()]),
      ];
      if (found.length != texts.length) throw const FormatException();
      return found;
    },
  );

  /// Lets Ollama fetch the model, and says how much of it is there.
  Future<void> fetchModel(void Function(double part) onPart) =>
      _post('/api/pull', {'model': model}, (response) async {
        var isThere = false;
        final lines = response
            .transform(utf8.decoder)
            .transform(const LineSplitter());
        await for (final line in lines.where((line) => line.isNotEmpty)) {
          final step = jsonDecode(line) as Map;
          if (step['error'] != null) throw const FormatException();
          isThere = step['status'] == 'success';
          // The model is one large file among a few tiny ones.
          if ((step['total'], step['completed'])
              case (final int total, final int done) when total > 1000000) {
            onPart(done / total);
          }
        }
        if (!isThere) throw const FormatException();
      });

  Future<T> _post<T>(
    String path,
    Map<String, Object> body,
    Future<T> Function(HttpClientResponse response) read,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      // A proxy would be another computer.
      ..findProxy = (_) => 'DIRECT';
    try {
      final request = await client.postUrl(Uri.parse('$address$path'));
      request
        ..followRedirects = false
        ..headers.contentType = ContentType.json
        ..add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(
        const Duration(minutes: 10),
      );
      if (response.statusCode == 404) {
        throw const MeaningException(MeaningTrouble.noModel);
      }
      if (response.statusCode != 200) throw const FormatException();
      return await read(response);
    } on MeaningException {
      rethrow;
    } on SocketException {
      throw const MeaningException(MeaningTrouble.notRunning);
    } on Exception {
      throw const MeaningException(MeaningTrouble.failed);
    } on TypeError {
      throw const MeaningException(MeaningTrouble.failed);
    } finally {
      client.close(force: true);
    }
  }
}

/// One byte for each number is a quarter of the room, and finds the same.
Direction directionOf(List<num> numbers) {
  final own = numbers.take(Meaning.parts).toList();
  final most = own.fold(0.0, (most, n) => math.max(most, n.abs().toDouble()));
  final parts = Int8List.fromList([
    for (final n in own) most == 0 ? 0 : (n / most * 127).round(),
  ]);
  return (
    parts: parts,
    length: math.sqrt(parts.fold(0, (sum, n) => sum + n * n)),
  );
}

/// From 1 for the same direction to -1 for the opposite one.
double likeness(Direction a, Int8List parts, double length) {
  final own = a.parts;
  final end = math.min(own.length, parts.length);
  var sum = 0;
  for (var i = 0; i < end; i++) {
    sum += own[i] * parts[i];
  }
  final both = a.length * length;
  return both == 0 ? 0 : sum / both;
}
