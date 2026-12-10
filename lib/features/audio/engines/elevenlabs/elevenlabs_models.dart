import 'dart:typed_data';

import 'elevenlabs_alignment.dart';

/// Why an ElevenLabs call failed, in the terms the UI needs.
enum ElevenLabsErrorKind {
  /// No key configured.
  noKey,

  /// The key was rejected (revoked, mistyped).
  invalidKey,

  /// The key works but lacks a permission the call needs (scoped keys).
  missingPermission,

  /// Character/credit quota exhausted for this billing period.
  quotaExceeded,

  /// Too many concurrent requests or the service is busy; retry shortly.
  rateLimited,

  /// The chosen voice is gone (deleted from the user's library).
  voiceNotFound,

  /// No connection, DNS failure, timeout.
  offline,

  /// 5xx or an unparseable response.
  server,

  /// Anything else (4xx validation, etc.).
  unknown,
}

class ElevenLabsException implements Exception {
  const ElevenLabsException(this.kind, {this.status, this.code, this.message});

  final ElevenLabsErrorKind kind;
  final int? status;

  /// ElevenLabs' `detail.status` (e.g. `invalid_api_key`), when given.
  final String? code;
  final String? message;

  /// Worth an automatic retry (vs. needing the user to act).
  bool get isTransient =>
      kind == ElevenLabsErrorKind.rateLimited ||
      kind == ElevenLabsErrorKind.server ||
      kind == ElevenLabsErrorKind.offline;

  @override
  String toString() =>
      'ElevenLabsException(${kind.name}, status: $status, code: $code)';
}

/// A voice in the user's ElevenLabs library.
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

/// Character/credit usage for the current period.
class ElevenLabsSubscription {
  const ElevenLabsSubscription({
    required this.tier,
    required this.characterCount,
    required this.characterLimit,
    this.resetsAt,
  });

  final String tier;
  final int characterCount;
  final int characterLimit;
  final DateTime? resetsAt;

  int get remaining =>
      (characterLimit - characterCount).clamp(0, characterLimit);

  factory ElevenLabsSubscription.fromJson(Map<String, Object?> json) {
    final reset = json['next_character_count_reset_unix'];
    return ElevenLabsSubscription(
      tier: json['tier']?.toString() ?? 'unknown',
      characterCount: (json['character_count'] as num?)?.toInt() ?? 0,
      characterLimit: (json['character_limit'] as num?)?.toInt() ?? 0,
      resetsAt: reset is num
          ? DateTime.fromMillisecondsSinceEpoch(reset.toInt() * 1000)
          : null,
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
