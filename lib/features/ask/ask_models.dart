/// The shared vocabulary of Ask: who said what, which engine answered and
/// why a request failed. No Flutter here, so it is cheap to test.
library;

/// Who wrote a message.
enum AskRole { reader, companion }

/// Where an answer is written, in order of preference.
enum AskEngineKind {
  /// The phone's own model: Apple Foundation Models (iOS 26+) or Gemini
  /// Nano (Android, ML Kit GenAI). Free, private, offline.
  onDevice,

  /// Apple's Private Cloud Compute model through Foundation Models
  /// (iOS 27+): a larger window and reasoning, still private.
  privateCloud,

  /// Our server (Ultra only): for devices without either of the above.
  cloud;

  static AskEngineKind? parse(String? name) {
    for (final k in values) {
      if (k.name == name) return k;
    }
    return null;
  }
}

/// One line of the conversation.
class AskMessage {
  const AskMessage({
    required this.role,
    required this.text,
    required this.at,
    this.engine,
  });

  final AskRole role;
  final String text;
  final DateTime at;

  /// Which engine wrote a companion message.
  final AskEngineKind? engine;

  Map<String, Object?> toJson() => {
    'role': role.name,
    'text': text,
    'at': at.millisecondsSinceEpoch,
    if (engine != null) 'engine': engine!.name,
  };

  static AskMessage? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final role = raw['role'] == 'reader'
        ? AskRole.reader
        : raw['role'] == 'companion'
        ? AskRole.companion
        : null;
    final text = raw['text'];
    final at = raw['at'];
    if (role == null || text is! String || text.isEmpty || at is! num) {
      return null;
    }
    return AskMessage(
      role: role,
      text: text,
      at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
      engine: AskEngineKind.parse(raw['engine'] as String?),
    );
  }
}

/// How one model stands on this device.
enum AskModelStatus {
  available,

  /// Supported, but switched off (Apple Intelligence off in Settings).
  off,

  /// Supported and on, still downloading or warming up.
  notReady,

  /// The daily allowance of this model is used up (Private Cloud Compute).
  limitReached,

  /// Not on this device, OS or platform.
  unsupported;

  static AskModelStatus parse(Object? raw) => switch (raw) {
    'available' => available,
    'off' || 'appleIntelligenceNotEnabled' => off,
    'notReady' ||
    'modelNotReady' ||
    'downloading' ||
    'downloadable' => notReady,
    'limitReached' => limitReached,
    _ => unsupported,
  };
}

/// What the device's own models can do (from the native bridge).
class AskNativeAvailability {
  const AskNativeAvailability({
    this.apple = false,
    this.onDevice = AskModelStatus.unsupported,
    this.onDeviceContext = 0,
    this.privateCloud = AskModelStatus.unsupported,
    this.privateCloudContext = 0,
  });

  static const none = AskNativeAvailability();

  /// An Apple device (Apple Intelligence is what the reader turns on).
  final bool apple;
  final AskModelStatus onDevice;

  /// The on-device model's window in tokens (4096 on iOS 26, about 4000
  /// for Gemini Nano).
  final int onDeviceContext;
  final AskModelStatus privateCloud;

  /// The Private Cloud Compute window in tokens (32K).
  final int privateCloudContext;

  static AskNativeAvailability fromMap(Map<String, Object?> raw) {
    Map<String, Object?> sub(String k) =>
        (raw[k] as Map?)?.cast<String, Object?>() ?? const {};
    final on = sub('onDevice');
    final pcc = sub('privateCloud');
    return AskNativeAvailability(
      apple: raw['platform'] == 'apple',
      onDevice: AskModelStatus.parse(on['status']),
      onDeviceContext: (on['contextSize'] as num?)?.toInt() ?? 0,
      privateCloud: AskModelStatus.parse(pcc['status']),
      privateCloudContext: (pcc['contextSize'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Why a request failed, in the bridges' and server's stable codes.
enum AskFailure {
  /// The prompt didn't fit (the controller retries smaller or elsewhere).
  context,

  /// The model's safety filters stopped.
  guardrail,
  refusal,

  /// The language isn't supported by this model.
  language,

  /// The model went away (switched off, assets missing, no network).
  unavailable,
  network,

  /// Too many requests, or this model's daily allowance is used up.
  busy,
  quota,

  /// The cloud wants a subscription this reader doesn't have.
  notEntitled,
  cancelled,
  failed;

  static AskFailure parse(String? code) => switch (code) {
    'context' => context,
    'guardrail' => guardrail,
    'refusal' => refusal,
    'language' => language,
    'unavailable' || 'ask_unavailable' => unavailable,
    'network' || 'upstream_error' => network,
    'busy' || 'rate_limited' => busy,
    'quota' || 'quota_exceeded' => quota,
    'not_entitled' || 'not_pro' || 'not_ultra' => notEntitled,
    'cancelled' => cancelled,
    _ => failed,
  };

  /// Worth trying the next engine for: the request itself was fine.
  bool get tryNext =>
      this == context ||
      this == unavailable ||
      this == network ||
      this == busy ||
      this == quota ||
      this == language ||
      this == notEntitled;
}

class AskException implements Exception {
  const AskException(this.failure, [this.message]);

  final AskFailure failure;
  final String? message;

  @override
  String toString() => 'AskException(${failure.name}: $message)';
}
