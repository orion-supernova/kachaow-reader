import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../audio/speech_rate.dart';
import 'neural_speech_engine.dart';
import 'neural_voices.dart';
import 'tts_service.dart';

/// The narrator's view of a speech backend. Implementations: the system
/// TTS ([SystemSpeechEngine], AVSpeechSynthesizer / Android TextToSpeech)
/// and the on-device neural engine (downloadable Piper voices).
///
/// Contract:
///  * [speak] starts one utterance; its events echo the given requestId.
///  * [onWordBoundary] carries character offsets into the utterance text
///    (the narrator maps them back to tokens).
///  * [onFinish] fires exactly once per utterance that plays to the end;
///    a [stop]ped utterance emits nothing.
///  * `rate` is the engine-neutral speech rate from
///    `speechRateForWpm` (lib/features/audio/speech_rate.dart): 1.0 means
///    175 words per minute. Each engine converts it to its native scale so
///    the same WPM sounds the same on every engine and platform.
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
  });

  Future<void> stop();
}

/// Optional capability: an engine that can change the speed of the
/// utterance that is ALREADY playing (no re-synthesis, no gap). The
/// narrator checks for it with `is`; engines without it get the narrator's
/// requeue-at-the-next-word path instead.
abstract interface class LiveRateSpeechEngine {
  /// Applies [rate] (same unit as [SpeechEngine.speak]) to the live
  /// utterance. Returns false when nothing is playing or the engine can't
  /// change speed in place — the caller then falls back to re-speaking.
  Future<bool> setLiveRate(double rate);
}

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
  }) {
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
/// merges both engines' event streams — the narrator filters by requestId,
/// so events from a superseded engine are ignored like any stale event.
class NarrationRouter implements SpeechEngine, LiveRateSpeechEngine {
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
  }) {
    final engine = activeEngine();
    _speakingOn = engine;
    return engine.speak(text: text, rate: rate, requestId: requestId);
  }

  @override
  Future<bool> setLiveRate(double rate) async {
    final engine = _speakingOn;
    if (engine is LiveRateSpeechEngine) {
      return (engine as LiveRateSpeechEngine).setLiveRate(rate);
    }
    return false;
  }

  @override
  Future<void> stop() async {
    // Stop the engine that actually spoke — the selection may have changed.
    await (_speakingOn ?? activeEngine()).stop();
    _speakingOn = null;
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

/// The engine the narrator speaks through: routes to the neural engine when
/// the selected voice is a READY downloaded neural voice, otherwise the
/// system engine (including while a neural voice is still downloading).
final narrationEngineProvider = Provider<SpeechEngine>((ref) {
  final system = ref.watch(systemSpeechEngineProvider);
  final neural = ref.watch(neuralSpeechEngineProvider);
  return NarrationRouter(
    engines: [system, neural],
    activeEngine: () {
      final v = ref.read(settingsProvider).narrationVoice;
      if (v.startsWith('neural:')) {
        final id = v.substring('neural:'.length);
        final store = ref.read(neuralVoiceStoreProvider.notifier);
        if (store.statusOf(id) == NeuralVoiceStatus.ready) return neural;
      }
      return system;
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
