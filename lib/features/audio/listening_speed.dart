import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/pro/pro.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../reader/neural_voices.dart';
import 'engines/advanced_voices.dart';
import 'engines/sherpa_tts_isolate.dart';
import 'engines/voice_pace.dart';
import 'engines/voice_tier.dart';
import 'speech_rate.dart';

/// Listening speed: Listen mode's own pace, separate from the reading and
/// speed-reading WPM.
///
/// It is a multiplier of the narrating voice's natural pace — 1.0× is the
/// voice speaking the way it was made to speak, 1.25× a quarter faster —
/// because that is what a listener hears and what audiobook apps show.
/// Studio Voices are synthesized at their natural speed and stretched at
/// playback, so anything far from 1.0× costs them quality; on-device models
/// have a hard ceiling past which they swallow words ([VoicePace]).
///
/// The choice is remembered **per voice**. 1.0× means a different number of
/// words a minute on every engine (a compact iOS voice is brisk, a Studio
/// narrator unhurried), and the suggested speed differs too, so a pace
/// picked for one voice would be wrong for the next. Switching voices
/// therefore brings back the pace you last chose for that voice, or its
/// suggested speed.
///
/// The reader's `targetWpm` is never read here: speed-reading at 400 WPM
/// and then switching to Listen can't speed the narrator up.

/// What kind of engine narrates, for the speed profile.
enum ListenVoiceKind {
  /// Studio Voices (cloud).
  studio,

  /// AVSpeechSynthesizer (iOS, macOS).
  appleSystem,

  /// Android TextToSpeech.
  androidSystem,

  /// Any other platform's system voice.
  otherSystem,

  /// Small on-device Piper voices.
  piper,

  /// On-device Kokoro.
  kokoro,

  /// On-device Supertonic.
  supertonic,
}

/// The listening-speed range of one voice and where it starts.
@immutable
class ListenSpeedProfile {
  const ListenSpeedProfile({
    required this.suggested,
    required this.min,
    required this.max,
  });

  /// The speed a voice starts at and the one marked "Suggested".
  final double suggested;
  final double min;

  /// The fastest the voice still sounds clean (on-device models) or the
  /// app's general cap.
  final double max;

  double clamp(double speed) => snapListenSpeed(speed.clamp(min, max));

  /// Whether [speed] is the suggested speed (to the step).
  bool isSuggested(double speed) =>
      (snapListenSpeed(speed) - suggested).abs() < kListenSpeedStep / 2;

  @override
  bool operator ==(Object other) =>
      other is ListenSpeedProfile &&
      other.suggested == suggested &&
      other.min == min &&
      other.max == max;

  @override
  int get hashCode => Object.hash(suggested, min, max);
}

/// The smallest speed change (the steppers, the slider's divisions).
const double kListenSpeedStep = 0.05;

/// Slowest listening speed offered anywhere.
const double kListenSpeedMin = 0.5;

/// Fastest listening speed offered anywhere.
const double kListenSpeedMax = 2.0;

/// Speeds the lock-screen speed button cycles through.
const List<double> kListenSpeedPresets = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

/// Rounds [speed] to the step (and away from float noise like 1.0500001).
double snapListenSpeed(double speed) =>
    ((speed / kListenSpeedStep).round() * kListenSpeedStep * 100).round() / 100;

/// Natural pace (WPM) of Studio Voices at 1.0×. Their audio is played at
/// `naturalSpeedForRate(rate)`, so the narrator's rate 0.5 (175 WPM) is
/// their 1.0×.
const double kStudioNaturalWpm = kReferenceWpm / 2;

/// The speed profile of [kind]. [maxSpeed] is the on-device model's clean
/// ceiling ([VoicePace]), if it has one.
///
/// Suggested speeds: 1.0× (the voice's own pace) everywhere, except the two
/// engines whose natural pace is brisk for long listening. The compact iOS
/// voices and the Piper models both read ~206 WPM at 1.0×, well above the
/// 150–180 WPM audiobook narrators use, so they start at 0.9× (~185 WPM).
ListenSpeedProfile listenSpeedProfile(
  ListenVoiceKind kind, {
  double? maxSpeed,
}) {
  final suggested = switch (kind) {
    ListenVoiceKind.appleSystem || ListenVoiceKind.piper => 0.9,
    _ => 1.0,
  };
  var max = kListenSpeedMax;
  if (maxSpeed != null) {
    // Round DOWN to the step: the ceiling must stay clean.
    final floored =
        ((maxSpeed + 1e-9) / kListenSpeedStep).floor() * kListenSpeedStep;
    max = snapListenSpeed(floored.clamp(suggested, kListenSpeedMax));
  }
  return ListenSpeedProfile(
    suggested: suggested,
    min: kListenSpeedMin,
    max: max,
  );
}

