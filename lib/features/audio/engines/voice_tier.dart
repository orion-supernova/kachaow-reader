import '../../../core/pro/pro.dart';

/// The four voice tiers of the narration-voice screen.
enum VoiceTier {
  /// The device's own voices (incl. Enhanced/Premium and Personal Voice).
  system,

  /// Small downloadable on-device Piper voices.
  neural,

  /// Large downloadable on-device models (Kokoro) — Pro.
  advanced,

  /// ElevenLabs cloud voices ("Studio Voices") through our proxy — Pro.
  elevenLabs,
}

/// Prefixes of `AppSettings.narrationVoice`.
abstract final class VoicePrefix {
  static const system = 'system:';
  static const neural = 'neural:';
  static const advanced = 'advanced:';
  static const elevenLabs = 'eleven:';
}

/// A parsed `narrationVoice` value: `auto`, `system:ID`, `neural:ID`,
/// `advanced:ID` or `eleven:VOICE_ID`.
class VoiceSelection {
  const VoiceSelection(this.tier, this.id);

  /// [id] is null for 'auto' (best system voice).
  final VoiceTier tier;
  final String? id;

  static const auto = VoiceSelection(VoiceTier.system, null);

  factory VoiceSelection.parse(String raw) {
    for (final (prefix, tier) in [
      (VoicePrefix.system, VoiceTier.system),
      (VoicePrefix.neural, VoiceTier.neural),
      (VoicePrefix.advanced, VoiceTier.advanced),
      (VoicePrefix.elevenLabs, VoiceTier.elevenLabs),
    ]) {
      if (raw.startsWith(prefix) && raw.length > prefix.length) {
        return VoiceSelection(tier, raw.substring(prefix.length));
      }
    }
    return auto;
  }

  String get encoded => id == null
      ? 'auto'
      : switch (tier) {
          VoiceTier.system => '${VoicePrefix.system}$id',
          VoiceTier.neural => '${VoicePrefix.neural}$id',
          VoiceTier.advanced => '${VoicePrefix.advanced}$id',
          VoiceTier.elevenLabs => '${VoicePrefix.elevenLabs}$id',
        };

  @override
  bool operator ==(Object other) =>
      other is VoiceSelection && other.tier == tier && other.id == id;

  @override
  int get hashCode => Object.hash(tier, id);
}

/// The Pro feature a tier needs, or null when it's free.
ProFeature? proFeatureForTier(VoiceTier tier) => switch (tier) {
  VoiceTier.system || VoiceTier.neural => null,
  VoiceTier.advanced => ProFeature.advancedVoices,
  VoiceTier.elevenLabs => ProFeature.elevenLabsVoices,
};

/// Whether choosing a voice of [tier] needs Pro right now (the gating
/// switchboard in pro.dart decides; the tier map only names the feature).
bool tierRequiresPro(VoiceTier tier) {
  final feature = proFeatureForTier(tier);
  return feature != null && isProFeatureGated(feature);
}

/// Whether a user with [isPro] may narrate with [tier] — used at speak time
/// too, so a lapsed subscription quietly falls back to the system voice
/// instead of failing.
bool tierAllowed(VoiceTier tier, {required bool isPro}) =>
    !tierRequiresPro(tier) || isPro;
