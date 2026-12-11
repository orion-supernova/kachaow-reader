import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../audio/engines/advanced_voices.dart';
import '../audio/engines/elevenlabs/elevenlabs_providers.dart'
    show audioOutputProvider;
import '../audio/engines/sherpa_tts_isolate.dart';
import '../audio/engines/speech_alignment.dart';
import '../audio/engines/timed_playback.dart';
import '../audio/engines/voice_tier.dart';
import 'neural_voices.dart';
import 'speech_engine.dart';
import 'tts_service.dart';

/// On-device neural speech backend: synthesizes utterances with a
/// downloaded model via sherpa-onnx and plays them through SoLoud. Serves
/// both the free Piper voices ('neural:') and the free "Advanced" models
/// ('advanced:', Kokoro / Supertonic) — one engine, one isolate, so only one
/// model is ever resident.
///
/// Synthesis runs in a long-lived background isolate this engine owns —
/// sherpa's FFI objects can't cross isolates and `generate()` blocks for
/// 0.5–2s per sentence, which would jank the UI isolate.
///
/// These models report no word timings, so word boundaries are read from
/// the audio itself ([alignSpeech]): padding silence is trimmed, pauses are
/// pinned to word boundaries, and each word is emitted as the playback
/// clock reaches it. Per the [SpeechEngine]
/// contract, a [stop]ped utterance emits nothing.
class NeuralSpeechEngine
    implements SpeechEngine, LiveRateControl, SpeechPrefetch {
  NeuralSpeechEngine({
    required this.store,
    required this.selectedVoiceId,
    this.advancedSpec,
    AudioOutput? output,
  }) : output = output ?? SoLoudAudioOutput();

  final NeuralVoiceStore store;

  /// The selected neural voice id (bare, no 'neural:' prefix), or null when
  /// the current selection isn't a neural voice.
  final String? Function() selectedVoiceId;

  /// The model spec of the selected Advanced voice when it is ready (and
  /// allowed), else null. Takes precedence over [selectedVoiceId].
  final SherpaModelSpec? Function()? advancedSpec;

  final AudioOutput output;

  final _onFinish = StreamController<int?>.broadcast();
  final _onWordBoundary = StreamController<TtsWordBoundary>.broadcast();
  final _onError = StreamController<String>.broadcast();

  @override
  Stream<int?> get onFinish => _onFinish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => _onWordBoundary.stream;
  @override
  Stream<String> get onError => _onError.stream;

  Future<SherpaTtsIsolate>? _isolateFuture;
  String? _loadedKey;
  SherpaModelSpec? _spec;
  String _locale = 'en';

  /// Set by [prepare]; when true [speak] refuses immediately (the router
  /// falls back to the system engine, but be safe regardless).
  bool _unavailable = true;

  /// Bumped by [stop] and by each new [speak]; every async continuation
  /// checks it so a displaced utterance emits nothing.
  int _generation = 0;
  int? _activeRequestId;
  TimedPlayback? _playback;

  /// The speed the playing clip was synthesized at; live rate changes play
  /// it relative to this.
  double _synthSpeed = 1;

  /// Lookahead synthesis, oldest first (see [prefetch]).
  final List<_Prefetched> _prefetched = [];

  SherpaModelSpec? _resolveSpec() {
    final advanced = advancedSpec?.call();
    if (advanced != null) return advanced;
    final voiceId = selectedVoiceId();
    final modelDir = voiceId == null ? null : store.modelDirOf(voiceId);
    if (voiceId == null || modelDir == null) return null;
    return SherpaModelSpec.vits(modelDir, voiceId);
  }

  @override
  Future<void> prepare(String locale) async {
    _locale = locale;
    try {
      final spec = _resolveSpec();
      if (spec == null) {
        _unavailable = true;
        return;
      }
      final client = await (_isolateFuture ??= SherpaTtsIsolate.spawn());
      if (_loadedKey != spec.loadKey) {
        _prefetched.clear();
        await client.load(spec);
        _loadedKey = spec.loadKey;
      }
      _spec = spec;
      _unavailable = false;
    } catch (e) {
      _unavailable = true;
      _loadedKey = null;
      _onError.add('Neural TTS prepare failed: $e');
    }
  }

  /// The language a multilingual model should speak, from the book locale.
  String? _langFor(SherpaModelSpec spec) {
    if (spec.family != SherpaFamily.supertonic) return null;
    final lang = spec.lang ?? _locale.split(RegExp('[-_]')).first.toLowerCase();
    // A book in a language the model doesn't know reads as English rather
    // than failing.
    return kSupertonic3Languages.contains(lang) ? lang : 'en';
  }

  Future<({Float32List samples, int sampleRate})> _generate(
    SherpaTtsIsolate client,
    SherpaModelSpec spec,
    String text,
    double speed,
  ) => client.generate(
    text: text,
    speed: speed,
    sid: spec.sid,
    lang: _langFor(spec),
    numSteps: spec.numSteps,
  );

  /// Synthesizes [text] ahead of time so the next [speak] of the same text
  /// starts instantly (Advanced models take a second or two per sentence).
  /// Optional; safe to call at any time — it never plays anything.
  ///
  /// The cache holds the synthesis FUTURE, so a [speak] that arrives while
  /// its sentence is still being synthesized waits for that work instead of
  /// queueing a second synthesis behind it on the (serial) isolate — that
  /// duplicate used to double the gap after every short sentence.
  @override
  Future<void> prefetch(String text, double rate) async {
    final spec = _spec;
    final isolateFuture = _isolateFuture;
    if (_unavailable || spec == null || isolateFuture == null) return;
    final speed = naturalSpeedForRate(rate);
    if (_findPrefetched(text, spec, speed) != null) return;
    final entry = _Prefetched(
      text,
      spec,
      speed,
      isolateFuture.then((client) => _synthesize(client, spec, text, speed)),
    );
    _prefetched.add(entry);
    while (_prefetched.length > _maxPrefetched) {
      _prefetched.removeAt(0);
    }
    try {
      await entry.audio;
    } catch (_) {
      _prefetched.remove(entry);
    }
  }

  static const _maxPrefetched = 3;

  _Prefetched? _findPrefetched(String text, SherpaModelSpec spec, double speed) {
    for (final p in _prefetched) {
      if (p.text == text && p.spec == spec && (p.speed - speed).abs() < 1e-6) {
        return p;
      }
    }
    return null;
  }

  /// Synthesizes and aligns: trimmed audio plus word marks read from the
  /// samples (see [alignSpeech]).
  Future<AlignedSpeech> _synthesize(
    SherpaTtsIsolate client,
    SherpaModelSpec spec,
    String text,
    double speed,
  ) async {
    final audio = await _generate(client, spec, text, speed);
    if (audio.samples.isEmpty || audio.sampleRate <= 0) {
      throw StateError('synthesis produced no audio');
    }
    return alignSpeech(text, audio.samples, audio.sampleRate);
  }

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
  }) async {
    final spec = _spec;
    if (_unavailable || spec == null) return false;
    final isolateFuture = _isolateFuture;
    if (isolateFuture == null) return false;

    // Displace whatever is speaking: it must emit nothing from here on.
    final gen = ++_generation;
    await _cancelActive();
    if (gen != _generation) return false;
    _activeRequestId = requestId;

    try {
      final speed = naturalSpeedForRate(rate);
      final pre = _findPrefetched(text, spec, speed);
      AlignedSpeech aligned;
      if (pre != null) {
        _prefetched.remove(pre);
        try {
          aligned = await pre.audio;
        } catch (_) {
          aligned = await _synthesize(await isolateFuture, spec, text, speed);
        }
      } else {
        aligned = await _synthesize(await isolateFuture, spec, text, speed);
      }
      _synthSpeed = speed;
      if (gen != _generation) return false; // stopped mid-synthesis

      final wav = encodeWavPcm16(aligned.samples, aligned.sampleRate);
      // Synthesized at the target pace: play it untouched. The pitch filter
      // a live-retimable clip needs delays the sound ~0.1 s behind the
      // clock the highlight follows and clips the sentence's last syllable.
      final clip = await output.playBuffer(wav, speed: 1, liveSpeed: false);
      if (gen != _generation) {
        unawaited(clip.dispose());
        return false;
      }
      final playback = TimedPlayback(
        clip: clip,
        onWord: (m) {
          if (gen != _generation) return;
          _onWordBoundary.add(
            TtsWordBoundary(
              start: m.start,
              end: m.end,
              text: text.substring(m.start, m.end),
              requestId: requestId,
            ),
          );
        },
        onDone: () {
          if (gen != _generation) return;
          _activeRequestId = null;
          _playback = null;
          unawaited(clip.dispose());
          _onFinish.add(requestId);
        },
      );
      _playback = playback;
      playback
        ..addMarks(aligned.marks)
        ..markComplete()
        ..start();
      return true;
    } catch (e) {
      if (gen == _generation) {
        _activeRequestId = null;
        unawaited(_cancelActive());
        _onError.add('Neural TTS speak failed: $e');
      }
      return false;
    }
  }

  @override
  Future<bool> setLiveRate(double rate) async {
    final playback = _playback;
    if (playback == null) return false;
    // Untouched clips can't be retimed without a pitch shift: report it,
    // and the narrator re-speaks the rest of the sentence at the new rate
    // from the next word boundary.
    if (!playback.clip.supportsLiveSpeed) return false;
    playback.clip.setSpeed(naturalSpeedForRate(rate) / _synthSpeed);
    return true;
  }

  @override
  Future<void> stop() async {
    _generation++; // silences in-flight synthesis and playback
    _activeRequestId = null;
    await _cancelActive();
  }

  /// The requestId currently being spoken (or synthesized), if any.
  int? get activeRequestId => _activeRequestId;

  /// Tears down playback WITHOUT emitting any event.
  Future<void> _cancelActive() async {
    final playback = _playback;
    _playback = null;
    await playback?.cancel();
  }
}

