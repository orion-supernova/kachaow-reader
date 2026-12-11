import 'ask_context.dart';
import 'ask_models.dart';
import 'ask_tier.dart';

/// Why Ask can't answer on this device right now (what the sheet explains).
enum AskBlocker {
  /// Apple Intelligence is supported but off: the reader can turn it on.
  appleIntelligenceOff,

  /// The model is still downloading or getting ready.
  notReady,

  /// Private Cloud Compute's daily allowance is used up and there is no
  /// other model.
  limitReached,

  /// Only the cloud could answer here, and it belongs to Ultra.
  needsUltra,

  /// Nothing can answer on this device.
  unsupported,
}

/// The engines to try for one question, best first, or why none can.
class AskEnginePlan {
  const AskEnginePlan(this.order, {this.blocker});

  final List<AskEngineKind> order;
  final AskBlocker? blocker;

  bool get canAsk => order.isNotEmpty;
}

/// Picks engines automatically, in this order of preference:
///
///  1. the on-device model, when everything worth sending fits its window
///     (free, private, offline);
///  2. Private Cloud Compute (iOS 27+), for longer context or when the
///     on-device model is missing;
///  3. the on-device model anyway, with the context trimmed to fit;
///  4. the cloud, for Ultra readers, when the server offers it.
///
/// [idealChars] is the size of the full spoiler-safe context
/// ([AskContext.idealChars]). Later engines are fallbacks the controller
/// moves on to when an earlier one fails in a way another may not
/// ([AskFailure.tryNext]).
AskEnginePlan planAskEngines({
  required AskNativeAvailability native,
  required bool cloudAvailable,
  required AskTier tier,
  required int idealChars,
}) {
  final onDevice = native.onDevice == AskModelStatus.available;
  final pcc = native.privateCloud == AskModelStatus.available;
  final cloud = cloudAvailable && tier.cloud;
  final fits =
      onDevice &&
      idealChars <=
          askContextBudget(AskEngineKind.onDevice, native.onDeviceContext);
  final order = <AskEngineKind>[
    if (fits) AskEngineKind.onDevice,
    if (pcc) AskEngineKind.privateCloud,
    if (onDevice && !fits) AskEngineKind.onDevice,
    if (cloud) AskEngineKind.cloud,
  ];
  if (order.isNotEmpty) return AskEnginePlan(order);
  final AskBlocker blocker;
  if (native.onDevice == AskModelStatus.off) {
    blocker = native.apple
        ? AskBlocker.appleIntelligenceOff
        : AskBlocker.notReady;
  } else if (native.onDevice == AskModelStatus.notReady ||
      native.privateCloud == AskModelStatus.notReady) {
    blocker = AskBlocker.notReady;
  } else if (native.privateCloud == AskModelStatus.limitReached) {
    blocker = AskBlocker.limitReached;
  } else if (cloudAvailable && !tier.cloud) {
    blocker = AskBlocker.needsUltra;
  } else {
    blocker = AskBlocker.unsupported;
  }
  return AskEnginePlan(const [], blocker: blocker);
}

/// The device's own models (iOS: Foundation Models on device and through
/// Private Cloud Compute; Android: Gemini Nano). The real one is
/// AskChannel; tests use a fake.
abstract class AskNativeModel {
  Future<AskNativeAvailability> availability();

  /// One request in a fresh session. [onPartial] gets the text so far.
  /// Throws [AskException].
  Future<String> generate({
    required String id,
    required AskEngineKind engine,
    required String instructions,
    required String prompt,
    required int maxTokens,
    void Function(String text)? onPartial,
  });

  Future<void> cancel(String id);
}

/// One question for the cloud fallback.
class AskCloudRequest {
  const AskCloudRequest({
    required this.question,
    required this.context,
    required this.title,
    this.author,
    this.history = const [],
  });

  final String question;
  final String context;
  final String title;
  final String? author;
  final List<AskMessage> history;

  Map<String, Object?> toJson() => {
    'question': question,
    'context': context,
    'book': {
      'title': title,
      if (author != null && author!.isNotEmpty) 'author': author,
    },
    'history': [
      for (final m in history)
        {
          'role': m.role == AskRole.reader ? 'user' : 'assistant',
          'text': m.text,
        },
    ],
  };
}

/// The server's Ask endpoint. The real one is AskCloudClient.
abstract class AskCloud {
  /// Whether the server offers Ask (false when it answers 503).
  Future<bool> available();

  /// Streams one answer; [onPartial] gets the text so far. Throws
  /// [AskException].
  Future<String> ask(
    AskCloudRequest request, {
    void Function(String text)? onPartial,
  });

  void cancel();
}
