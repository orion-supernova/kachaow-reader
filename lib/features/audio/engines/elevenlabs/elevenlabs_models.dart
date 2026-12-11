import 'dart:typed_data';

import '../../../../core/pro/pro.dart';
import 'elevenlabs_alignment.dart';

/// Why a cloud-voice call failed, in the terms the UI needs.
///
/// Cloud voices go through OUR proxy (server/tts-proxy), never straight to
/// ElevenLabs: the app holds no ElevenLabs key.
enum ElevenLabsErrorKind {
  /// The proxy says this customer has no active Ka-Chaow Pro.
  notPro,

  /// This month's character allowance is used up ([ElevenLabsException.resetsAt]).
  quotaExceeded,

  /// Too many requests, or the service is busy; retry shortly.
  rateLimited,

  /// The chosen voice is no longer offered.
  voiceNotFound,

  /// Cloud voices can't be used from this build/device right now (no store
  /// customer id, App Check refused, proxy misconfigured or paused).
  unavailable,

  /// No connection, DNS failure, timeout.
  offline,

  /// This purchase already has the most devices allowed
  /// ([ElevenLabsException.devices] lists them).
  deviceLimit,

  /// This device was removed from the purchase; it may rejoin at
  /// [ElevenLabsException.retryAt].
  deviceRemoved,

  /// 5xx or an unparseable response.
  server,

  /// Anything else (4xx validation, etc.).
  unknown,
}

class ElevenLabsException implements Exception {
  const ElevenLabsException(
    this.kind, {
    this.status,
    this.code,
    this.message,
    this.resetsAt,
    this.retryAfter,
    this.devices,
    this.maxDevices,
    this.retryAt,
  });

  final ElevenLabsErrorKind kind;
  final int? status;

  /// The proxy's `error.code` (e.g. `quota_exceeded`), when given.
  final String? code;
  final String? message;

  /// When the monthly allowance renews ([ElevenLabsErrorKind.quotaExceeded]).
  final DateTime? resetsAt;

  /// The server's Retry-After, when given.
  final Duration? retryAfter;

  /// The purchase's devices ([ElevenLabsErrorKind.deviceLimit]).
  final List<ProDevice>? devices;
  final int? maxDevices;

  /// When a removed device may join again ([ElevenLabsErrorKind.deviceRemoved]).
  final DateTime? retryAt;

  /// Worth an automatic retry (vs. waiting for the user or the month).
  bool get isTransient =>
      kind == ElevenLabsErrorKind.rateLimited ||
      kind == ElevenLabsErrorKind.server ||
      kind == ElevenLabsErrorKind.offline;

  @override
  String toString() =>
      'ElevenLabsException(${kind.name}, status: $status, code: $code)';
}

/// A cloud voice offered by the proxy (an ElevenLabs voice).
class ElevenLabsVoice {
  const ElevenLabsVoice({
    required this.id,
    required this.name,
    this.category,
    this.previewUrl,
    this.description,
    this.accent,
    this.gender,
    this.language,
  });

  final String id;
  final String name;

  /// premade | cloned | generated | professional | ...
  final String? category;
  final String? previewUrl;
  final String? description;
  final String? accent;
  final String? gender;
  final String? language;

  factory ElevenLabsVoice.fromJson(Map<String, Object?> json) {
    final labels = json['labels'];
    String? label(String k) =>
        labels is Map ? (labels[k] as Object?)?.toString() : null;
    String? str(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    return ElevenLabsVoice(
      id: json['voice_id'] as String? ?? '',
      name: str(json['name']) ?? 'Voice',
      category: str(json['category']),
      previewUrl: str(json['preview_url']),
      description: str(label('description') ?? json['description']),
      accent: str(label('accent')),
      gender: str(label('gender')),
      language: str(label('language')),
    );
  }

  /// A short subtitle: "British · calm", etc.
  String get subtitle =>
      [?accent, ?description].where((s) => s.isNotEmpty).join(' · ');
}

/// Studio Voices quality tiers. The app sends the tier, the server picks
/// the model and charges [defaultWeight] credits per character.
enum StudioVoiceTier {
  /// Clear and quick; one credit per character.
  standard(1),

  /// Richer and more expressive; uses the allowance about twice as fast.
  premium(2);

  const StudioVoiceTier(this.defaultWeight);

  /// Credits per character when the server hasn't said otherwise.
  final double defaultWeight;

  String get id => name;

  static StudioVoiceTier parse(String? id) => StudioVoiceTier.values
      .firstWhere((t) => t.name == id, orElse: () => StudioVoiceTier.standard);
}

/// Which purchase grants Pro, as the server sees it.
enum ProPlan { subscription, lifetime }

/// This month's Studio Voices allowance, in credits (one per Standard
/// character), from `GET /quota` or the `X-Quota-*` headers of every
/// synthesis. Listening time per tier is derived from the server's numbers.
class TtsQuota {
  const TtsQuota({
    required this.limit,
    required this.used,
    required this.remaining,
    this.resetsAt,
    this.plan,
    this.tier,
    this.charsPerMinute = defaultCharsPerMinute,
    this.weights = const {},
    this.cloudAsk,
  });

  /// Characters of speech per minute (the server's `charsPerMinute`).
  static const defaultCharsPerMinute = 900;

  final int limit;
  final int used;
  final int remaining;
  final DateTime? resetsAt;
  final ProPlan? plan;

  /// Pro or Ultra, as the server sees the purchase.
  final ProTier? tier;
  final int charsPerMinute;

  /// This month's cloud Ask questions (Ultra; zero limit on Pro).
  final CloudAskQuota? cloudAsk;

  /// Credits left (one per Standard minute), to one decimal.
  double get creditsLeft => (remaining / charsPerMinute * 10).floorToDouble() / 10;

