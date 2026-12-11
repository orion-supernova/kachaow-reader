import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers.dart';
import '../audio/engines/advanced_voices.dart';
import '../audio/speech_rate.dart' show kNeuralNaturalWpm;
import '../audio/engines/elevenlabs/elevenlabs_providers.dart'
    show audioOutputProvider;
import '../audio/engines/sherpa_tts_isolate.dart';
import '../audio/engines/speech_alignment.dart';
import '../audio/engines/speech_text.dart';
import '../audio/engines/timed_playback.dart';
import '../audio/engines/voice_pace.dart';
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
///
/// To sound read rather than recited:
///  * the text is normalized for the ear first ([normalizeForSpeech]) —
///    quotes, dialogue dashes, footnote marks, abbreviations — with the
///    highlight still mapped to the words as written;
///  * the pace never exceeds what the model can say cleanly
///    ([voicePaceFor]);
///  * after each utterance a pause fitting what follows is played (a
///    sentence, a paragraph, a chapter — [trailingPauseSeconds]);
///  * short sentences reach it grouped ([UtterancePlanning]).
class NeuralSpeechEngine
    implements
        SpeechEngine,
        LiveRateControl,
        SpeechPrefetch,
        UtterancePlanning,
        NaturalPace {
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
        for (final p in List.of(_prefetched)) {
          _drop(p);
        }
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

  @override
  bool get groupsShortSentences => true;

  /// The model's natural pace in the book's language ([VoicePace]); the
  /// Piper default before a voice resolves.
  @override
  double get naturalWpm {
    final spec = _spec ?? _resolveSpec();
    if (spec == null) return kNeuralNaturalWpm;
    return voicePaceFor(spec.family, _voiceLang(spec)).naturalWpm;
  }

  /// The language the voice reads in.
  String _voiceLang(SherpaModelSpec spec) => voiceLanguage(spec, _locale);

  double _speedFor(SherpaModelSpec spec, double rate) =>
      voicePaceFor(spec.family, _voiceLang(spec)).speedForRate(rate);

  /// The language a multilingual model should speak, from the book locale.
  String? _langFor(SherpaModelSpec spec) =>
      spec.family == SherpaFamily.supertonic
      ? supertonicLanguage(spec, _locale)
      : null;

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
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    final spec = _spec;
    if (_unavailable || spec == null || _isolateFuture == null) return;
    final speed = _speedFor(spec, rate);
    final kind = _kindFor(breakAfter);
    if (_findPrefetched(text, spec, speed, kind) != null) return;
    final entry = _Prefetched(
      text,
      spec,
      speed,
      kind,
      _schedule(text, spec, speed, kind),
    );
    _prefetched.add(entry);
    while (_prefetched.length > _maxPrefetched) {
      _drop(_prefetched.first);
    }
    try {
      await entry.job.future;
    } catch (_) {
      _prefetched.remove(entry);
    }
  }

  static const _maxPrefetched = 3;

  _Prefetched? _findPrefetched(
    String text,
    SherpaModelSpec spec,
    double speed,
    SpeechTextKind kind,
  ) {
    for (final p in _prefetched) {
      if (p.text == text &&
          p.spec == spec &&
          p.kind == kind &&
          (p.speed - speed).abs() < 1e-6) {
        return p;
      }
    }
    return null;
  }

  static SpeechTextKind _kindFor(SpeechBreak b) =>
      b == SpeechBreak.heading ? SpeechTextKind.heading : SpeechTextKind.prose;

  /// Synthesis jobs waiting for the isolate. The isolate runs one job at a
  /// time and can't drop one it has been sent, so jobs wait HERE and are
  /// sent one by one: stale lookahead can still be dropped, and the
  /// sentence about to play jumps the queue.
  final List<_SynthJob> _queue = [];
  _SynthJob? _running;

  _SynthJob _schedule(
    String text,
    SherpaModelSpec spec,
    double speed,
    SpeechTextKind kind, {
    bool urgent = false,
  }) {
    final job = _SynthJob(text, spec, speed, kind);
    urgent ? _queue.insert(0, job) : _queue.add(job);
    _pump();
    return job;
  }

  void _promote(_SynthJob job) {
    if (_queue.remove(job)) _queue.insert(0, job);
  }

  /// Forgets a lookahead entry; if its job hasn't reached the isolate yet,
  /// it never will.
  void _drop(_Prefetched entry) {
    _prefetched.remove(entry);
    if (_queue.remove(entry.job)) {
      entry.job.completer.completeError(StateError('prefetch dropped'));
    }
  }

  Future<void> _pump() async {
    if (_running != null || _queue.isEmpty) return;
    final job = _running = _queue.removeAt(0);
    try {
      final client = await _isolateFuture!;
      job.completer.complete(
        await _synthesize(client, job.spec, job.text, job.speed, job.kind),
      );
    } catch (e, st) {
      job.completer.completeError(e, st);
    } finally {
      _running = null;
      unawaited(_pump());
    }
  }

  /// Normalizes, synthesizes and aligns: trimmed audio plus word marks
  /// read from the samples (see [alignSpeech]), in [text]'s offsets.
  Future<AlignedSpeech> _synthesize(
    SherpaTtsIsolate client,
    SherpaModelSpec spec,
    String text,
    double speed,
    SpeechTextKind kind,
  ) async {
    final normalized = normalizeForSpeech(
      text,
      lang: _voiceLang(spec),
      kind: kind,
    );
    final audio = await _generate(client, spec, normalized.spoken, speed);
    if (audio.samples.isEmpty || audio.sampleRate <= 0) {
      throw StateError('synthesis produced no audio');
    }
    final aligned = mapToSource(
      alignSpeech(normalized.spoken, audio.samples, audio.sampleRate),
      normalized,
    );
    // Grouped sentences: a narrator's pause between them, not the model's
    // quick breath.
    return withSentencePauses(aligned, text, speed: speed);
  }

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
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
      final speed = _speedFor(spec, rate);
      final kind = _kindFor(breakAfter);
      final pre = _findPrefetched(text, spec, speed, kind);
      // Lookahead made for another speed or model is useless now: drop what
      // hasn't started so it doesn't hold this sentence up (a speed change
      // otherwise waited behind 2-3 stale syntheses).
      for (final p in List.of(_prefetched)) {
        if (!identical(p, pre) && (p.spec != spec || p.speed != speed)) {
          _drop(p);
        }
      }
      AlignedSpeech aligned;
      if (pre != null) {
        _prefetched.remove(pre);
        _promote(pre.job);
        try {
          aligned = await pre.job.future;
        } catch (_) {
          aligned = await _schedule(
            text,
            spec,
            speed,
            kind,
            urgent: true,
          ).future;
        }
      } else {
        aligned = await _schedule(text, spec, speed, kind, urgent: true).future;
      }
      _synthSpeed = speed;
      if (gen != _generation) return false; // stopped mid-synthesis

      // The breath before the next utterance: the narrator moves on when
      // the clip ends, so the pause is simply part of the clip.
      final withPause = aligned.withTrailingSilence(
        trailingPauseSeconds(
          text,
          paragraphEnd: breakAfter == SpeechBreak.paragraph,
          sectionEnd: breakAfter == SpeechBreak.section,
          isHeading: breakAfter == SpeechBreak.heading,
          speed: speed,
        ),
      );
      final wav = encodeWavPcm16(withPause.samples, withPause.sampleRate);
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
        ..addMarks([
          ...aligned.marks,
          // End of voice: tells the narrator only the pause is left.
          WordMark(start: text.length, end: text.length, at: aligned.speechEnd),
        ])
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
    final spec = _spec;
    if (spec == null) return false;
    playback.clip.setSpeed(_speedFor(spec, rate) / _synthSpeed);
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
  _Prefetched(this.text, this.spec, this.speed, this.kind, this.job);
  final String text;
  final SherpaModelSpec spec;
  final double speed;
  final SpeechTextKind kind;
  final _SynthJob job;
}

class _SynthJob {
  _SynthJob(this.text, this.spec, this.speed, this.kind) {
    // Failures surface to whoever awaits; never as an unhandled error.
    completer.future.ignore();
  }
  final String text;
  final SherpaModelSpec spec;
  final double speed;
  final SpeechTextKind kind;
  final completer = Completer<AlignedSpeech>();
  Future<AlignedSpeech> get future => completer.future;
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
