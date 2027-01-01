import CoreGraphics
import Foundation
import Vision

/// Makes out the words in the picture of a page, one byte of grey for each
/// point. Writes the lines to `words` as UTF-8 and returns how many bytes they
/// take, or -2 when it fails. Answers only when it is done. The Dart side is
/// lib/data/page_reader.dart, which finds this by its name.
@_cdecl("gr0weth_read_page")
public func readPage(
  _ grey: UnsafePointer<UInt8>, _ width: Int32, _ height: Int32,
  _ words: UnsafeMutablePointer<UInt8>, _ room: Int32
) -> Int32 {
  autoreleasepool {
    let (width, height) = (Int(width), Int(height))
    let data = Data(bytes: grey, count: width * height)
    guard let provider = CGDataProvider(data: data as CFData),
      let picture = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false,
        intent: .defaultIntent)
    else { return -2 }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    if #available(macOS 13.0, *) {
      request.automaticallyDetectsLanguage = true
    }
    let known = (try? request.supportedRecognitionLanguages()) ?? []
    let own = Locale.preferredLanguages.compactMap { wanted in
      known.first { $0.prefix(2) == wanted.prefix(2) }
    }
    if !own.isEmpty { request.recognitionLanguages = own }
    do {
      try VNImageRequestHandler(cgImage: picture, options: [:]).perform([request])
    } catch {
      return -2
    }
    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    let text = Array(lines.joined(separator: "\n").utf8)
    if text.count > Int(room) { return -2 }
    text.withUnsafeBufferPointer { from in
      if let start = from.baseAddress { words.update(from: start, count: text.count) }
    }
    return Int32(text.count)
  }
}
