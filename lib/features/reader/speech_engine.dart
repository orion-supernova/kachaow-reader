import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../providers.dart';
import '../audio/speech_rate.dart';
import '../audio/engines/advanced_voices.dart';
import '../audio/engines/elevenlabs/elevenlabs_providers.dart';
import '../audio/engines/sherpa_tts_isolate.dart';
import '../audio/engines/voice_pace.dart';
import '../audio/engines/voice_tier.dart';
import 'neural_speech_engine.dart';
import 'neural_voices.dart';
import 'tts_service.dart';

/// The narrator's view of a speech backend. Implementations: the system
/// TTS ([SystemSpeechEngine], AVSpeechSynthesizer / Android TextToSpeech),
/// the on-device neural engine (downloadable Piper voices and the free
/// "Advanced" models) and ElevenLabs (Pro, bring-your-own-key).
///
/// Contract:
///  * [speak] starts one utterance; its events echo the given requestId.
///  * [onWordBoundary] carries character offsets into the utterance text
///    (the narrator maps them back to tokens).
///  * [onFinish] fires exactly once per utterance that plays to the end;
///    a [stop]ped utterance emits nothing.
///  * `rate` is the engine-neutral speech rate from
///    `speechRateForWpm` (lib/features/audio/speech_rate.dart): 0.5 means
///    175 words per minute. Each engine converts it to its native scale so
///    the same WPM sounds the same on every engine and platform.
///  * `breakAfter` says what follows the utterance in the book (another
///    sentence, a new paragraph, ...). Engines that render audio leave a
///    matching pause after it; the others may ignore it.
abstract class SpeechEngine {
  Stream<int?> get onFinish;
  Stream<TtsWordBoundary> get onWordBoundary;
  Stream<String> get onError;

  /// Ensures the engine is ready to speak [locale] with the currently
  /// selected voice (loads languages/models as needed).
  Future<void> prepare(String locale);

  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  });

  Future<void> stop();
}

/// What an utterance is and what follows it, for the pause after it.
enum SpeechBreak {
  /// Another sentence of the same paragraph follows.
  sentence,

  /// The paragraph ends here (or the book does).
  paragraph,

  /// A new section or chapter follows (a scene break, a heading).
  section,

  /// The utterance IS a heading / chapter title.
  heading,
}

/// Optional capability (additive to [SpeechEngine]): engines that render
/// their own audio sound better given a little more than one short
/// sentence at a time — the model gets intonation context and a three-word
/// sentence isn't clipped. When [groupsShortSentences] is true the narrator
/// joins short consecutive sentences of one paragraph into one utterance.
abstract interface class UtterancePlanning {
  bool get groupsShortSentences;
}

/// Optional capability (additive to [SpeechEngine]): change the speaking
/// rate of the utterance that is playing RIGHT NOW, without restarting it.
///
/// Returns true when the new rate was applied in place (word boundaries keep
/// flowing, [SpeechEngine.onFinish] still fires once). Returns false when
/// the engine can't — the caller should then restart the utterance (stop +
/// speak from the cursor) to apply the rate. Engines also use [rate] for
/// every later [SpeechEngine.speak] until told otherwise by its `rate`
/// argument.
abstract interface class LiveRateControl {
  Future<bool> setLiveRate(double rate);
}

/// Applies a live rate change to [engine] if it supports it; false
/// otherwise (see [LiveRateControl]).
Future<bool> trySetLiveRate(SpeechEngine engine, double rate) async {
  if (engine is LiveRateControl) {
    return (engine as LiveRateControl).setLiveRate(rate);
  }
  return false;
}

/// Optional capability (additive to [SpeechEngine]): synthesize [text]
/// ahead of time — typically the NEXT sentence while the current one plays —
/// so its [SpeechEngine.speak] starts without a synthesis gap. Never plays
/// anything and never emits events; safe to call at any time.
abstract interface class SpeechPrefetch {
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  });
}

/// The app's rate convention is `wpm / 350`, so 0.5 is natural speech
/// (~175 wpm, AVSpeechSynthesizer's default). Audio engines with a natural
/// speed of 1.0 (Piper, Kokoro, ElevenLabs playback) multiply by this.
/// Clamped to what still sounds like speech.
double naturalSpeedForRate(double rate) => (rate * 2).clamp(0.5, 2.5);

/// System TTS backend. When no explicit voice is selected it prefers the
/// best-quality installed voice for the locale (premium > enhanced >
/// default) — iOS defaults to the lowest-quality compact voice otherwise.
class SystemSpeechEngine implements SpeechEngine {
  SystemSpeechEngine({
    required this.tts,
    required this.selectedVoiceId,
    PaceCalibration? calibration,
  }) : calibration = calibration ?? PaceCalibration();

  final TtsService tts;

  /// Measured natural pace per voice; filled lazily by [prepare].
  final PaceCalibration calibration;
  final Set<String> _measuring = {};

  /// The user's chosen system voice identifier, or null for auto-best.
  final String? Function() selectedVoiceId;

