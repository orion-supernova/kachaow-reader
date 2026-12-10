import 'dart:typed_data';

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

/// This month's cloud-voice allowance (from `GET /quota` or the
/// `X-Quota-*` headers of every synthesis).
class TtsQuota {
  const TtsQuota({
    required this.limit,
    required this.used,
    required this.remaining,
    this.resetsAt,
  });

  final int limit;
  final int used;
  final int remaining;
  final DateTime? resetsAt;

  bool get exhausted => remaining <= 0;

  static TtsQuota? fromJson(Map<String, Object?> json) {
    final limit = (json['limit'] as num?)?.toInt();
    final used = (json['used'] as num?)?.toInt();
    if (limit == null || used == null) return null;
    return TtsQuota(
      limit: limit,
      used: used,
      remaining:
          (json['remaining'] as num?)?.toInt() ??
          (limit - used).clamp(0, limit),
      resetsAt: DateTime.tryParse(json['resetsAt']?.toString() ?? ''),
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

/// One piece of a streamed synthesis: raw audio bytes (in the requested
/// output format) and the character alignment for it.
class ElevenLabsChunk {
  const ElevenLabsChunk({required this.audio, required this.alignment});

  final Uint8List audio;
  final CharAlignment alignment;
}

/// ElevenLabs model ids the app offers.
abstract final class ElevenLabsModels {
  /// Default: most natural long-form reading, 29 languages incl. Turkish.
  static const multilingualV2 = 'eleven_multilingual_v2';

  /// Low latency, half the credits, 32 languages incl. Turkish.
  static const flashV25 = 'eleven_flash_v2_5';

  static const all = [multilingualV2, flashV25];
  static const defaultModel = multilingualV2;
}
