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
///
/// Short sentences of one paragraph are joined into one utterance
/// ([UtterancePlanning]), and each request carries the utterance before it
/// as context: its text, and its request id when that synthesis happened
/// in the last two hours (request stitching), so the voice reads on in one
/// delivery instead of restarting its intonation at every sentence.
class ElevenLabsSpeechEngine
    implements
        SpeechEngine,
        LiveRateControl,
        SpeechPrefetch,
        UtterancePlanning,
        NaturalPace {
  ElevenLabsSpeechEngine({
    required this.client,
    required this.cache,
    required this.output,
    required this.fallback,
    required this.selectedVoiceId,
    required this.tier,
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

  /// The quality tier (Standard / Premium); part of the cache key.
  final StudioVoiceTier Function() tier;
  final ElevenLabsHealth health;
  final DateTime Function() _clock;

  /// Joining short sentences gives the model context and avoids clipped
  /// three-word requests (same characters, so the same credits).
  @override
  bool get groupsShortSentences => true;

  static const _transientBackoff = Duration(seconds: 30);

  /// Request ids upstream accepts for stitching are at most this old.
  static const _stitchWindow = Duration(hours: 2);
  static const _maxRememberedIds = 32;

  /// Recent request ids by voice, tier and text (insertion order = age).
  final Map<String, ({String id, DateTime at})> _requestIds = {};

  static String _idKey(String voiceId, StudioVoiceTier tier, String text) =>
      '$voiceId|${tier.id}|$text';

  void _rememberRequestId(
    String voiceId,
    StudioVoiceTier tier,
    String text,
    String id,
  ) {
    final key = _idKey(voiceId, tier, text);
    _requestIds.remove(key);
    _requestIds[key] = (id: id, at: _clock());
    while (_requestIds.length > _maxRememberedIds) {
      _requestIds.remove(_requestIds.keys.first);
    }
  }

  /// The stitching id of [context] (the utterance before), if still valid.
  List<String>? _stitchIds(
    String voiceId,
    StudioVoiceTier tier,
    String? context,
  ) {
    if (context == null || context.isEmpty) return null;
    final hit = _requestIds[_idKey(voiceId, tier, context)];
    if (hit == null || _clock().difference(hit.at) >= _stitchWindow) {
      return null;
    }
    return [hit.id];
  }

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
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    final gen = ++_generation;
    await _cancelActive();
    if (gen != _generation) return false;
    _rate = rate;
    _lastHandedText = text;

    final voiceId = selectedVoiceId();
    if (!TtsProxyConfig.enabled ||
        voiceId == null ||
        _circuitOpen ||
        !_fitsOneRequest(text)) {
      return _speakFallback(text, rate, requestId);
    }
    final model = tier();
    final key = ElevenLabsAudioCache.keyFor(
      voiceId: voiceId,
      modelId: 'tier:${model.id}',
      format: ElevenLabsClient.pcmFormat,
      text: text,
    );

    // The look-ahead may still be synthesizing this very sentence: wait for
    // it rather than pay for the same characters twice.
    final inflight = _prefetching[key];
    if (inflight != null) {
      await inflight;
      if (gen != _generation) return false;
    }
    final cached = await cache.read(key);
    if (gen != _generation) return false;
    if (cached != null) {
      return _playCached(cached, text, rate, requestId, gen);
    }
    // The look-ahead may have learned the proxy will refuse (not Pro,
    // allowance used up): go straight to the device voice.
    if (_circuitOpen) return _speakFallback(text, rate, requestId);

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
          ElevenLabsErrorKind.unavailable ||
          ElevenLabsErrorKind.deviceLimit ||
          ElevenLabsErrorKind.deviceRemoved:
        // Device limit: lasts until a device is removed (the devices screen
        // resets the circuit after a removal).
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
        wrapPcm16AsWav(
          _padTail(speech.pcm, speech.sampleRate),
          speech.sampleRate,
        ),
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
      // Clips that can change speed run through the pitch filter, which
      // holds the sound back a little: highlight words when they're heard.
      audioLag: () => clip.supportsLiveSpeed
          ? kPitchFilterLatencySeconds * naturalSpeedForRate(_rate)
          : 0,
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
    required StudioVoiceTier model,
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
      tier: model,
      previousText: _previousText,
      previousRequestIds: _stitchIds(voiceId, model, _previousText),
      languageCode: _locale.split(RegExp('[-_]')).first,
      onRequestId: (id) => _rememberRequestId(voiceId, model, text, id),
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
          final c = clip;
          if (c != null && c.supportsLiveSpeed) {
            c.addPcm(_silence(ElevenLabsClient.pcmSampleRate));
          }
          c?.endOfStream();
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

  /// Look-ahead syntheses in flight, by cache key. [speak] waits on these
  /// instead of requesting the same sentence again (the allowance is
  /// metered per character).
  final Map<String, Future<void>> _prefetching = {};

  /// Bumped by [stop] (pause, jump, voice change): look-ahead that hasn't
  /// reached the network yet is dropped, so the allowance isn't spent on
  /// sentences the listener skipped.
  int _stopEpoch = 0;

  /// The last text handed to [speak] or [prefetch]. The narrator asks for
  /// sentences in reading order, so this is the sentence BEFORE the one
  /// being prefetched: the right context for natural intonation.
  String? _lastHandedText;

  /// Synthesizes [text] into the cache (no playback) so its [speak] starts
  /// instantly. Skipped while the circuit is open or when already cached.
  @override
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    final voiceId = selectedVoiceId();
    if (!TtsProxyConfig.enabled ||
        voiceId == null ||
        _circuitOpen ||
        text.trim().isEmpty ||
        !_fitsOneRequest(text)) {
      return;
    }
    final model = tier();
    final key = ElevenLabsAudioCache.keyFor(
      voiceId: voiceId,
      modelId: 'tier:${model.id}',
      format: ElevenLabsClient.pcmFormat,
      text: text,
    );
    final context = _lastHandedText;
    _lastHandedText = text;
    final existing = _prefetching[key];
    if (existing != null) return existing;
    final epoch = _stopEpoch;
    final job = _prefetchInto(key, voiceId, model, text, context, epoch);
    _prefetching[key] = job;
    try {
      await job;
    } finally {
      if (identical(_prefetching[key], job)) _prefetching.remove(key);
    }
  }

  Future<void> _prefetchInto(
    String key,
    String voiceId,
    StudioVoiceTier model,
    String text,
    String? context,
    int epoch,
  ) async {
    try {
      if (await cache.contains(key)) return;
      // Stopped while we checked the cache: don't spend the allowance.
      if (epoch != _stopEpoch || _circuitOpen) return;
      final pcm = BytesBuilder(copy: false);
      final acc = AlignmentAccumulator();
      await for (final chunk in client().streamWithTimestamps(
        voiceId: voiceId,
        text: text,
        tier: model,
        previousText: context,
        previousRequestIds: _stitchIds(voiceId, model, context),
        languageCode: _locale.split(RegExp('[-_]')).first,
        onRequestId: (id) => _rememberRequestId(voiceId, model, text, id),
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
    }
  }

  /// [pcm] with [kPitchFilterLatencySeconds] of silence appended: the pitch
  /// filter on a live-speed clip would otherwise swallow the last syllable.
  static Uint8List _padTail(Uint8List pcm, int sampleRate) {
    final pad = _silence(sampleRate);
    return (BytesBuilder(copy: false)
          ..add(pcm)
          ..add(pad))
        .toBytes();
  }

  static Uint8List _silence(int sampleRate) =>
      Uint8List((kPitchFilterLatencySeconds * sampleRate).round() * 2);

  @override
  Future<bool> setLiveRate(double rate) async {
    _rate = rate;
    if (_onFallback) return trySetLiveRate(fallback, rate);
    final playback = _playback;
    if (playback == null || !playback.clip.supportsLiveSpeed) return false;
    playback.clip.setSpeed(naturalSpeedForRate(rate));
    return true;
  }

  @override
  Future<void> stop() async {
    _generation++;
    _stopEpoch++;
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
    StudioVoiceTier? tier,
  }) async {
    final pcm = BytesBuilder(copy: false);
    await for (final chunk in client().streamWithTimestamps(
      voiceId: voiceId,
      text: text,
      tier: tier ?? this.tier(),
    )) {
      pcm.add(chunk.audio);
    }
    if (pcm.isEmpty) return null;
    return wrapPcm16AsWav(pcm.toBytes(), ElevenLabsClient.pcmSampleRate);
  }

  /// Studio audio is synthesized at natural speed and played at
  /// `naturalSpeedForRate(rate)`, which is 1.0× at the narrator's rate 0.5:
  /// 175 words a minute.
  @override
  double get naturalWpm => 175;

  @visibleForTesting
  bool get isOnFallback => _onFallback;
}
