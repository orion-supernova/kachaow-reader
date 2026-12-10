import 'dart:typed_data';

import 'package:kachaow_reader/features/audio/engines/timed_playback.dart';

/// A clip whose clock the test drives.
class FakeClip implements PlayingClip {
  FakeClip({this.streaming = false});

  final bool streaming;
  @override
  double position = 0;
  bool ended = false;
  bool disposed = false;
  bool streamEnded = false;
  double speed = 1;
  final BytesBuilder pcm = BytesBuilder();

  /// Seconds of audio available (streams) — finishes after this once ended.
  double duration = 0;

  @override
  bool get isFinished => disposed || ended;

  @override
  void setSpeed(double s) => speed = s;

  @override
  void addPcm(Uint8List bytes) => pcm.add(bytes);

  @override
  void endOfStream() => streamEnded = true;

  @override
  Future<void> dispose() async => disposed = true;
}

class FakeAudioOutput implements AudioOutput {
  final List<FakeClip> clips = [];
  final List<Uint8List> buffers = [];

  FakeClip get last => clips.last;

  @override
  Future<PlayingClip> playBuffer(
    Uint8List encoded, {
    required double speed,
  }) async {
    buffers.add(encoded);
    final c = FakeClip()..speed = speed;
    clips.add(c);
    return c;
  }

  @override
  Future<PlayingClip> openPcmStream({
    required int sampleRate,
    required double speed,
  }) async {
    final c = FakeClip(streaming: true)..speed = speed;
    clips.add(c);
    return c;
  }
}
