import FlutterMacOS
import Foundation
import Vision

/// On-device text recognition for scanned PDFs, channel `ka_chow_reader/ocr`.
///
/// Dart renders a page with pdfium and sends raw BGRA8888 pixels (no PNG
/// round trip); Apple Vision's accurate recognizer with language correction
/// returns lines, each with per-word boxes, in normalized coordinates with a
/// top-left origin — the shape the Dart layout analyzer expects.
public class OcrPlugin: NSObject, FlutterPlugin {
    /// Recognition is slow (hundreds of ms per page): keep it off the main
    /// thread, one page at a time.
    private let queue = DispatchQueue(label: "ka_chow_reader.ocr", qos: .userInitiated)

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ka_chow_reader/ocr", binaryMessenger: registrar.messenger)
        registrar.addMethodCallDelegate(OcrPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isAvailable":
            result(true)
        case "recognize":
            recognize(call.arguments as? [String: Any] ?? [:], result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func recognize(_ args: [String: Any], result: @escaping FlutterResult) {
        guard let pixels = args["pixels"] as? FlutterStandardTypedData,
              let width = args["width"] as? Int,
              let height = args["height"] as? Int,
              width > 0, height > 0,
              pixels.data.count >= width * height * 4 else {
            result(FlutterError(code: "bad_args", message: "Expected BGRA pixels, width and height", details: nil))
            return
        }
        let languages = args["languages"] as? [String] ?? ["en-US"]
        queue.async {
            do {
                let lines = try OcrCore.recognize(
                    bgra: pixels.data, width: width, height: height, languages: languages)
                DispatchQueue.main.async { result(lines) }
            } catch {
                DispatchQueue.main.async {
                    result(FlutterError(code: "ocr_failed", message: error.localizedDescription, details: nil))
                }
            }
        }
    }
}

/// Platform-neutral Vision code (identical in the iOS runner).
enum OcrCore {
    enum Failure: Error { case image }

    static func recognize(bgra: Data, width: Int, height: Int, languages: [String]) throws -> [[String: Any]] {
        guard let provider = CGDataProvider(data: bgra as CFData) else { throw Failure.image }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                                    | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info,
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ) else { throw Failure.image }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported = supportedLanguages(request)
        let chosen = pick(languages, from: supported)
        if !chosen.isEmpty { request.recognitionLanguages = chosen }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])

        var lines: [[String: Any]] = []
        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            let box = observation.boundingBox // normalized, bottom-left origin
            lines.append([
                "text": text,
                "left": Double(box.minX),
                "top": Double(1 - box.maxY),
                "right": Double(box.maxX),
                "bottom": Double(1 - box.minY),
                "confidence": Double(candidate.confidence),
                "words": words(of: candidate, text: text),
            ])
        }
        return lines
    }

    /// Whitespace-separated words with their own boxes (punctuation kept on
    /// the word, unlike `.byWords` enumeration).
    private static func words(of candidate: VNRecognizedText, text: String) -> [[String: Any]] {
        var out: [[String: Any]] = []
        var index = text.startIndex
        while index < text.endIndex {
            while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
            guard index < text.endIndex else { break }
            var end = index
            while end < text.endIndex, !text[end].isWhitespace { end = text.index(after: end) }
            let range = index..<end
            if let observation = try? candidate.boundingBox(for: range) {
                let b = observation.boundingBox
                out.append([
                    "text": String(text[range]),
                    "left": Double(b.minX),
                    "top": Double(1 - b.maxY),
                    "right": Double(b.maxX),
                    "bottom": Double(1 - b.minY),
                ])
            }
            index = end
        }
        return out
    }

    private static func supportedLanguages(_ request: VNRecognizeTextRequest) -> [String] {
        if #available(iOS 15.0, macOS 12.0, *) {
            return (try? request.supportedRecognitionLanguages()) ?? []
        }
        return (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
            for: .accurate, revision: VNRecognizeTextRequestRevision1)) ?? []
    }

    /// Requested BCP-47 tags (app locale first, then en, tr) matched to what
    /// this OS version's recognizer supports, by full tag or language code.
    private static func pick(_ requested: [String], from supported: [String]) -> [String] {
        var out: [String] = []
        for tag in requested {
            let code = tag.split(separator: "-").first.map(String.init)?.lowercased() ?? tag
            if let exact = supported.first(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                if !out.contains(exact) { out.append(exact) }
            } else if let byCode = supported.first(where: {
                $0.split(separator: "-").first.map(String.init)?.lowercased() == code
            }) {
                if !out.contains(byCode) { out.append(byCode) }
            }
        }
        return out
    }
}
