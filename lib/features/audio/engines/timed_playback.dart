import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

/// One word of an utterance and when it starts in the audio, in seconds of
/// SOURCE time (the audio's own timeline, independent of playback speed).
@immutable
class WordMark {
  const WordMark({required this.start, required this.end, required this.at});

  /// Character offsets of the word in the utterance text.
  final int start;
  final int end;

  /// When the word starts, in seconds from the start of the audio.
  final double at;

  @override
  bool operator ==(Object other) =>
      other is WordMark &&
      other.start == start &&
      other.end == end &&
      (other.at - at).abs() < 1e-6;

  @override
  int get hashCode => Object.hash(start, end, (at * 1000).round());

  @override
  String toString() => 'WordMark($start-$end @${at.toStringAsFixed(3)}s)';
}

/// Estimated word marks for engines that report no timings (Piper, Kokoro):
/// [durationSeconds] is spread across the words proportionally to
/// `word.length + 1`. The first word starts at 0.
List<WordMark> estimateWordMarks(String text, double durationSeconds) {
  final words = RegExp(r'\S+').allMatches(text).toList();
  if (words.isEmpty) return const [];
  var totalWeight = 0;
  for (final w in words) {
    totalWeight += (w.end - w.start) + 1;
  }
  final marks = <WordMark>[];
  var accumulated = 0;
  for (final w in words) {
    marks.add(
      WordMark(
        start: w.start,
        end: w.end,
        at: durationSeconds * accumulated / totalWeight,
      ),
    );
    accumulated += (w.end - w.start) + 1;
  }
  return marks;
}

/// A clip that is playing (or buffering) on an [AudioOutput].
abstract class PlayingClip {
  /// Current position in SOURCE seconds.
  double get position;

  /// True once the clip has played to its end (or was torn down).
  bool get isFinished;

  /// Changes the playback speed while playing, keeping the pitch. A no-op
  /// on a clip opened without live speed (see [supportsLiveSpeed]).
  void setSpeed(double speed);

  /// Whether [setSpeed] can retime this clip. Clips opened without it skip
  /// the pitch-correction filter, which delays the audio by ~0.1 s and cuts
  /// the clip's tail.
  bool get supportsLiveSpeed;

  /// Appends 16-bit PCM to a streaming clip (no-op for a complete clip).
  void addPcm(Uint8List bytes);

  /// Marks a streaming clip complete: it finishes after the last sample.
  void endOfStream();

  /// Stops playback and frees the clip. Idempotent.
  Future<void> dispose();
}

/// How far the pitch-shift filter (on clips with live speed) holds the
/// sound behind the clip's reported position, in seconds at speed 1.
/// Measured on device at about 0.1 s; the filter also swallows about this
/// much of a clip's tail unless the clip is padded with silence.
const kPitchFilterLatencySeconds = 0.1;

/// Where engines send audio. The production implementation is SoLoud; tests
/// substitute a fake with a controllable clock.
abstract class AudioOutput {
  /// Plays a complete WAV/MP3 buffer. With [liveSpeed] false (and [speed]
  /// 1) the clip plays untouched — no pitch filter, no added latency — and
  /// can't be retimed later.
  Future<PlayingClip> playBuffer(
    Uint8List encoded, {
    required double speed,
    bool liveSpeed = true,
  });

  /// Opens a streaming clip of mono s16le PCM at [sampleRate]. Audio starts
  /// as soon as enough is buffered; feed it with [PlayingClip.addPcm].
  Future<PlayingClip> openPcmStream({
    required int sampleRate,
    required double speed,
  });
}

/// SoLoud-backed [AudioOutput]. Speed changes use SoLoud's relative play
/// speed with a pitch-shift filter compensating, so a faster rate doesn't
/// turn the narrator into a chipmunk.
class SoLoudAudioOutput implements AudioOutput {
  SoLoudAudioOutput();

  int _counter = 0;

