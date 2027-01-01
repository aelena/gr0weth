import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Spelling") {
      Spelling.open(registrar.messenger())
    }
  }
}

/// The spell checker of the system. The other side is lib/data/spelling.dart,
/// which writes languages as `es-ES` where Apple has `es_ES`.
enum Spelling {
  static func open(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "gr0weth/spelling", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      let given = call.arguments as? [String: String] ?? [:]
      let text = given["text"] ?? ""
      let language = known(given["language"] ?? "")
      switch call.method {
      case "languages":
        result(all.map { $0.replacingOccurrences(of: "_", with: "-") })
      case "check":
        result(language.map { check(text, $0) } ?? [Int]())
      case "suggest":
        result(language.map { suggest(text, $0) } ?? [String]())
      case "add":
        UITextChecker.learnWord(text)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static var all: [String] { UITextChecker.availableLanguages }

  /// `en-US` is only `en` on some systems.
  private static func known(_ language: String) -> String? {
    let own = language.replacingOccurrences(of: "-", with: "_")
    if all.contains(own) { return own }
    let short = String(own.prefix { $0 != "_" })
    return all.first { $0 == short } ?? all.first { $0.hasPrefix(short + "_") }
  }

  /// Start and length of each mistake, in UTF-16 units as in Dart.
  private static func check(_ text: String, _ language: String) -> [Int] {
    let length = (text as NSString).length
    var found: [Int] = []
    var from = 0
    while from < length {
      let mistake = UITextChecker().rangeOfMisspelledWord(
        in: text, range: NSRange(location: 0, length: length), startingAt: from,
        wrap: false, language: language)
      if mistake.location == NSNotFound || mistake.length == 0 { break }
      found += [mistake.location, mistake.length]
      from = mistake.location + mistake.length
    }
    return found
  }

  private static func suggest(_ word: String, _ language: String) -> [String] {
    let range = NSRange(location: 0, length: (word as NSString).length)
    let words = UITextChecker().guesses(
      forWordRange: range, in: word, language: language)
    return Array((words ?? []).prefix(5))
  }
}
