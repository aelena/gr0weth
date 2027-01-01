/// Asking a language model for an answer in a given shape. None of the services
/// has a library for Dart that runs everywhere, so this speaks HTTP.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

enum Service {
  anthropic('Anthropic', 'https://api.anthropic.com', 'claude-opus-5-6'),
  gemini(
    'Gemini',
    'https://generativelanguage.googleapis.com',
    'gemini-3.8-flash',
  ),
  compatible(
    'OpenAI or compatible',
    'https://api.openai.com/v1',
    'gpt-6.3-astra',
  ),

  /// On the user's own computer. Which models are there, only they know.
  ollama('Ollama', 'http://localhost:11434', '');

  const Service(this.title, this.address, this.model);

  final String title;
  final String address;
  final String model;

  /// Only these can be somewhere else.
  bool get hasAddress => this == compatible || this == ollama;
  bool get takesKey => this != ollama;
}

/// Where to ask. The key is not in here.
typedef Place = ({Service service, String address, String model});

/// What is sent, all of it except the key.
typedef Question = ({Uri to, Map<String, String> headers, String body});

/// Words for the user on why there is no answer.
class NoAnswer implements Exception {
  const NoAnswer(this.why);

  final String why;

  @override
  String toString() => why;
}

/// Room for the answer and for what the model thinks before it.
const _answerRoom = 16000;

/// Models that let another one answer what they refuse by mistake.
final _handsOver = RegExp(
  r'^claude-(?:fable-5-[12]|opus-5(?:-[56])?|sonnet-5-[56])$',
);

Question question(
  Place place, {
  required String task,
  required String text,
  required Map<String, Object> schema,
}) {
  final base = place.address.trim().replaceAll(RegExp(r'/+$'), '');
  final messages = [
    {'role': 'system', 'content': task},
    {'role': 'user', 'content': text},
  ];
  final (path, body) = switch (place.service) {
    Service.anthropic => (
      '/v1/messages',
      {
        'model': place.model,
        'max_tokens': _answerRoom,
        if (_handsOver.hasMatch(place.model)) 'fallbacks': 'default',
        'system': task,
        'messages': [messages.last],
        'output_config': {
          'format': {'type': 'json_schema', 'schema': schema},
        },
      },
    ),
    Service.gemini => (
      '/v1beta/models/${Uri.encodeComponent(place.model)}:generateContent',
      {
        'systemInstruction': {
          'parts': [
            {'text': task},
          ],
        },
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': text},
            ],
          },
        ],
        'generationConfig': {
          'responseFormat': {
            'text': {'mimeType': 'APPLICATION_JSON', 'schema': schema},
          },
        },
      },
    ),
    Service.compatible => (
      '/chat/completions',
      {
        'model': place.model,
        'messages': messages,
        'response_format': {
          'type': 'json_schema',
          'json_schema': {
            'name': 'suggestions',
            'strict': true,
            'schema': schema,
          },
        },
      },
    ),
    Service.ollama => (
      '/api/chat',
      {
        'model': place.model,
        'messages': messages,
        'stream': false,
        'format': schema,
        // Without this it reads only the end of a long text, and does not say.
        'options': {
          'num_ctx': math.max(8192, (task.length + text.length) ~/ 2 + 4096),
        },
      },
    ),
  };
  final to = Uri.tryParse('$base$path');
  if (to == null ||
      !to.hasAuthority ||
      !to.isScheme('http') && !to.isScheme('https')) {
    throw const NoAnswer('The address is not one of a web service.');
  }
  return (
    to: to,
    headers: {
      'content-type': 'application/json',
      if (place.service == Service.anthropic) ...{
        'anthropic-version': '2026-10-21',
        if (_handsOver.hasMatch(place.model))
          'anthropic-beta': 'server-side-fallback-2026-07-01',
      },
    },
    body: jsonEncode(body),
  );
}

/// One question on its way, which can be called off.
class Asking {
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  var _isOff = false;

  bool get isOff => _isOff;

  void callOff() {
    _isOff = true;
    _client.close(force: true);
  }

