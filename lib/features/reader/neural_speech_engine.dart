import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../providers.dart';
import '../audio/engines/advanced_voices.dart';
import '../audio/engines/elevenlabs/elevenlabs_providers.dart'
    show audioOutputProvider;
import '../audio/engines/sherpa_tts_isolate.dart';
import '../audio/engines/timed_playback.dart';
import '../audio/engines/voice_tier.dart';
import 'neural_voices.dart';
import 'speech_engine.dart';
import 'tts_service.dart';

/// On-device neural speech backend: synthesizes utterances with a
/// downloaded model via sherpa-onnx and plays them through SoLoud. Serves
/// both the free Piper voices ('neural:') and the Pro "Advanced" models
/// ('advanced:', Kokoro / Supertonic) — one engine, one isolate, so only one
/// model is ever resident.
///
/// Synthesis runs in a long-lived background isolate this engine owns —
/// sherpa's FFI objects can't cross isolates and `generate()` blocks for
/// 0.5–2s per sentence, which would jank the UI isolate.
///
/// These models report no word timings, so word boundaries are ESTIMATED:
/// the audio duration is distributed across the words proportionally to
/// their length and emitted as the playback clock reaches each one (so a
/// live rate change keeps the highlight in sync). Per the [SpeechEngine]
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

  /// One-sentence lookahead (see [prefetch]).
  _Prefetched? _prefetched;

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
        _prefetched = null;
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
  @override
  Future<void> prefetch(String text, double rate) async {
    final spec = _spec;
    final isolateFuture = _isolateFuture;
    if (_unavailable || spec == null || isolateFuture == null) return;
    final speed = naturalSpeedForRate(rate);
    final pending = _Prefetched(text, spec, speed);
    _prefetched = pending;
    try {
      final client = await isolateFuture;
      pending.audio = await _generate(client, spec, text, speed);
    } catch (_) {
      if (identical(_prefetched, pending)) _prefetched = null;
    }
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
      final client = await isolateFuture;
      final speed = naturalSpeedForRate(rate);
      ({Float32List samples, int sampleRate})? audio;
      final pre = _prefetched;
      if (pre != null && pre.text == text && pre.spec == spec) {
        _prefetched = null;
        audio = pre.audio;
        if (audio == null) {
          // Still synthesizing: generate again rather than wait on a
          // future we don't hold (rare; keeps this path simple).
          audio = await _generate(client, spec, text, speed);
          _synthSpeed = speed;
        } else {
          _synthSpeed = pre.speed;
        }
      } else {
        audio = await _generate(client, spec, text, speed);
        _synthSpeed = speed;
      }
      if (gen != _generation) return false; // stopped mid-synthesis
      if (audio.samples.isEmpty || audio.sampleRate <= 0) {
        throw StateError('synthesis produced no audio');
      }

      final wav = encodeWavPcm16(audio.samples, audio.sampleRate);
      final clip = await output.playBuffer(wav, speed: speed / _synthSpeed);
      if (gen != _generation) {
        unawaited(clip.dispose());
        return false;
      }
      final duration = audio.samples.length / audio.sampleRate;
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
        ..addMarks(estimateWordMarks(text, duration))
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
  _Prefetched(this.text, this.spec, this.speed);
  final String text;
  final SherpaModelSpec spec;
  final double speed;
  ({Float32List samples, int sampleRate})? audio;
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
      if (sel.tier != VoiceTier.advanced || sel.id == null) return null;
      if (!tierAllowed(
        VoiceTier.advanced,
        isPro: ref.read(proStatusProvider),
      )) {
        return null;
      }
      return advanced.specFor(sel.id!);
    },
  );
});