  Future<SoLoud> _engine() async {
    final soloud = SoLoud.instance;
    if (!soloud.isInitialized) await soloud.init();
    return soloud;
  }

  @override
  Future<PlayingClip> playBuffer(
    Uint8List encoded, {
    required double speed,
    bool liveSpeed = true,
  }) async {
    final soloud = await _engine();
    // Unique name per clip: loadMem keys sources by name, and the previous
    // clip's source may still be disposing.
    final source = await soloud.loadMem('kachow_clip_${_counter++}', encoded);
    return _SoLoudClip.start(
      soloud,
      source,
      speed,
      pitchFilter: liveSpeed || (speed - 1).abs() > 1e-3,
    );
  }

  @override
  Future<PlayingClip> openPcmStream({
    required int sampleRate,
    required double speed,
  }) async {
    final soloud = await _engine();
    final source = soloud.setBufferStream(
      sampleRate: sampleRate,
      channels: Channels.mono,
      format: BufferType.s16le,
      // Start after a short cushion; network hiccups re-buffer instead of
      // ending the clip early.
      bufferingTimeNeeds: 0.6,
    );
    return _SoLoudClip.start(soloud, source, speed, streaming: true);
  }
}

class _SoLoudClip implements PlayingClip {
  _SoLoudClip._(
    this._soloud,
    this._source,
    this._handle,
    this._streaming,
    this._filtered,
  );

  static Future<_SoLoudClip> start(
    SoLoud soloud,
    AudioSource source,
    double speed, {
    bool streaming = false,
    bool pitchFilter = true,
  }) async {
    var filtered = false;
    if (pitchFilter) {
      try {
        source.filters.pitchShiftFilter.activate();
        filtered = true;
      } catch (_) {
        // Pitch compensation is a nicety; play without it if unavailable.
      }
    }
    final handle = soloud.play(source, paused: true);
    final clip = _SoLoudClip._(soloud, source, handle, streaming, filtered);
    clip.setSpeed(speed);
    soloud.setPause(handle, false);
    return clip;
  }

  final SoLoud _soloud;
  final AudioSource _source;
  final SoundHandle _handle;
  final bool _streaming;
  final bool _filtered;
  bool _disposed = false;

  @override
  bool get supportsLiveSpeed => _filtered;
  int? _oddByte;

  @override
  double get position {
    if (_disposed || !_soloud.isInitialized) return 0;
    try {
      return _soloud.getPosition(_handle).inMicroseconds / 1e6;
    } catch (_) {
      return 0;
    }
  }

  @override
  bool get isFinished {
    if (_disposed || !_soloud.isInitialized) return true;
    try {
      return !_soloud.getIsValidVoiceHandle(_handle);
    } catch (_) {
      return true;
    }
  }

  @override
  void setSpeed(double speed) {
    // Without the pitch filter a speed change would shift the pitch.
    if (!_filtered || _disposed || !_soloud.isInitialized) return;
    final s = speed.clamp(0.5, 2.5).toDouble();
    try {
      _soloud.setRelativePlaySpeed(_handle, s);
      // Relative speed resamples (pitch rises with speed); shift it back.
      _source.filters.pitchShiftFilter.shift(soundHandle: _handle).value =
          (1 / s).clamp(0.0, 3.0).toDouble();
    } catch (_) {}
  }

  @override
  void addPcm(Uint8List bytes) {
    if (!_streaming || _disposed || bytes.isEmpty) return;
    // SoLoud wants whole 16-bit samples; carry a split sample over.
    var data = bytes;
    final odd = _oddByte;
    if (odd != null) {
      data = Uint8List(bytes.length + 1)
        ..[0] = odd
        ..setRange(1, bytes.length + 1, bytes);
      _oddByte = null;
    }
    if (data.length.isOdd) {
      _oddByte = data.last;
      data = Uint8List.sublistView(data, 0, data.length - 1);
    }
    if (data.isEmpty) return;
    try {
      _soloud.addAudioDataStream(_source, data);
    } catch (_) {}
  }