class _Prefetched {
  _Prefetched(this.text, this.spec, this.speed, this.audio) {
    // Failures surface to whoever awaits; never as an unhandled error.
    audio.ignore();
  }
  final String text;
  final SherpaModelSpec spec;
  final double speed;
  final Future<AlignedSpeech> audio;
}

final neuralSpeechEngineProvider = Provider<NeuralSpeechEngine>((ref) {
  // .notifier: the stores WITHOUT listening — watching their notifications
  // would rebuild this provider (and orphan the TTS isolate) on every
  // download-progress tick.
  final store = ref.watch(neuralVoiceStoreProvider.notifier);
  final advanced = ref.watch(advancedVoiceStoreProvider.notifier);
  return NeuralSpeechEngine(
    store: store,
    output: ref.watch(audioOutputProvider),
    selectedVoiceId: () {
      final v = ref.read(settingsProvider).narrationVoice;
      return v.startsWith('neural:') ? v.substring(7) : null;
    },
    advancedSpec: () {
      final sel = VoiceSelection.parse(
        ref.read(settingsProvider).narrationVoice,
      );
      // Advanced voices are free: no entitlement check.
      if (sel.tier != VoiceTier.advanced || sel.id == null) return null;
      return advanced.specFor(sel.id!);
    },
  );
});
