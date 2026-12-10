import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../../reader/speech_engine.dart';
import '../../../reader/tts_service.dart';
import '../timed_playback.dart';
import 'elevenlabs_alignment.dart';
import 'elevenlabs_auth.dart';
import 'elevenlabs_cache.dart';
import 'elevenlabs_client.dart';
import 'elevenlabs_models.dart';

/// The last cloud-voice problem narration ran into, for the voice settings
/// screen ("allowance used up — narrating with the device voice").
class ElevenLabsHealth extends ValueNotifier<ElevenLabsException?> {
  ElevenLabsHealth() : super(null);
  void report(ElevenLabsException? e) => value = e;
}

/// Cloud narration with ElevenLabs voices (Pro), through our TTS proxy.
///
/// Each utterance streams from the proxy's `/tts` (ElevenLabs
/// `stream/with-timestamps` underneath) as 24 kHz PCM into a
/// SoLoud buffer stream, so audio starts on the first chunk; the character
/// alignment that rides along is mapped to word boundaries and emitted as
/// the audio clock reaches each word. Finished sentences are cached on disk
/// (re-listening is free). Synthesis always happens at natural speed and the
/// reading rate is applied at playback, which keeps cache entries valid
/// across rates and lets the rate change mid-sentence.
///
/// Failures never leave the reader silent: the utterance is handed to
/// [fallback] (the system voice) with the same requestId, and [health]
/// records why. Errors that won't fix themselves (not Pro, voice gone,
/// service unavailable) open a circuit so later sentences go straight to
/// the fallback instead of failing one by one; an exhausted monthly
/// allowance waits for its reset date; transient ones (offline, busy)
/// retry after a pause.
class ElevenLabsSpeechEngine
    implements SpeechEngine, LiveRateControl, SpeechPrefetch {
  ElevenLabsSpeechEngine({
    required this.client,
    required this.cache,
    required this.output,
    required this.fallback,
    required this.selectedVoiceId,
    required this.modelId,
    ElevenLabsHealth? health,
    DateTime Function()? clock,
  }) : health = health ?? ElevenLabsHealth(),
       _clock = clock ?? DateTime.now;

  final ElevenLabsClient Function() client;
  final ElevenLabsAudioCache cache;
  final AudioOutput output;

  /// Speaks when ElevenLabs can't (usually the system engine).
  final SpeechEngine fallback;

  /// The selected ElevenLabs voice id (bare), or null.
  final String? Function() selectedVoiceId;
  final String Function() modelId;
  final ElevenLabsHealth health;
  final DateTime Function() _clock;

  static const _transientBackoff = Duration(seconds: 30);
  static const _maxBackoff = Duration(minutes: 10);

  final _onFinish = StreamController<int?>.broadcast();
  final _onWordBoundary = StreamController<TtsWordBoundary>.broadcast();
  final _onError = StreamController<String>.broadcast();

  @override
  Stream<int?> get onFinish => _onFinish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => _onWordBoundary.stream;
  @override
  Stream<String> get onError => _onError.stream;

  String _locale = 'en';
  int _generation = 0;
  TimedPlayback? _playback;
  StreamSubscription<ElevenLabsChunk>? _streamSub;
  Completer<bool>? _pendingStart;
  bool _onFallback = false;
  double _rate = 0.5;
  String? _previousText;

  /// Set after an error that won't fix itself; cleared by [resetCircuit]
  /// (Pro status, voice or model changed) — until then everything goes to
  /// [fallback].
  ElevenLabsException? _blockedBy;
  DateTime? _retryAfter;

  /// Clears the circuit breaker (call when Pro status, voice or model change).
  void resetCircuit() {
    _blockedBy = null;
    _retryAfter = null;
    health.report(null);
  }

  @override
  Future<void> prepare(String locale) async {
    _locale = locale;
    await fallback.prepare(locale);
  }

  bool get _circuitOpen {
    if (_blockedBy != null) return true;
    final retry = _retryAfter;
    return retry != null && _clock().isBefore(retry);
  }

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
  }) async {
    final gen = ++_generation;
    await _cancelActive();
    if (gen != _generation) return false;
    _rate = rate;

    final voiceId = selectedVoiceId();
    if (voiceId == null || _circuitOpen || !_fitsOneRequest(text)) {
      return _speakFallback(text, rate, requestId);
    }
    final model = modelId();
    final key = ElevenLabsAudioCache.keyFor(
      voiceId: voiceId,
      modelId: model,
      format: ElevenLabsClient.pcmFormat,
      text: text,
    );

    final cached = await cache.read(key);
    if (gen != _generation) return false;
    if (cached != null) {
      return _playCached(cached, text, rate, requestId, gen);
    }

    try {
      return await _stream(
        text: text,
        voiceId: voiceId,
        model: model,
        cacheKey: key,
        rate: rate,
        requestId: requestId,
        gen: gen,
      );
    } on ElevenLabsException catch (e) {
      if (gen != _generation) return false;
      _noteFailure(e);
      await _cancelActive();
      if (gen != _generation) return false;
      return _speakFallback(text, rate, requestId);
    } catch (e) {
      if (gen != _generation) return false;
      _noteFailure(const ElevenLabsException(ElevenLabsErrorKind.unknown));
      await _cancelActive();
      if (gen != _generation) return false;
      return _speakFallback(text, rate, requestId);
    }
  }

  /// A sentence longer than the proxy accepts in one request (a run-on
  /// "sentence" with no punctuation) is narrated on-device instead.
  static bool _fitsOneRequest(String text) =>
      text.length <= TtsProxyConfig.maxCharsPerRequest;

  void _noteFailure(ElevenLabsException e) {
    health.report(e);
    final now = _clock();
    switch (e.kind) {
      case ElevenLabsErrorKind.quotaExceeded:
        // Wait for the monthly reset (the proxy says when).
        final reset = e.resetsAt;
        _retryAfter = reset != null && reset.isAfter(now)
            ? reset
            : now.add(const Duration(hours: 1));
      case ElevenLabsErrorKind.rateLimited ||
          ElevenLabsErrorKind.server ||
          ElevenLabsErrorKind.offline ||
          ElevenLabsErrorKind.unknown:
        var wait = e.retryAfter ?? _transientBackoff;
        if (wait < _transientBackoff) wait = _transientBackoff;
        if (wait > _maxBackoff) wait = _maxBackoff;
        _retryAfter = now.add(wait);
      case ElevenLabsErrorKind.notPro ||
          ElevenLabsErrorKind.voiceNotFound ||
          ElevenLabsErrorKind.unavailable:
        _blockedBy = e;
    }
  }

  Future<bool> _speakFallback(String text, double rate, int? requestId) {
    _onFallback = true;
    return fallback.speak(text: text, rate: rate, requestId: requestId);
  }

  Future<bool> _playCached(
    CachedSpeech speech,
    String text,
    double rate,
    int? requestId,
    int gen,
  ) async {
    try {
      final clip = await output.playBuffer(
        wrapPcm16AsWav(speech.pcm, speech.sampleRate),
        speed: naturalSpeedForRate(rate),
      );
      if (gen != _generation) {
        unawaited(clip.dispose());
        return false;
      }
      final playback = _startPlayback(clip, text, requestId, gen);
      playback.addMarks(wordMarksFromAlignment(text, speech.alignment));
      playback.markComplete();
      _previousText = text;
      return true;
    } catch (e) {
      if (gen != _generation) return false;
      return _speakFallback(text, rate, requestId);
    }
  }

  TimedPlayback _startPlayback(
    PlayingClip clip,
    String text,
    int? requestId,
    int gen,
  ) {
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
        _playback = null;
        unawaited(clip.dispose());
        _onFinish.add(requestId);
      },
    );
    _playback = playback;
    playback.start();
    return playback;
  }

  /// Streams one utterance. Completes (true) once audio is playing; throws
  /// [ElevenLabsException] if it fails before the first audio chunk. A
  /// failure AFTER audio started re-speaks the sentence on the fallback.
  Future<bool> _stream({
    required String text,
    required String voiceId,
    required String model,
    required String cacheKey,
    required double rate,
    required int? requestId,
    required int gen,
  }) async {
    final started = Completer<bool>();
    _pendingStart = started;
    final pcm = BytesBuilder(copy: false);
    final accumulator = AlignmentAccumulator();
    var emittedMarks = 0;
    PlayingClip? clip;
    TimedPlayback? playback;
    var opening = false;
    final pending = <ElevenLabsChunk>[];

    double audioSeconds() => pcm.length / 2 / ElevenLabsClient.pcmSampleRate;

    void feed(ElevenLabsChunk chunk) {
      accumulator.add(chunk.alignment, audioSecondsBefore: audioSeconds());
      if (chunk.audio.isNotEmpty) {
        pcm.add(chunk.audio);
        clip?.addPcm(chunk.audio);
      }
      final marks = wordMarksFromAlignment(
        text,
        accumulator.alignment,
        partial: true,
      );
      if (marks.length > emittedMarks) {
        playback?.addMarks(marks.sublist(emittedMarks));
        emittedMarks = marks.length;
      }
    }

    Future<void> open() async {
      opening = true;
      final c = await output.openPcmStream(
        sampleRate: ElevenLabsClient.pcmSampleRate,
        speed: naturalSpeedForRate(_rate),
      );
      if (gen != _generation) {
        unawaited(c.dispose());
        return;
      }
      clip = c;
      // Everything received so far goes in at once.
      c.addPcm(pcm.toBytes());
      playback = _startPlayback(c, text, requestId, gen);
      final marks = wordMarksFromAlignment(
        text,
        accumulator.alignment,
        partial: true,
      );
      playback!.addMarks(marks);
      emittedMarks = marks.length;
      for (final p in pending) {
        feed(p);
      }
      pending.clear();
      if (!started.isCompleted) started.complete(true);
    }

    final done = Completer<void>();
    final stream = client().streamWithTimestamps(
      voiceId: voiceId,
      text: text,
      modelId: model,
      previousText: _previousText,
      languageCode: _locale.split(RegExp('[-_]')).first,
    );
    _streamSub = stream.listen(
      (chunk) {
        if (gen != _generation) return;
        if (clip == null && opening) {
          pending.add(chunk);
          return;
        }
        feed(chunk);
        if (clip == null && !opening && pcm.length > 0) {
          open().catchError((Object e) {
            if (!started.isCompleted) started.completeError(e);
          });
        }
      },
      onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );

    // Completion of the whole stream: finalize marks, cache, end the clip.
    unawaited(
      done.future.then(
        (_) async {
          if (gen != _generation) return;
          if (clip == null && pcm.length == 0) {
            if (!started.isCompleted) {
              started.completeError(
                const ElevenLabsException(
                  ElevenLabsErrorKind.server,
                  message: 'empty audio',
                ),
              );
            }
            return;
          }
          // Wait for the clip if it's still opening.
          if (clip == null) await started.future.catchError((_) => false);
          if (gen != _generation) return;
          final all = wordMarksFromAlignment(text, accumulator.alignment);
          if (all.length > emittedMarks) {
            playback?.addMarks(all.sublist(emittedMarks));
            emittedMarks = all.length;
          }
          clip?.endOfStream();
          playback?.markComplete();
          _previousText = text;
          health.report(null);
          _retryAfter = null;
          await cache.write(
            cacheKey,
            CachedSpeech(
              pcm: pcm.toBytes(),
              sampleRate: ElevenLabsClient.pcmSampleRate,
              alignment: accumulator.alignment,
            ),
          );
        },
        onError: (Object e) async {
          if (gen != _generation) return;
          final err = e is ElevenLabsException
              ? e
              : const ElevenLabsException(ElevenLabsErrorKind.unknown);
          if (!started.isCompleted) {
            started.completeError(err);
            return;
          }
          // Broke mid-sentence: re-speak it on the fallback so the reader
          // never stalls (the narrator ignores the partial's events).
          _noteFailure(err);
          await _cancelActive();
          if (gen != _generation) return;
          final ok = await _speakFallback(text, _rate, requestId);
          if (!ok && gen == _generation) {
            _onError.add('ElevenLabs stream failed: ${err.kind.name}');
          }
        },
      ),
    );

    return started.future;
  }

  final Set<String> _prefetching = {};

  /// Synthesizes [text] into the cache (no playback) so its [speak] starts
  /// instantly. Skipped while the circuit is open or when already cached.
  @override
  Future<void> prefetch(String text, double rate) async {
    final voiceId = selectedVoiceId();
    if (voiceId == null ||
        _circuitOpen ||
        text.trim().isEmpty ||
        !_fitsOneRequest(text)) {
      return;
    }
    final key = ElevenLabsAudioCache.keyFor(
      voiceId: voiceId,
      modelId: modelId(),
      format: ElevenLabsClient.pcmFormat,
      text: text,
    );
    if (_prefetching.contains(key) || await cache.contains(key)) return;
    _prefetching.add(key);
    try {
      final pcm = BytesBuilder(copy: false);
      final acc = AlignmentAccumulator();
      await for (final chunk in client().streamWithTimestamps(
        voiceId: voiceId,
        text: text,
        modelId: modelId(),
        previousText: _previousText,
        languageCode: _locale.split(RegExp('[-_]')).first,
      )) {
        acc.add(
          chunk.alignment,
          audioSecondsBefore: pcm.length / 2 / ElevenLabsClient.pcmSampleRate,
        );
        pcm.add(chunk.audio);
      }
      if (pcm.isNotEmpty) {
        await cache.write(
          key,
          CachedSpeech(
            pcm: pcm.toBytes(),
            sampleRate: ElevenLabsClient.pcmSampleRate,
            alignment: acc.alignment,
          ),
        );
      }
    } on ElevenLabsException catch (e) {
      // Prefetch is best effort, but a verdict that will doom the next
      // speak() too (not Pro, allowance used up) is worth knowing now: the
      // next sentence then goes straight to the device voice, gap-free.
      if (e.kind == ElevenLabsErrorKind.notPro ||
          e.kind == ElevenLabsErrorKind.quotaExceeded) {
        _noteFailure(e);
      }
    } catch (_) {
      // Best effort; speak() will report real problems.
    } finally {
      _prefetching.remove(key);
    }
  }

  @override
  Future<bool> setLiveRate(double rate) async {
    _rate = rate;
    if (_onFallback) return trySetLiveRate(fallback, rate);
    final playback = _playback;
    if (playback == null) return false;
    playback.clip.setSpeed(naturalSpeedForRate(rate));
    return true;
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _cancelActive();
  }

  Future<void> _cancelActive() async {
    // A speak still waiting for its first chunk resolves as "not spoken".
    final pendingStart = _pendingStart;
    _pendingStart = null;
    if (pendingStart != null && !pendingStart.isCompleted) {
      pendingStart.complete(false);
    }
    final sub = _streamSub;
    _streamSub = null;
    await sub?.cancel();
    final playback = _playback;
    _playback = null;
    await playback?.cancel();
    if (_onFallback) {
      _onFallback = false;
      await fallback.stop();
    }
  }

  /// Synthesizes [text] with [voiceId] and returns it as WAV bytes, for a
  /// voice that has no free preview clip. Counts against the allowance.
  Future<Uint8List?> previewSynthesizedBytes({
    required String voiceId,
    required String text,
  }) async {
    final pcm = BytesBuilder(copy: false);
    await for (final chunk in client().streamWithTimestamps(
      voiceId: voiceId,
      text: text,
      modelId: modelId(),
    )) {
      pcm.add(chunk.audio);
    }
    if (pcm.isEmpty) return null;
    return wrapPcm16AsWav(pcm.toBytes(), ElevenLabsClient.pcmSampleRate);
  }

  @visibleForTesting
  bool get isOnFallback => _onFallback;
}