  /// The words of the answer, and the model that gave it.
  Future<({String words, String model})> send(
    Place place,
    Question question,
    String? key,
  ) async {
    final to = question.to;
    final isHere =
        to.host == 'localhost' ||
        (InternetAddress.tryParse(to.host)?.isLoopback ?? false);
    if (key != null && !to.isScheme('https') && !isHere) {
      throw const NoAnswer('A key is only sent to an https address.');
    }
    try {
      final request = await _client.postUrl(to);
      // Another address must not be given the key or the text.
      request.followRedirects = false;
      question.headers.forEach(request.headers.set);
      if (key != null) {
        switch (place.service) {
          case Service.anthropic:
            request.headers.set('x-api-key', key);
          case Service.gemini:
            request.headers.set('x-goog-api-key', key);
          case Service.compatible || Service.ollama:
            request.headers.set('authorization', 'Bearer $key');
        }
      }
      request.add(utf8.encode(question.body));
      final response = await request.close().timeout(
        const Duration(minutes: 10),
      );
      final body = await utf8.decodeStream(response);
      if (response.statusCode != 200) {
        throw NoAnswer(_failure(place, response.statusCode, body));
      }
      return _read(place, jsonDecode(body) as Map<String, dynamic>);
    } on NoAnswer {
      rethrow;
    } on FormatException {
      throw NoAnswer('${place.service.title} sent something unreadable.');
    } on TypeError {
      throw NoAnswer('${place.service.title} sent something unexpected.');
    } on Exception {
      // No details, which could hold the key or the text.
      throw NoAnswer(
        place.service == Service.ollama
            ? 'Ollama does not answer. Is it running?'
            : '${place.service.title} cannot be reached.',
      );
    } finally {
      _client.close();
    }
  }
}

String _failure(Place place, int status, String body) {
  String? said;
  try {
    final error = (jsonDecode(body) as Map)['error'];
    said = '${error is Map ? error['message'] : error}'.split('\n').first;
    if (said.length > 200) said = '${said.substring(0, 200)}…';
  } on Object {
    said = null;
  }
  final name = place.service.title;
  return switch (status) {
    // What is said here can repeat part of the key.
    401 || 403 => '$name does not accept the key.',
    404 => '$name does not have the model “${place.model}”.',
    429 => '$name says it is too much for now. Try again later.',
    >= 500 => '$name has trouble of its own. Try again later.',
    _ => '$name refused the request${said == null ? '.' : ': $said'}',
  };
}

({String words, String model}) _read(Place place, Map<String, dynamic> answer) {
  final String? words;
  final String? end;
  switch (place.service) {
    case Service.anthropic:
      end = answer['stop_reason'] as String?;
      words =
          (answer['content'] as List)
                  .where((block) => block['type'] == 'text')
                  .lastOrNull?['text']
              as String?;
    case Service.gemini:
      final first = (answer['candidates'] as List?)?.firstOrNull;
      end = (first?['finishReason'] as String?)?.toLowerCase() ?? 'refusal';
      words = (first?['content']?['parts'] as List?)
          ?.where((part) => part['thought'] != true)
          .map((part) => part['text'] ?? '')
          .join();
    case Service.compatible:
      final first = (answer['choices'] as List).first;
      end = first['message']['refusal'] != null
          ? 'refusal'
          : first['finish_reason'] as String?;
      words = first['message']['content'] as String?;
    case Service.ollama:
      end = answer['done_reason'] as String?;
      words = answer['message']['content'] as String?;
  }
  switch (end) {
    case 'end_turn' || 'stop' || null:
      break;
    case 'max_tokens' || 'length' || 'model_context_window_exceeded':
      throw const NoAnswer('The answer was too long. Select less text.');
    case 'schema_enforcement_failed':
      throw const NoAnswer('The answer came out wrong. Try again.');
    default:
      throw const NoAnswer('The model declined to answer.');
  }
  if (words == null || words.trim().isEmpty) {
    throw const NoAnswer('The answer was empty. Try again.');
  }
  final by = answer['model'] ?? answer['modelVersion'];
  return (words: words, model: by is String ? by : place.model);
}