  @override
  void endOfStream() {
    if (!_streaming || _disposed) return;
    try {
      _soloud.setDataIsEnded(_source);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (!_soloud.isInitialized) return;
    try {
      await _soloud.stop(_handle);
    } catch (_) {}
    try {
      await _soloud.disposeSource(_source);
    } catch (_) {}
  }
}

/// Drives one utterance's playback: polls the clip's position, emits each
/// word as playback reaches it, and reports the end. Polling the real audio
/// clock (rather than wall-clock timers) keeps highlighting in sync through
/// live speed changes and network re-buffering.
class TimedPlayback {
  TimedPlayback({
    required this.clip,
    required this.onWord,
    required this.onDone,
    this.pollInterval = const Duration(milliseconds: 40),
    this.audioLag,
  });

  final PlayingClip clip;
  final void Function(WordMark mark) onWord;
  final VoidCallback onDone;
  final Duration pollInterval;

  /// How far the audible sound trails [PlayingClip.position], in SOURCE
  /// seconds (e.g. the pitch filter's latency times the playback speed).
  /// Words are emitted when they are heard, not when the clock passes them.
  final double Function()? audioLag;

  final List<WordMark> _marks = [];
  int _next = 0;
  bool _complete = false;
  bool _done = false;
  Timer? _timer;

  /// Adds marks (in source time). Streaming engines add them as alignment
  /// chunks arrive; marks must be added in order.
  void addMarks(Iterable<WordMark> marks) {
    _marks.addAll(marks);
    _tick();
  }

  /// No more marks/audio will be added: the clip ending now ends playback.
  void markComplete() {
    _complete = true;
    _tick();
  }

  void start() {
    _timer ??= Timer.periodic(pollInterval, (_) => _tick());
    _tick();
  }

  bool get isDone => _done;

  void _tick() {
    if (_done || _timer == null) return;
    final finished = clip.isFinished;
    final pos = finished
        ? double.infinity
        : clip.position - (audioLag?.call() ?? 0);
    while (_next < _marks.length && _marks[_next].at <= pos + 0.02) {
      final mark = _marks[_next++];
      onWord(mark);
      if (_done) return;
    }
    if (finished && _complete) {
      _finish();
      onDone();
    }
  }

  void _finish() {
    _done = true;
    _timer?.cancel();
    _timer = null;
  }

  /// Stops polling WITHOUT reporting anything (the stopped-utterance rule).
  Future<void> cancel() async {
    _finish();
    await clip.dispose();
  }
}

/// Wraps float samples [-1, 1] at [sampleRate] into a 16-bit PCM mono WAV.
Uint8List encodeWavPcm16(Float32List samples, int sampleRate) {
  final pcm = Uint8List(samples.length * 2);
  final view = ByteData.sublistView(pcm);
  for (var i = 0; i < samples.length; i++) {
    final clamped = samples[i].clamp(-1.0, 1.0);
    view.setInt16(i * 2, (clamped * 32767).round(), Endian.little);
  }
  return wrapPcm16AsWav(pcm, sampleRate);
}

/// Wraps raw mono s16le [pcm] at [sampleRate] in a WAV header.
Uint8List wrapPcm16AsWav(Uint8List pcm, int sampleRate) {
  final out = Uint8List(44 + pcm.length);
  final b = ByteData.sublistView(out);
  void str(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      out[at + i] = s.codeUnitAt(i);
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + pcm.length, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // PCM chunk size
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, sampleRate, Endian.little);
  b.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  b.setUint16(32, 2, Endian.little); // block align
  b.setUint16(34, 16, Endian.little); // bits per sample
  str(36, 'data');
  b.setUint32(40, pcm.length, Endian.little);
  out.setRange(44, out.length, pcm);
  return out;
}