  String _locale = 'en';
  String? _resolvedVoiceId;
  String? _resolvedForLocale;
  String? _resolvedForSelection;

  @override
  Stream<int?> get onFinish => tts.onFinish;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => tts.onWordBoundary;
  @override
  Stream<String> get onError => tts.onError;

  @override
  Future<void> prepare(String locale) async {
    _locale = locale;
    await tts.setLanguage(locale);
    final selection = selectedVoiceId();
    if (_resolvedForLocale == locale && _resolvedForSelection == selection) {
      return;
    }
    _resolvedForLocale = locale;
    _resolvedForSelection = selection;
    if (selection != null) {
      _resolvedVoiceId = selection;
    } else {
      _resolvedVoiceId = await bestVoiceFor(tts, locale);
    }
    _calibrateInBackground();
  }

  static String get _platformKey => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => 'apple',
    TargetPlatform.android => 'android',
    _ => 'other',
  };

  String get _calibrationKey =>
      PaceCalibration.keyFor(_platformKey, _resolvedVoiceId, _locale);

  /// Measures the resolved voice's natural pace once (per voice, per app
  /// run unless the host persisted it). Never blocks speech: until the
  /// measurement lands, the measured platform default is used.
  void _calibrateInBackground() {
    if (!_locale.toLowerCase().startsWith('en')) {
      // The calibration passage is English; other languages keep the
      // platform default rather than a skewed reading.
      return;
    }
    final key = _calibrationKey;
    if (calibration.has(key) || _measuring.contains(key)) return;
    _measuring.add(key);
    unawaited(() async {
      try {
        final seconds = await tts.measureSpeechSeconds(
          text: kCalibrationPassage,
          language: _locale,
          voiceId: _resolvedVoiceId,
        );
        final wpm = seconds == null
            ? null
            : wpmFromMeasurement(words: kCalibrationWords, seconds: seconds);
        if (wpm != null) calibration.record(key, wpm);
      } catch (_) {
        // Keep the default.
      } finally {
        _measuring.remove(key);
      }
    }());
  }

  /// Native rate for the engine-neutral [rate] on this platform.
  double nativeRateFor(double rate) {
    final measured = calibration.naturalWpm(_calibrationKey);
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => iosNativeRate(
        rate,
        naturalWpm: measured ?? kIosNaturalWpm,
      ),
      TargetPlatform.android => androidNativeRate(
        rate,
        naturalWpm: measured ?? kAndroidNaturalWpm,
      ),
      _ => rate,
    };
  }

  /// Best-quality installed voice id for [locale], or null to let the
  /// platform pick (premium > enhanced > default; stable within a tier).
  static Future<String?> bestVoiceFor(TtsService tts, String locale) async {
    final voices = await tts.getVoices(language: locale);
    if (voices.isEmpty) return null;
    int rank(TtsVoice v) => switch (v.quality) {
      'premium' => 2,
      'enhanced' => 1,
      _ => 0,
    };
    voices.sort((a, b) {
      final byQuality = rank(b) - rank(a);
      return byQuality != 0 ? byQuality : a.name.compareTo(b.name);
    });
    final best = voices.first;
    // Only override the platform default when it actually buys quality.
    return rank(best) > 0 ? best.id : null;
  }

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) {
    // The system voices pause on their own.
    return tts.speak(
      text: text,
      language: _locale,
      voiceId: _resolvedVoiceId,
      rate: nativeRateFor(rate),
      requestId: requestId,
    );
  }

  @override
  Future<void> stop() => tts.stop();
}

/// Routes narration to whichever engine backs the selected voice, and
/// merges all engines' event streams — the narrator filters by requestId,
/// so events from a superseded engine are ignored like any stale event.
class NarrationRouter
    implements
        SpeechEngine,
        LiveRateControl,
        SpeechPrefetch,
        UtterancePlanning {
  NarrationRouter({required this.engines, required this.activeEngine});

  /// All engines whose events should reach the narrator.
  final List<SpeechEngine> engines;

  /// Resolves the engine for the CURRENT voice selection.
  final SpeechEngine Function() activeEngine;

  SpeechEngine? _speakingOn;

  @override
  Stream<int?> get onFinish =>
      StreamGroup.merge([for (final e in engines) e.onFinish]);
  @override
  Stream<TtsWordBoundary> get onWordBoundary =>
      StreamGroup.merge([for (final e in engines) e.onWordBoundary]);
  @override
  Stream<String> get onError =>
      StreamGroup.merge([for (final e in engines) e.onError]);

  @override
  Future<void> prepare(String locale) => activeEngine().prepare(locale);

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) {
    final engine = activeEngine();
    _speakingOn = engine;
    return engine.speak(
      text: text,
      rate: rate,
      requestId: requestId,
      breakAfter: breakAfter,
    );
  }

  @override
  bool get groupsShortSentences {
    final engine = activeEngine();
    return engine is UtterancePlanning &&
        (engine as UtterancePlanning).groupsShortSentences;
  }

  @override
  Future<void> stop() async {
    // Stop the engine that actually spoke — the selection may have changed.
    await (_speakingOn ?? activeEngine()).stop();
    _speakingOn = null;
  }

  @override
  Future<bool> setLiveRate(double rate) async {
    final engine = _speakingOn;
    if (engine == null) return false;
    return trySetLiveRate(engine, rate);
  }

  @override
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    final engine = activeEngine();
    if (engine is SpeechPrefetch) {
      await (engine as SpeechPrefetch).prefetch(
        text,
        rate,
        breakAfter: breakAfter,
      );
    }
  }
}