  /// Credits per character, by tier (from the server; defaults otherwise).
  final Map<StudioVoiceTier, double> weights;

  bool get exhausted => remaining <= 0;

  double weightOf(StudioVoiceTier tier) => weights[tier] ?? tier.defaultWeight;

  /// Whole minutes of listening left on [tier].
  int minutesLeft(StudioVoiceTier tier) =>
      (remaining / (charsPerMinute * weightOf(tier))).floor().clamp(0, 1 << 31);

  /// Whole minutes the full monthly allowance buys on [tier].
  int minutesTotal(StudioVoiceTier tier) =>
      (limit / (charsPerMinute * weightOf(tier))).floor().clamp(0, 1 << 31);

  /// This quota with [previous]'s plan and tier weights where it lacks them
  /// (synthesis headers carry only the credit counts).
  TtsQuota mergedWith(TtsQuota? previous) => previous == null
      ? this
      : TtsQuota(
          limit: limit,
          used: used,
          remaining: remaining,
          resetsAt: resetsAt ?? previous.resetsAt,
          plan: plan ?? previous.plan,
          tier: tier ?? previous.tier,
          cloudAsk: cloudAsk ?? previous.cloudAsk,
          charsPerMinute: weights.isEmpty
              ? previous.charsPerMinute
              : charsPerMinute,
          weights: weights.isEmpty ? previous.weights : weights,
        );

  static TtsQuota? fromJson(Map<String, Object?> json) {
    final limit = (json['limit'] as num?)?.toInt();
    final used = (json['used'] as num?)?.toInt();
    if (limit == null || used == null) return null;
    final weights = <StudioVoiceTier, double>{};
    final tiers = json['tiers'];
    if (tiers is List) {
      for (final t in tiers) {
        if (t is! Map) continue;
        final id = t['id']?.toString();
        final w = (t['weight'] as num?)?.toDouble();
        final tier = StudioVoiceTier.values.where((v) => v.name == id);
        if (tier.isNotEmpty && w != null && w > 0) weights[tier.first] = w;
      }
    }
    return TtsQuota(
      limit: limit,
      used: used,
      remaining:
          (json['remaining'] as num?)?.toInt() ??
          (limit - used).clamp(0, limit),
      resetsAt: DateTime.tryParse(json['resetsAt']?.toString() ?? ''),
      plan: switch (json['plan']) {
        'lifetime' => ProPlan.lifetime,
        'subscription' => ProPlan.subscription,
        _ => null,
      },
      tier: switch (json['tier']) {
        'ultra' => ProTier.ultra,
        'pro' => ProTier.pro,
        _ => null,
      },
      charsPerMinute:
          (json['charsPerMinute'] as num?)?.toInt() ?? defaultCharsPerMinute,
      weights: weights,
      cloudAsk: CloudAskQuota.fromJson(json['cloudAsk']),
    );
  }

  /// From `X-Quota-Limit` / `-Used` / `-Remaining` / `-Resets-At` (header
  /// names lower-cased, as `package:http` gives them); null if absent.
  static TtsQuota? fromHeaders(Map<String, String> headers) {
    final limit = int.tryParse(headers['x-quota-limit'] ?? '');
    final remaining = int.tryParse(headers['x-quota-remaining'] ?? '');
    if (limit == null || remaining == null) return null;
    return TtsQuota(
      limit: limit,
      used: int.tryParse(headers['x-quota-used'] ?? '') ?? limit - remaining,
      remaining: remaining,
      resetsAt: DateTime.tryParse(headers['x-quota-resets-at'] ?? ''),
    );
  }
}

/// The monthly cloud Ask counter (`cloudAsk` in `GET /quota`).
class CloudAskQuota {
  const CloudAskQuota({
    required this.limit,
    required this.used,
    required this.remaining,
    this.resetsAt,
  });

  final int limit;
  final int used;
  final int remaining;
  final DateTime? resetsAt;

  static CloudAskQuota? fromJson(Object? json) {
    if (json is! Map) return null;
    final limit = (json['limit'] as num?)?.toInt();
    if (limit == null) return null;
    final used = (json['used'] as num?)?.toInt() ?? 0;
    return CloudAskQuota(
      limit: limit,
      used: used,
      remaining:
          (json['remaining'] as num?)?.toInt() ?? (limit - used).clamp(0, limit),
      resetsAt: DateTime.tryParse(json['resetsAt']?.toString() ?? ''),
    );
  }
}

/// One device using a purchase's server features (`GET /devices`).
class ProDevice {
  const ProDevice({
    required this.id,
    required this.name,
    required this.lastSeenAt,
    required this.current,
  });

  /// The server's opaque handle (never this install's raw id).
  final String id;
  final String name;
  final DateTime? lastSeenAt;

  /// This device.
  final bool current;

  static ProDevice? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return ProDevice(
      id: id,
      name: json['name']?.toString() ?? '',
      lastSeenAt: DateTime.tryParse(json['lastSeenAt']?.toString() ?? ''),
      current: json['current'] == true,
    );
  }

  static List<ProDevice> listFrom(Object? json) => json is List
      ? [for (final d in json) ?ProDevice.fromJson(d)]
      : const [];
}

/// The purchase's devices and the limit.
class ProDevices {
  const ProDevices({required this.devices, required this.max});

  final List<ProDevice> devices;
  final int max;

  /// Whether this install is one of the active devices (it may remove others).
  bool get includesThisDevice => devices.any((d) => d.current);
}

/// One piece of a streamed synthesis: raw audio bytes (in the requested
/// output format) and the character alignment for it.
class ElevenLabsChunk {
  const ElevenLabsChunk({required this.audio, required this.alignment});

  final Uint8List audio;
  final CharAlignment alignment;
}
