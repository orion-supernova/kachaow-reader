import Flutter
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Ask about the book (`ka_chow_reader/ask`) on Apple's Foundation Models:
/// the on-device `SystemLanguageModel` (iOS 26+) and, on iOS 27+, the
/// `PrivateCloudComputeLanguageModel` (a larger model with reasoning and a
/// 32K window, still private). The Dart side owns the spoiler-safe context,
/// the prompts, the engine choice and the conversation; this is a thin,
/// stateless bridge like RecapsPlugin:
///
///  * `availability` → {platform: "apple",
///      onDevice: {status, contextSize}, privateCloud: {status, contextSize}}
///    status: `available` | `off` | `notReady` | `limitReached` | `unsupported`.
///  * `generate` {id, engine: "onDevice" | "privateCloud", instructions,
///    prompt, maxTokens, stream} → String. With `stream`, `partial`
///    {id, text} calls come back first. Errors are FlutterError codes:
///    `context`, `guardrail`, `refusal`, `language`, `unavailable`,
///    `network`, `quota`, `busy`, `cancelled`, `failed`.
///  * `cancel` {id}.
///
/// Everything touching FoundationModels sits behind `canImport` and
/// `#available`, so the app builds and runs on iOS 15 (the framework is
/// weak-linked in Runner's OTHER_LDFLAGS). Private Cloud Compute also needs
/// its entitlement on the App ID; without it the model reports itself
/// unavailable and Ask stays on device.
public class AskPlugin: NSObject, FlutterPlugin {
  private let channel: FlutterMethodChannel
  private var tasks: [String: Any] = [:] // id → Task (type-erased for iOS 15)
  private var pccModel: Any? // PrivateCloudComputeLanguageModel, made once

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "ka_chow_reader/ask",
      binaryMessenger: registrar.messenger()
    )
    registrar.addMethodCallDelegate(AskPlugin(channel: channel), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "availability":
      availability(result: result)
    case "generate":
      generate(args, result: result)
    case "cancel":
      cancel(args["id"] as? String)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: Availability

  private func availability(result: @escaping FlutterResult) {
    var onDevice: [String: Any] = ["status": "unsupported", "contextSize": 0]
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let model = SystemLanguageModel.default
      let status: String
      switch model.availability {
      case .available: status = "available"
      case .unavailable(.appleIntelligenceNotEnabled): status = "off"
      case .unavailable(.modelNotReady): status = "notReady"
      case .unavailable: status = "unsupported"
      }
      onDevice = ["status": status, "contextSize": model.contextSize]
    }
    if #available(iOS 27.0, *) {
      let device = onDevice
      Task { [weak self] in
        let pcc = await self?.privateCloudAvailability()
          ?? ["status": "unsupported", "contextSize": 0]
        await MainActor.run {
          result(["platform": "apple", "onDevice": device, "privateCloud": pcc])
        }
      }
      return
    }
    #endif
    result([
      "platform": "apple",
      "onDevice": onDevice,
      "privateCloud": ["status": "unsupported", "contextSize": 0],
    ])
  }

  #if canImport(FoundationModels)
  @available(iOS 27.0, *)
  private func privateCloud() -> PrivateCloudComputeLanguageModel {
    if let model = pccModel as? PrivateCloudComputeLanguageModel { return model }
    let model = PrivateCloudComputeLanguageModel()
    pccModel = model
    return model
  }

  @available(iOS 27.0, *)
  private func privateCloudAvailability() async -> [String: Any] {
    // PCC needs Apple's managed entitlement com.apple.developer.private-cloud-compute.
    // Without it the model still reports .available but every request fails, so
    // it stays off until Info.plist KCPrivateCloudCompute is true (set it together
    // with the entitlement in Runner.entitlements once Apple grants it).
    guard Bundle.main.object(forInfoDictionaryKey: "KCPrivateCloudCompute") as? Bool == true else {
      return ["status": "unsupported", "contextSize": 0]
    }
    let model = await MainActor.run { self.privateCloud() }
    let status: String
    switch model.availability {
    case .available:
      status = model.quotaUsage.isLimitReached ? "limitReached" : "available"
    case .unavailable(.systemNotReady):
      status = "notReady"
    case .unavailable:
      status = "unsupported"
    }
    var contextSize = 0
    if status == "available" {
      contextSize = (try? await model.contextSize) ?? 32_768
    }
    return ["status": status, "contextSize": contextSize]
  }
  #endif

  // MARK: Generation

  private func generate(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let id = args["id"] as? String,
          let prompt = args["prompt"] as? String,
          !prompt.isEmpty else {
      result(FlutterError(code: "failed", message: "Missing arguments", details: nil))
      return
    }
    let engine = args["engine"] as? String ?? "onDevice"
    #if canImport(FoundationModels)
    if #available(iOS 26.0, *) {
      let instructions = args["instructions"] as? String
      let maxTokens = args["maxTokens"] as? Int
      let stream = args["stream"] as? Bool ?? false
      var pcc: Any? = nil
      if engine == "privateCloud" {
        guard #available(iOS 27.0, *) else {
          result(FlutterError(code: "unavailable", message: "Needs iOS 27", details: nil))
          return
        }
        pcc = privateCloud()
      }
      let task = Task { [weak self] in
        do {
          let onPartial: ((String) -> Void)? = stream
            ? { partial in self?.send(partial: partial, id: id) }
            : nil
          let text: String
          if #available(iOS 27.0, *), let model = pcc as? PrivateCloudComputeLanguageModel {
            text = try await Self.runPrivateCloud(
              model: model,
              instructions: instructions,
              prompt: prompt,
              maxTokens: maxTokens,
              onPartial: onPartial
            )
          } else {
            text = try await Self.runOnDevice(
              instructions: instructions,
              prompt: prompt,
              maxTokens: maxTokens,
              onPartial: onPartial
            )
          }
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
  /// The on-device model, one fresh session per question (the Dart side
  /// sends the recent conversation in the prompt, so a long chat can't
  /// creep past the 4K window).
  @available(iOS 26.0, *)
  private static func runOnDevice(
    instructions: String?,
    prompt: String,
    maxTokens: Int?,
    onPartial: ((String) -> Void)?
  ) async throws -> String {
    // Questions about the reader's own book are about the text in front of
    // the model: the permissive guardrails keep a war novel's battle from
    // tripping the default filters (harmful generation is still refused).
    let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    let session = LanguageModelSession(model: model, instructions: instructions)
    let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: maxTokens)
    guard let onPartial = onPartial else {
      return try await session.respond(to: prompt, options: options).content
    }
    return try await collect(session.streamResponse(to: prompt, options: options), onPartial)
  }

  /// Private Cloud Compute with light reasoning: quick answers, with room
  /// for the longer context it was chosen for.
  @available(iOS 27.0, *)
  private static func runPrivateCloud(
    model: PrivateCloudComputeLanguageModel,
    instructions: String?,
    prompt: String,
    maxTokens: Int?,
    onPartial: ((String) -> Void)?
  ) async throws -> String {
    let session = LanguageModelSession(model: model, instructions: instructions)
    let options = GenerationOptions(temperature: 0.4, maximumResponseTokens: maxTokens)
    let context = ContextOptions(reasoningLevel: .light)
    guard let onPartial = onPartial else {
      return try await session.respond(
        to: prompt, options: options, contextOptions: context
      ).content
    }
    return try await collect(
      session.streamResponse(to: prompt, options: options, contextOptions: context),
      onPartial
    )
  }

  @available(iOS 26.0, *)
  private static func collect(
    _ stream: LanguageModelSession.ResponseStream<String>,
    _ onPartial: (String) -> Void
  ) async throws -> String {
    var last = ""
    var lastSent = Date.distantPast
    for try await snapshot in stream {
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
      if let e = error as? PrivateCloudComputeLanguageModel.Error {
        switch e {
        case .networkFailure: return "network"
        case .quotaLimitReached: return "quota"
        case .serviceUnavailable: return "unavailable"
        @unknown default: return "failed"
        }
      }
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
}
