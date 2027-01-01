import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A spell checker of the system's.
abstract interface class Spelling {
  /// The languages it knows, such as `es-ES`.
  Future<List<String>> languages();

  /// Where in [text] the mistakes are.
  Future<List<TextRange>> check(String language, String text);

  Future<List<String>> suggest(String language, String word);

  /// Adds [word] to the user's own dictionary.
  Future<void> add(String language, String word);

  /// The one of this system, or null where the app has none yet.
  static Spelling? ofSystem() => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.iOS => const _SystemSpelling(),
    _ => null,
  };
}

/// The other side is windows/runner/spelling.cpp, and the class `Spelling` in
/// macos/Runner/MainFlutterWindow.swift and ios/Runner/AppDelegate.swift.
class _SystemSpelling implements Spelling {
  const _SystemSpelling();

  static const _channel = MethodChannel('gr0weth/spelling');

  @override
  Future<List<String>> languages() async =>
      await _channel.invokeListMethod<String>('languages') ?? const [];

  @override
  Future<List<TextRange>> check(String language, String text) async {
    final found =
        await _channel.invokeListMethod<int>('check', {
          'language': language,
          'text': text,
        }) ??
        const [];
    return [
      for (var i = 0; i + 1 < found.length; i += 2)
        TextRange(start: found[i], end: found[i] + found[i + 1]),
    ];
  }

  @override
  Future<List<String>> suggest(String language, String word) async =>
      await _channel.invokeListMethod<String>('suggest', {
        'language': language,
        'text': word,
      }) ??
      const [];

  @override
  Future<void> add(String language, String word) =>
      _channel.invokeMethod('add', {'language': language, 'text': word});
}