/// The voice Listen actually narrates with: what the narration router would
/// pick for the current selection (a voice that isn't downloaded, or a
/// Studio Voice without Pro, falls back to the device voice).
@immutable
class ListenVoice {
  const ListenVoice({
    required this.key,
    required this.kind,
    required this.nominalWpm,
    this.maxSpeed,
  });

  /// Stable key the speed is remembered under: the encoded selection
  /// (`auto`, `system:…`, `eleven:…`, …).
  final String key;
  final ListenVoiceKind kind;

  /// The voice's natural pace at 1.0× as far as known without measuring it
  /// (the engines refine this live, see `NaturalPace`).
  final double nominalWpm;

  /// The model's clean ceiling as a multiplier of its natural pace.
  final double? maxSpeed;

  ListenSpeedProfile get profile =>
      listenSpeedProfile(kind, maxSpeed: maxSpeed);

  @override
  bool operator ==(Object other) =>
      other is ListenVoice &&
      other.key == key &&
      other.kind == kind &&
      other.nominalWpm == nominalWpm &&
      other.maxSpeed == maxSpeed;

  @override
  int get hashCode => Object.hash(key, kind, nominalWpm, maxSpeed);
}

/// The platform's system-voice kind and natural pace.
ListenVoice systemListenVoice(String key, TargetPlatform platform) =>
    switch (platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => ListenVoice(
        key: key,
        kind: ListenVoiceKind.appleSystem,
        nominalWpm: kIosNaturalWpm,
      ),
      TargetPlatform.android => ListenVoice(
        key: key,
        kind: ListenVoiceKind.androidSystem,
        nominalWpm: kAndroidNaturalWpm,
      ),
      _ => ListenVoice(
        key: key,
        kind: ListenVoiceKind.otherSystem,
        nominalWpm: kReferenceWpm / 2,
      ),
    };

/// An on-device model's [ListenVoice] for a book in [locale].
ListenVoice modelListenVoice(String key, SherpaModelSpec spec, String locale) {
  final pace = voicePaceFor(spec.family, voiceLanguage(spec, locale));
  return ListenVoice(
    key: key,
    kind: switch (spec.family) {
      SherpaFamily.vits => ListenVoiceKind.piper,
      SherpaFamily.kokoro => ListenVoiceKind.kokoro,
      SherpaFamily.supertonic => ListenVoiceKind.supertonic,
    },
    nominalWpm: pace.naturalWpm,
    maxSpeed: pace.wpmAt(pace.maxSpeed) / pace.naturalWpm,
  );
}

/// The Studio Voice [ListenVoice].
ListenVoice studioListenVoice(String key) => ListenVoice(
  key: key,
  kind: ListenVoiceKind.studio,
  nominalWpm: kStudioNaturalWpm,
);

/// The voice Listen narrates with now. Mirrors `narrationEngineProvider`'s
/// routing (a selection that can't speak yet falls back to the automatic
/// device voice).
final listenVoiceProvider = Provider<ListenVoice>((ref) {
  final (voice, locale) = ref.watch(
    settingsProvider.select((s) => (s.narrationVoice, s.localeCode)),
  );
  final platform = defaultTargetPlatform;
  final selection = VoiceSelection.parse(voice);
  final id = selection.id;
  ListenVoice fallback() => systemListenVoice('auto', platform);
  if (id == null) return fallback();
  final isPro = ref.watch(proStatusProvider);
  if (!tierAllowed(selection.tier, isPro: isPro)) return fallback();
  switch (selection.tier) {
    case VoiceTier.system:
      return systemListenVoice(selection.encoded, platform);
    case VoiceTier.elevenLabs:
      return studioListenVoice(selection.encoded);
    case VoiceTier.neural:
      final dir = ref.watch(neuralVoiceStoreProvider).modelDirOf(id);
      if (dir == null) return fallback();
      return modelListenVoice(
        selection.encoded,
        SherpaModelSpec.vits(dir, id),
        locale,
      );
    case VoiceTier.advanced:
      final spec = ref.watch(advancedVoiceStoreProvider).specFor(id);
      if (spec == null) return fallback();
      return modelListenVoice(selection.encoded, spec, locale);
  }
});

/// The listening speed carried over from the old shared-WPM model, or null
/// to start at the voice's suggested speed.
///
/// Before 1.0.33 Listen narrated at the reader's target WPM. That WPM only
/// says something about how the reader likes to *listen* when they were
/// listening (Listen was the mode they last used) and it sits in a range a
/// narrator speaks in. A speed reader's 300+ WPM, or anything set in
/// another mode, is not carried: it was the bug.
double? migratedListenSpeed({
  required int targetWpm,
  required bool wasListening,
  required ListenVoice voice,
}) {
  if (!wasListening) return null;
  // 100–225 WPM is a narrator's range. Above it is a reading speed (and
  // the untouched default, 250, which nobody chose for listening).
  if (targetWpm < 100 || targetWpm > 225) return null;
  final profile = voice.profile;
  final speed = profile.clamp(targetWpm / voice.nominalWpm);
  // Within a step of the suggested speed: just use the suggestion (and
  // don't pin the voice to a stored value).
  if (profile.isSuggested(speed)) return null;
  return speed;
}

