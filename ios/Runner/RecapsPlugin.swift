import Flutter
import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

/// On-device book recaps (`ka_chow_reader/recaps`) on Apple's Foundation
/// Models (iOS 26+, Apple Intelligence devices). Nothing leaves the phone.
///
/// The Dart side owns everything about *what* is summarized (the no-spoiler
/// range, chunking, the prompts, the cache); this plugin is a thin, stateless
/// bridge to the system model:
///
///  * `availability` {displayLanguage} → {status, contextSize, languages}
///    where status is `available` | `deviceNotEligible` |
///    `appleIntelligenceNotEnabled` | `modelNotReady` | `unsupported`, and
///    languages is `[{code, name, englishName}]` (names localized to
///    displayLanguage, englishName for prompts).
///  * `generate` {id, instructions, prompt, maxTokens, stream} → String.
///    With `stream`, partial text arrives first as `partial` {id, text}
///    calls back to Dart. Errors come back as FlutterError codes:
///    `context` (prompt too long), `guardrail`, `refusal`, `language`,
///    `unavailable`, `busy`, `cancelled`, `failed`.
///  * `cancel` {id}.
///  * `detectLanguage` {text} → BCP-47 language code or nil (Natural
///    Language, on device, any iOS).
///
/// Everything touching FoundationModels sits behind `canImport` and
/// `#available(iOS 26)`, so the app still builds and runs on iOS 15; there
/// `availability` reports `unsupported` and Dart hides the feature. The
/// framework is weak-linked (Runner's OTHER_LDFLAGS).
public class RecapsPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var tasks: [String: Any] = [:] // id → Task (type-erased for iOS 15)

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ka_chow_reader/recaps",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(RecapsPlugin(channel: channel), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "availability":
      result(availability(displayLanguage: args["displayLanguage"] as? String))
    case "generate":
      generate(args, result: result)
    case "cancel":
      cancel(args["id"] as? String)
      result(nil)
    case "detectLanguage":
      result(Self.detectLanguage(args["text"] as? String ?? ""))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Availability

  private func availability(displayLanguage: String?) -> [String: Any] {
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let model = SystemLanguageModel.default
      let status: String
      switch model.availability {
      case .available:
        status = "available"
      case .unavailable(.deviceNotEligible):
        status = "deviceNotEligible"
      case .unavailable(.appleIntelligenceNotEnabled):
        status = "appleIntelligenceNotEnabled"
      case .unavailable(.modelNotReady):
        status = "modelNotReady"
      case .unavailable:
        status = "unsupported"
      }
      let display = Locale(identifier: displayLanguage ?? Locale.preferredLanguages.first ?? "en")
      let english = Locale(identifier: "en")
      var seen = Set<String>()
      var languages: [[String: String]] = []
      for language in model.supportedLanguages {
        guard let code = language.languageCode?.identifier, !seen.contains(code) else { continue }
        seen.insert(code)
        languages.append([
          "code": code,
          "name": display.localizedString(forLanguageCode: code) ?? code,
          "englishName": english.localizedString(forLanguageCode: code) ?? code,
        ])
      }
      languages.sort { $0["code"]! < $1["code"]! }
      return [
        "status": status,
        "contextSize": model.contextSize,
        "languages": languages,
      ]
    }
    #endif
    return ["status": "unsupported", "contextSize": 0, "languages": [[String: String]]()]
  }

  // MARK: Generation

  private func generate(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let id = args["id"] as? String,
          let prompt = args["prompt"] as? String,
          !prompt.isEmpty else {
      result(FlutterError(code: "failed", message: "Missing arguments", details: nil))
      return
    }
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let instructions = args["instructions"] as? String
      let maxTokens = args["maxTokens"] as? Int
      let stream = args["stream"] as? Bool ?? false
      let task = Task { [weak self] in
        do {
          let text = try await Self.run(
            instructions: instructions,
            prompt: prompt,
            maxTokens: maxTokens,
            onPartial: stream
              ? { partial in self?.send(partial: partial, id: id) }
              : nil
          )
          await MainActor.run {
            self?.tasks[id] = nil
            result(text)
          }
        } catch {
          let code = Task.isCancelled || error is CancellationError
            ? "cancelled"
            : Self.code(for: error)
          await MainActor.run {
            self?.tasks[id] = nil
            result(FlutterError(code: code, message: "\(error)", details: nil))
          }
        }
      }
      tasks[id] = task
      return
    }
    #endif
    result(FlutterError(code: "unavailable", message: "Foundation Models unavailable", details: nil))
  }

  private func cancel(_ id: String?) {
    guard let id = id else { return }
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      (tasks[id] as? Task<Void, Never>)?.cancel()
    }
    #endif
    tasks[id] = nil
  }

  private func send(partial: String, id: String) {
    DispatchQueue.main.async { [weak self] in
      self?.channel.invokeMethod("partial", arguments: ["id": id, "text": partial])
    }
  }

  #if canImport(FoundationModels)
  /// One fresh session per request: recaps never share a transcript, so a
  /// long book can't creep past the context window across calls.
  @available(iOS 26.0, *)
  private static func run(
    instructions: String?,
    prompt: String,
    maxTokens: Int?,
    onPartial: ((String) -> Void)?
  ) async throws -> String {
    // Summarizing the reader's own book is a content transformation:
    // the permissive guardrails keep a war novel's battle from tripping
    // the default filters (the model still refuses harmful generation).
    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    let session = LanguageModelSession(model: model, instructions: instructions)
    let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: maxTokens)
    guard let onPartial = onPartial else {
      return try await session.respond(to: prompt, options: options).content
    }
    var last = ""
    var lastSent = Date.distantPast
    for try await snapshot in session.streamResponse(to: prompt, options: options) {
      try Task.checkCancellation()
      last = snapshot.content
      // ~12 updates a second is smooth on screen and light on the channel.
      if Date().timeIntervalSince(lastSent) > 0.08 {
        lastSent = Date()
        onPartial(last)
      }
    }
    onPartial(last)
    return last
  }

  /// Maps the framework's errors to the channel's stable codes.
  @available(iOS 26.0, *)
  private static func code(for error: Error) -> String {
    if #available(iOS 27.0, *) {
      if let e = error as? LanguageModelError {
        switch e {
        case .contextSizeExceeded: return "context"
        case .guardrailViolation: return "guardrail"
        case .refusal: return "refusal"
        case .unsupportedLanguageOrLocale: return "language"
        case .rateLimited: return "busy"
        default: return "failed"
        }
      }
    }
    if let e = error as? LanguageModelSession.GenerationError {
      switch e {
      case .exceededContextWindowSize: return "context"
      case .guardrailViolation: return "guardrail"
      case .refusal: return "refusal"
      case .unsupportedLanguageOrLocale: return "language"
      case .assetsUnavailable: return "unavailable"
      case .rateLimited, .concurrentRequests: return "busy"
      default: return "failed"
      }
    }
    return "failed"
  }
  #endif

  // MARK: Language

  /// The dominant language of [text], for books whose file named none.
  private static func detectLanguage(_ text: String) -> String? {
    let sample = String(text.prefix(4000))
    guard !sample.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(sample)
    guard let language = recognizer.dominantLanguage, language != .undetermined else {
      return nil
    }
    return language.rawValue
  }
}
