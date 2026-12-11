import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/speech_alignment.dart';

const _rate = 16000;

/// Builds a clip from segments of (seconds, voiced?).
Float32List _clip(List<(double, bool)> segments) {
  final out = <double>[];
  var t = 0;
  for (final (sec, voiced) in segments) {
    final n = (sec * _rate).round();
    for (var i = 0; i < n; i++, t++) {
      out.add(voiced ? 0.4 * math.sin(2 * math.pi * 220 * t / _rate) : 0.0);
    }
  }
  return Float32List.fromList(out);
}

void main() {
  test('trims padding and starts the first word when the voice starts', () {
    // Supertonic-like: 0.3 s lead-in, 1.2 s of speech, 0.5 s tail.
    final samples = _clip([(0.3, false), (1.2, true), (0.5, false)]);
    final a = alignSpeech('one two three', samples, _rate);
    // ~0.03 s kept before the voice, ~0.06 s after.
    expect(a.duration, closeTo(1.2 + 0.03 + 0.06, 0.03));
    expect(a.marks.first.at, closeTo(0.03, 0.02));
    // Words spread over the voiced span only, not the silent tail.
    expect(a.marks.last.at, lessThan(1.2));
  });

  test('a pause after a comma holds the highlight until sound resumes', () {
    // "Hello there, my friend." — voice 0.6 s, pause 0.35 s, voice 0.6 s.
    final samples = _clip([
      (0.2, false),
      (0.6, true),
      (0.35, false),
      (0.6, true),
      (0.3, false),
    ]);
    final a = alignSpeech('Hello there, my friend.', samples, _rate);
    expect(a.marks, hasLength(4));
    // In the trimmed clip the voice starts at ~0.03 s and resumes after
    // the pause at ~0.03 + 0.6 + 0.35 = 0.98 s.
    final my = a.marks[2];
    expect(my.at, closeTo(0.98, 0.03));
    // "there," still lights during the first voiced span, before the pause.
    expect(a.marks[1].at, lessThan(0.63));
  });

  test('a pause is pinned to punctuation over a slightly closer boundary', () {
    // Lengths bias the proportional boundary, but the full stop wins.
    final samples = _clip([
      (0.1, false),
      (0.5, true),
      (0.4, false),
      (0.9, true),
      (0.1, false),
    ]);
    final a = alignSpeech('Go now. Everything else waits here', samples, _rate);
    final everything = a.marks[2];
    expect(everything.at, closeTo(0.03 + 0.5 + 0.4, 0.03));
  });

  test('marks are monotonic and inside the clip', () {
    final rnd = math.Random(7);
    final segs = <(double, bool)>[(0.25, false)];
    for (var i = 0; i < 12; i++) {
      segs.add((0.15 + rnd.nextDouble() * 0.5, true));
      segs.add((0.05 + rnd.nextDouble() * 0.3, false));
    }
    final samples = _clip(segs);
    final text = List.generate(30, (i) => i % 5 == 4 ? 'w$i,' : 'w$i').join(' ');
    final a = alignSpeech(text, samples, _rate);
    expect(a.marks, hasLength(30));
    for (var i = 1; i < a.marks.length; i++) {
      expect(a.marks[i].at, greaterThanOrEqualTo(a.marks[i - 1].at));
    }
    expect(a.marks.last.at, lessThanOrEqualTo(a.duration));
  });

  test('silence and empty input fall back without throwing', () {
    final silent = Float32List(_rate);
    final a = alignSpeech('a b', silent, _rate);
    expect(a.marks, hasLength(2));
    expect(alignSpeech('', silent, _rate).marks, isEmpty);
    expect(alignSpeech('x', Float32List(0), _rate).marks, hasLength(1));
  });
}