/// Minimal broadcast merge (avoids an async package dependency).
class StreamGroup {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    final controller = StreamController<T>.broadcast();
    for (final s in streams) {
      s.listen(controller.add, onError: controller.addError);
    }
    return controller.stream;
  }
}

/// The engine the narrator speaks through. Routes by the selected voice's
/// tier:
///  * 'neural:' → the on-device engine once that voice is downloaded;
///  * 'advanced:' → the on-device engine once the model is downloaded
///    (free, like the small neural voices);
///  * 'eleven:' → ElevenLabs when the user has Pro and a key is stored;
///  * anything else (including the cases above when not ready) → the
///    system voice, so narration never goes silent.
final narrationEngineProvider = Provider<SpeechEngine>((ref) {
  final system = ref.watch(systemSpeechEngineProvider);
  final neural = ref.watch(neuralSpeechEngineProvider);
  final eleven = ref.watch(elevenLabsSpeechEngineProvider);
  return NarrationRouter(
    engines: [system, neural, eleven],
    activeEngine: () {
      final selection = VoiceSelection.parse(
        ref.read(settingsProvider).narrationVoice,
      );
      final id = selection.id;
      if (id == null) return system;
      final isPro = ref.read(proStatusProvider);
      if (!tierAllowed(selection.tier, isPro: isPro)) return system;
      switch (selection.tier) {
        case VoiceTier.system:
          return system;
        case VoiceTier.neural:
          final store = ref.read(neuralVoiceStoreProvider.notifier);
          return store.statusOf(id) == NeuralVoiceStatus.ready
              ? neural
              : system;
        case VoiceTier.advanced:
          final store = ref.read(advancedVoiceStoreProvider.notifier);
          return store.specFor(id) != null ? neural : system;
        case VoiceTier.elevenLabs:
          final keys = ref.read(elevenLabsKeyStoreProvider.notifier);
          // An unloaded key store still routes to ElevenLabs: the engine
          // reads the keychain itself and falls back if there's no key.
          return (!keys.isLoaded || keys.hasKey) ? eleven : system;
      }
    },
  );
});

final systemSpeechEngineProvider = Provider<SystemSpeechEngine>((ref) {
  return SystemSpeechEngine(
    tts: ref.watch(ttsServiceProvider),
    calibration: ref.watch(paceCalibrationProvider),
    selectedVoiceId: () {
      final v = ref.read(settingsProvider).narrationVoice;
      return v.startsWith('system:')
          ? v.substring('system:'.length)
          : null; // 'auto' and neural selections resolve elsewhere
    },
  );
});

/// The fastest pace (WPM) the voice Listen mode speaks with right now can
/// say cleanly, or null when it isn't one of the on-device models (system
/// and cloud voices keep the full range). Mirrors the routing of
/// [narrationEngineProvider]: a model that isn't downloaded falls back to
/// the system voice, so it sets no ceiling either.
final narrationMaxWpmProvider = Provider<int?>((ref) {
  final (voice, locale) = ref.watch(
    settingsProvider.select((s) => (s.narrationVoice, s.localeCode)),
  );
  final selection = VoiceSelection.parse(voice);
  final id = selection.id;
  if (id == null) return null;
  SherpaModelSpec? spec;
  switch (selection.tier) {
    case VoiceTier.neural:
      final dir = ref.watch(neuralVoiceStoreProvider).modelDirOf(id);
      spec = dir == null ? null : SherpaModelSpec.vits(dir, id);
    case VoiceTier.advanced:
      spec = ref.watch(advancedVoiceStoreProvider).specFor(id);
    case VoiceTier.system || VoiceTier.elevenLabs:
      spec = null;
  }
  if (spec == null) return null;
  return voicePaceFor(spec.family, voiceLanguage(spec, locale)).maxWpm;
});

/// The pace Listen mode actually reads at: the reader's target WPM, held
/// to the voice's ceiling ([narrationMaxWpmProvider]). The target itself is
/// left alone, so the other modes keep their own speed.
int listenWpm(int targetWpm, int? maxWpm) =>
    maxWpm == null ? targetWpm : (targetWpm < maxWpm ? targetWpm : maxWpm);

/// The target WPM after a Listen-mode request for [requested] WPM: held to
/// [maxWpm]. Null when nothing should change — a "faster" at the ceiling
/// leaves a higher target (set in another mode) alone.
int? listenTargetFor(int requested, {required int target, int? maxWpm}) {
  if (maxWpm == null || requested < maxWpm) return requested;
  return target < maxWpm ? maxWpm : null;
}
