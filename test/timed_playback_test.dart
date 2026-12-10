import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/timed_playback.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';

import 'support/fake_audio_output.dart';

void main() {
  Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 30));

  test('emits words as the clip clock passes them, then finishes', () async {
    final clip = FakeClip();
    final words = <int>[];
    var done = 0;
    final p =
        TimedPlayback(
            clip: clip,
            onWord: (m) => words.add(m.start),
            onDone: () => done++,
            pollInterval: const Duration(milliseconds: 5),
          )
          ..addMarks(const [
            WordMark(start: 0, end: 1, at: 0),
            WordMark(start: 2, end: 3, at: 0.5),
            WordMark(start: 4, end: 5, at: 1.0),
          ])
          ..start();
    await pump();
    expect(words, [0]);
    clip.position = 0.6;
    await pump();
    expect(words, [0, 2]);
    clip.ended = true;
    await pump();
    expect(done, 0, reason: 'not complete until marked');
    p.markComplete();
    await pump();
    expect(words, [0, 2, 4], reason: 'remaining words flush at the end');
    expect(done, 1);
  });

  test('cancel is silent and frees the clip', () async {
    final clip = FakeClip();
    var events = 0;
    final p =
        TimedPlayback(
            clip: clip,
            onWord: (_) => events++,
            onDone: () => events++,
            pollInterval: const Duration(milliseconds: 5),
          )
          ..addMarks(const [WordMark(start: 0, end: 1, at: 0.2)])
          ..markComplete()
          ..start();
    await p.cancel();
    clip.ended = false;
    clip.position = 5;
    await pump();
    expect(events, 0);
    expect(clip.disposed, isTrue);
  });

  test('rate convention: 0.5 is natural speed', () {
    expect(naturalSpeedForRate(0.5), 1.0);
    expect(naturalSpeedForRate(250 / 350), closeTo(1.43, 0.01));
    expect(naturalSpeedForRate(0.05), 0.5);
    expect(naturalSpeedForRate(3), 2.5);
  });

  test('WAV wrapping writes a valid 16-bit mono header', () {
    final wav = encodeWavPcm16(Float32List.fromList([0, 1, -1]), 24000);
    final b = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(b.getUint32(24, Endian.little), 24000);
    expect(b.getUint32(40, Endian.little), 6);
    expect(b.getInt16(46, Endian.little), 32767);
    expect(b.getInt16(48, Endian.little), -32767);
  });
}
