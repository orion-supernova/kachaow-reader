import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../providers.dart';
import '../audio/speech_rate.dart';
import 'neural_voices.dart';
import 'speech_engine.dart';
import 'tts_service.dart';

/// On-device neural speech backend: synthesizes utterances with a downloaded
/// Piper (VITS) voice via sherpa-onnx and plays them through SoLoud.
///
/// Synthesis runs in a long-lived background isolate this engine owns —
/// sherpa's FFI objects can't cross isolates and `generate()` blocks for
/// 0.5–2s per sentence, which would jank the UI isolate.
///
/// Piper reports no word timings, so word boundaries are ESTIMATED: the
/// audio duration is distributed across the words proportionally to their
/// length and emitted from timers. Per the [SpeechEngine] contract, a
/// [stop]ped utterance emits nothing — all timers echo a generation token
/// and go silent once displaced.
///
/// Speed changes mid-sentence ([setLiveRate]) retime the playing audio in
/// place — SoLoud play speed plus a pitch-compensating shift filter, so the
/// voice doesn't chipmunk — and reschedule the remaining word boundaries.
/// The next sentence is synthesized at the new speed natively.
class NeuralSpeechEngine implements SpeechEngine, LiveRateSpeechEngine {
  NeuralSpeechEngine({required this.store, required this.selectedVoiceId});

  final NeuralVoiceStore store;

  /// The selected neural voice id (bare, no 'neural:' prefix), or null when
  /// the current selection isn't a neural voice.
  final String? Function() selectedVoiceId;

  final _onFinish = StreamController<int?>.broadcast();
  final _onWordBoundary = StreamController<TtsWordBoundary>.broadcast();
  final _onError = StreamController<String>.broadcast();

  @override
  Stream<int?> get onFinish => _onFinish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => _onWordBoundary.stream;
  @override
  Stream<String> get onError => _onError.stream;

  Future<_TtsIsolateClient>? _isolateFuture;
  String? _loadedModelDir;

  /// Set by [prepare]; when true [speak] refuses immediately (the router
  /// falls back to the system engine, but be safe regardless).
  bool _unavailable = true;

  /// Bumped by [stop] and by each new [speak]; every async continuation and
  /// timer checks it so a displaced utterance emits nothing.
  int _generation = 0;
  int? _activeRequestId;

  final List<Timer> _timers = [];
  SoundHandle? _handle;
  AudioSource? _source;
  int _sourceCounter = 0;

  /// The live utterance's timeline, for retiming on a speed change: cue
  /// times are in SOURCE milliseconds (position in the synthesized audio).
  List<_Cue> _cues = const [];
  int _cueGen = -1;

  /// Speed the live audio was synthesized at, and the relative play speed
  /// applied on top of it (1.0 until a live change).
  double _synthSpeed = 1.0;
  double _playSpeed = 1.0;

  /// Source position (ms) at the last retime and the wall clock since.
  double _anchorSourceMs = 0;
  final Stopwatch _sinceAnchor = Stopwatch();
  bool _pitchFilterReady = false;