/// SharedPreferences key of the per-voice speeds (JSON `{voiceKey: speed}`).
const String kListenSpeedsPrefsKey = 'listen.speeds.v1';

/// Set once the one-time migration from the shared WPM has run.
const String kListenSpeedsMigratedKey = 'listen.speeds.migrated.v1';

/// The listening speeds the reader chose, per voice key. A voice without an
/// entry speaks at its suggested speed.
class ListeningSpeeds extends Notifier<Map<String, double>> {
  SharedPreferences? get _prefs {
    try {
      return ref.read(sharedPrefsProvider);
    } catch (_) {
      return null; // not overridden (some tests): memory only
    }
  }

  @override
  Map<String, double> build() {
    final prefs = _prefs;
    final speeds = <String, double>{};
    try {
      final raw = prefs?.getString(kListenSpeedsPrefsKey);
      if (raw != null) {
        final decoded = (jsonDecode(raw) as Map).cast<String, Object?>();
        for (final e in decoded.entries) {
          final v = e.value;
          if (v is num && v > 0) speeds[e.key] = v.toDouble();
        }
      }
    } catch (_) {
      // A corrupt entry just means suggested speeds.
    }
    if (prefs != null && prefs.getBool(kListenSpeedsMigratedKey) != true) {
      unawaited(prefs.setBool(kListenSpeedsMigratedKey, true));
      final settings = ref.read(settingsProvider);
      final voice = ref.read(listenVoiceProvider);
      final carried = migratedListenSpeed(
        targetWpm: settings.targetWpm,
        wasListening: settings.readingMode == ReaderMode.audio,
        voice: voice,
      );
      if (carried != null && !speeds.containsKey(voice.key)) {
        speeds[voice.key] = carried;
        _save(speeds);
      }
    }
    return Map.unmodifiable(speeds);
  }

  void _save(Map<String, double> speeds) {
    unawaited(_prefs?.setString(kListenSpeedsPrefsKey, jsonEncode(speeds)));
  }

  /// The speed [voice] narrates at: the stored choice, or its suggestion.
  double speedFor(ListenVoice voice) {
    final profile = voice.profile;
    final stored = state[voice.key];
    return stored == null ? profile.suggested : profile.clamp(stored);
  }

  /// Remembers [speed] for [voice] (clamped to its range). Choosing the
  /// suggested speed forgets the entry, so a later change of the
  /// suggestion reaches this voice too.
  void set(ListenVoice voice, double speed) {
    final profile = voice.profile;
    final next = Map<String, double>.of(state);
    final clamped = profile.clamp(speed);
    if (profile.isSuggested(clamped)) {
      next.remove(voice.key);
    } else {
      next[voice.key] = clamped;
    }
    state = Map.unmodifiable(next);
    _save(next);
  }

  void resetToSuggested(ListenVoice voice) =>
      set(voice, voice.profile.suggested);
}

final listeningSpeedsProvider =
    NotifierProvider<ListeningSpeeds, Map<String, double>>(ListeningSpeeds.new);

/// The current voice's listening speed.
final listenSpeedProvider = Provider<double>((ref) {
  final voice = ref.watch(listenVoiceProvider);
  ref.watch(listeningSpeedsProvider);
  return ref.read(listeningSpeedsProvider.notifier).speedFor(voice);
});

/// The preset after [current] that [profile] allows (wrapping to the
/// slowest), for the lock-screen speed button.
double nextListenSpeedPreset(double current, ListenSpeedProfile profile) {
  final presets = [
    for (final p in kListenSpeedPresets)
      if (p >= profile.min - 1e-9 && p <= profile.max + 1e-9) p,
  ];
  if (presets.isEmpty) return profile.suggested;
  for (final p in presets) {
    if (p > current + 1e-9) return p;
  }
  return presets.first;
}

/// "1.0×", "1.25×" — one decimal at least, two when the step needs them,
/// with the locale's decimal separator (Turkish writes "1,25×").
String formatListenSpeed(double speed, String localeCode) {
  final snapped = snapListenSpeed(speed);
  var text = snapped.toStringAsFixed(2);
  if (text.endsWith('0')) text = text.substring(0, text.length - 1);
  final lang = localeCode.toLowerCase().split(RegExp('[-_]')).first;
  const commaLanguages = {
    'tr', 'de', 'fr', 'es', 'it', 'pt', 'nl', 'ru', 'pl', 'sv', 'da', //
    'fi', 'nb', 'cs', 'ro', 'hu', 'el', 'uk', 'id',
  };
  if (commaLanguages.contains(lang)) text = text.replaceAll('.', ',');
  return '$text×';
}