  @override
  Future<void> prepare(String locale) async {
    try {
      final voiceId = selectedVoiceId();
      final modelDir = voiceId == null ? null : store.modelDirOf(voiceId);
      if (voiceId == null || modelDir == null) {
        _unavailable = true;
        return;
      }
      final client = await (_isolateFuture ??= _TtsIsolateClient.spawn());
      if (_loadedModelDir != modelDir) {
        await client.load(
          modelPath: '$modelDir/$voiceId.onnx',
          tokensPath: '$modelDir/tokens.txt',
          dataDir: '$modelDir/espeak-ng-data',
        );
        _loadedModelDir = modelDir;
      }
      _unavailable = false;
    } catch (e) {
      _unavailable = true;
      _loadedModelDir = null;
      _onError.add('Neural TTS prepare failed: $e');
    }
  }

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
  }) async {
    if (_unavailable || _loadedModelDir == null) return false;
    final isolateFuture = _isolateFuture;
    if (isolateFuture == null) return false;

    // Displace whatever is speaking: it must emit nothing from here on.
    final gen = ++_generation;
    await _cancelActive();
    if (gen != _generation) return false;
    _activeRequestId = requestId;

    try {
      final client = await isolateFuture;
      // Engine-neutral rate → piper speed, calibrated so a WPM setting
      // sounds the same as on the system voices (speech_rate.dart).
      final speed = neuralSpeed(rate);
      final audio = await client.generate(text: text, speed: speed);
      if (gen != _generation) return false; // stopped mid-synthesis
      if (audio.samples.isEmpty || audio.sampleRate <= 0) {
        throw StateError('synthesis produced no audio');
      }

      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) {
        await soloud.init();
      }
      if (gen != _generation) return false;

      final wav = _encodeWavPcm16(audio.samples, audio.sampleRate);
      // Unique name per utterance: loadMem keys sources by name, and the
      // previous utterance's source may still be disposing.
      final source = await soloud.loadMem(
        'kachow_neural_${_sourceCounter++}.wav',
        wav,
      );
      if (gen != _generation) {
        unawaited(soloud.disposeSource(source));
        return false;
      }
      _source = source;
      // The pitch filter must be attached before play; it idles dry
      // (wet 0) until a live speed change needs it.
      _pitchFilterReady = _attachPitchFilter(source);
      final handle = soloud.play(source);
      _handle = handle;
      if (_pitchFilterReady) _setPitchWet(handle, 0);

      final durationMs =
          (audio.samples.length / audio.sampleRate * 1000).round();
      _synthSpeed = speed;
      _playSpeed = 1.0;
      _cues = _buildCues(
        text: text,
        durationMs: durationMs,
        requestId: requestId,
        gen: gen,
      );
      _cueGen = gen;
      _anchorSourceMs = 0;
      _sinceAnchor
        ..reset()
        ..start();
      _scheduleCues(fromSourceMs: 0, playSpeed: 1.0, gen: gen);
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
  Future<void> stop() async {
    _generation++; // silences in-flight synthesis and all timers
    _activeRequestId = null;
    await _cancelActive();
  }

  /// The requestId currently being spoken (or synthesized), if any.
  int? get activeRequestId => _activeRequestId;

  /// Cancels timers and tears down playback WITHOUT emitting any event.
  Future<void> _cancelActive() async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _cues = const [];
    _sinceAnchor.stop();
    await _releasePlayback();
  }

  Future<void> _releasePlayback() async {
    final handle = _handle;
    final source = _source;
    _handle = null;
    _source = null;
    try {
      if (handle != null && SoLoud.instance.isInitialized) {
        await SoLoud.instance.stop(handle);
      }
    } catch (_) {}
    try {
      if (source != null && SoLoud.instance.isInitialized) {
        await SoLoud.instance.disposeSource(source);
      }
    } catch (_) {}
  }

  /// Estimated word boundaries: [durationMs] split across the words
  /// proportionally to `word.length + 1`, followed by the finish cue.
  List<_Cue> _buildCues({
    required String text,
    required int durationMs,
    required int? requestId,
    required int gen,
  }) {
    final cues = <_Cue>[];
    final words = RegExp(r'\S+').allMatches(text).toList();
    var totalWeight = 0;
    for (final w in words) {
      totalWeight += (w.end - w.start) + 1;
    }
    var accumulated = 0;
    for (final word in words) {
      final startMs = durationMs * accumulated / totalWeight;
      accumulated += (word.end - word.start) + 1;
      cues.add(_Cue(startMs, () {
        if (gen != _generation) return;
        _onWordBoundary.add(TtsWordBoundary(
          start: word.start,
          end: word.end,
          text: text.substring(word.start, word.end),
          requestId: requestId,
        ));
      }));
    }
    cues.add(_Cue(durationMs.toDouble(), () {
      if (gen != _generation) return;
      _activeRequestId = null;
      _cues = const [];
      unawaited(_releasePlayback());
      _onFinish.add(requestId);
    }));
    return cues;
  }

  /// (Re)arms timers for every cue after [fromSourceMs], at [playSpeed]
  /// source-ms per wall-ms. A cue at the very start fires synchronously.
  void _scheduleCues({
    required double fromSourceMs,
    required double playSpeed,
    required int gen,
  }) {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    for (final cue in _cues) {
      if (cue.sourceMs < fromSourceMs) continue;
      final wallMs = (cue.sourceMs - fromSourceMs) / playSpeed;
      if (wallMs <= 0 && fromSourceMs == 0) {
        cue.fire();
      } else {
        _timers.add(Timer(Duration(milliseconds: wallMs.round()), cue.fire));
      }
    }
  }

  @override
  Future<bool> setLiveRate(double rate) async {
    final handle = _handle;
    final gen = _generation;
    if (handle == null || _cueGen != gen || _cues.isEmpty) return false;
    final soloud = SoLoud.instance;
    // Without the pitch filter a speed change would chipmunk the voice;
    // let the narrator re-queue instead.
    if (!soloud.isInitialized || !_pitchFilterReady) return false;
    final playSpeed = (neuralSpeed(rate) / _synthSpeed).clamp(0.5, 2.0);
    if ((playSpeed - _playSpeed).abs() < 1e-3) return true;
    // Where the audio is now, in source time.
    final positionMs =
        _anchorSourceMs + _sinceAnchor.elapsedMilliseconds * _playSpeed;
    try {
      soloud.setRelativePlaySpeed(handle, playSpeed);
      _setPitchWet(handle, (playSpeed - 1.0).abs() < 1e-3 ? 0 : 1);
      _source?.filters.pitchShiftFilter.shift(soundHandle: handle).value =
          1.0 / playSpeed;
    } catch (_) {
      return false; // the narrator re-queues instead
    }
    _playSpeed = playSpeed;
    _anchorSourceMs = positionMs;
    _sinceAnchor
      ..reset()
      ..start();
    _scheduleCues(fromSourceMs: positionMs, playSpeed: playSpeed, gen: gen);
    return true;
  }

  bool _attachPitchFilter(AudioSource source) {
    try {
      final filter = source.filters.pitchShiftFilter;
      if (!filter.isActive) filter.activate();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _setPitchWet(SoundHandle handle, double wet) {
    try {
      _source?.filters.pitchShiftFilter.wet(soundHandle: handle).value = wet;
    } catch (_) {}
  }

  /// Wraps float samples [-1, 1] at [sampleRate] into a 16-bit PCM mono
  /// WAV container (SoLoud decodes it straight from memory).
  static Uint8List _encodeWavPcm16(Float32List samples, int sampleRate) {
    final dataLength = samples.length * 2;
    final buffer = ByteData(44 + dataLength);
    var offset = 0;

    void writeString(String s) {
      for (final c in s.codeUnits) {
        buffer.setUint8(offset++, c);
      }
    }

    void writeU32(int v) {
      buffer.setUint32(offset, v, Endian.little);
      offset += 4;
    }

    void writeU16(int v) {
      buffer.setUint16(offset, v, Endian.little);
      offset += 2;
    }

    writeString('RIFF');
    writeU32(36 + dataLength);
    writeString('WAVE');
    writeString('fmt ');
    writeU32(16); // PCM chunk size
    writeU16(1); // PCM
    writeU16(1); // mono
    writeU32(sampleRate);
    writeU32(sampleRate * 2); // byte rate
    writeU16(2); // block align
    writeU16(16); // bits per sample
    writeString('data');
    writeU32(dataLength);

    for (final sample in samples) {
      final clamped = sample.clamp(-1.0, 1.0);
      buffer.setInt16(offset, (clamped * 32767).round(), Endian.little);
      offset += 2;
    }
    return buffer.buffer.asUint8List();
  }
}

/// One timed event on an utterance's timeline (source milliseconds).
class _Cue {
  _Cue(this.sourceMs, this.fire);
  final double sourceMs;
  final void Function() fire;
}

/// Handle to the long-lived synthesis isolate. sherpa-onnx FFI objects can't
/// cross isolates, so the model lives its whole life on the other side and
/// only text/paths go in and Float32List samples come out.
class _TtsIsolateClient {
  _TtsIsolateClient._(this._commands);

  final SendPort _commands;

  static Future<_TtsIsolateClient> spawn() async {
    final ready = ReceivePort();
    await Isolate.spawn(
      _ttsIsolateMain,
      ready.sendPort,
      debugName: 'neural-tts',
    );
    final commands = await ready.first as SendPort;
    return _TtsIsolateClient._(commands);
  }

  Future<Map<String, Object?>> _request(Map<String, Object?> message) async {
    final reply = ReceivePort();
    _commands.send({...message, 'reply': reply.sendPort});
    final raw = await reply.first as Map<Object?, Object?>;
    final response = raw.cast<String, Object?>();
    if (response['ok'] != true) {
      throw StateError('neural tts isolate: ${response['error']}');
    }
    return response;
  }

  /// Loads (or swaps to) the model at the given paths; cached on the isolate
  /// side, so re-loading the same model is a no-op there.
  Future<void> load({
    required String modelPath,
    required String tokensPath,
    required String dataDir,
  }) {
    return _request({
      'cmd': 'load',
      'model': modelPath,
      'tokens': tokensPath,
      'dataDir': dataDir,
    });
  }

  Future<({Float32List samples, int sampleRate})> generate({
    required String text,
    required double speed,
  }) async {
    final response =
        await _request({'cmd': 'generate', 'text': text, 'speed': speed});
    return (
      samples: response['samples'] as Float32List,
      sampleRate: response['sampleRate'] as int,
    );
  }

  void dispose() {
    _commands.send({'cmd': 'dispose'});
  }
}

/// Entry point of the synthesis isolate. Protocol: maps with a 'cmd' key
/// ('load' | 'generate' | 'dispose') and a 'reply' SendPort; replies are
/// {'ok': true, ...} or {'ok': false, 'error': String}.
void _ttsIsolateMain(SendPort ready) {
  final port = ReceivePort();
  ready.send(port.sendPort);

  var bindingsReady = false;
  sherpa.OfflineTts? tts;
  String? loadedModelPath;

  port.listen((Object? message) {
    final msg = (message as Map<Object?, Object?>).cast<String, Object?>();
    final reply = msg['reply'] as SendPort?;
    try {
      switch (msg['cmd']) {
        case 'load':
          if (!bindingsReady) {
            sherpa.initBindings();
            bindingsReady = true;
          }
          final modelPath = msg['model'] as String;
          if (loadedModelPath != modelPath) {
            tts?.free();
            tts = null;
            loadedModelPath = null;
            tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
              model: sherpa.OfflineTtsModelConfig(
                vits: sherpa.OfflineTtsVitsModelConfig(
                  model: modelPath,
                  tokens: msg['tokens'] as String,
                  dataDir: msg['dataDir'] as String,
                ),
                numThreads: 2,
                debug: false,
              ),
            ));
            loadedModelPath = modelPath;
          }
          reply?.send({'ok': true});
        case 'generate':
          final engine = tts;
          if (engine == null) {
            throw StateError('generate before load');
          }
          final audio = engine.generate(
            text: msg['text'] as String,
            sid: 0,
            speed: msg['speed'] as double,
          );
          reply?.send({
            'ok': true,
            'samples': audio.samples,
            'sampleRate': audio.sampleRate,
          });
        case 'dispose':
          tts?.free();
          tts = null;
          loadedModelPath = null;
          port.close();
          reply?.send({'ok': true});
        default:
          throw StateError('unknown command ${msg['cmd']}');
      }
    } catch (e) {
      reply?.send({'ok': false, 'error': '$e'});
    }
  });
}

final neuralSpeechEngineProvider = Provider<NeuralSpeechEngine>((ref) =>
    NeuralSpeechEngine(
      // .notifier: the store WITHOUT listening — watching its notifications
      // would rebuild this provider (and orphan the TTS isolate) on every
      // download-progress tick.
      store: ref.watch(neuralVoiceStoreProvider.notifier),
      selectedVoiceId: () {
        final v = ref.read(settingsProvider).narrationVoice;
        return v.startsWith('neural:') ? v.substring(7) : null;
      },
    ));
