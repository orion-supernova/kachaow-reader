import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/speech_alignment.dart';
import 'package:kachaow_reader/features/audio/engines/speech_text.dart';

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
    // ~0.04 s kept before the voice, ~0.12 s after (a soft ending is
    // never clipped; the pause before the next sentence is added later).
    expect(a.duration, closeTo(1.2 + 0.04 + 0.12, 0.03));
    expect(a.marks.first.at, closeTo(0.04, 0.02));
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
    // In the trimmed clip the voice starts at ~0.04 s and resumes after
    // the pause at ~0.04 + 0.6 + 0.35 = 0.99 s.
    final my = a.marks[2];
    expect(my.at, closeTo(0.99, 0.03));
    // "there," still lights during the first voiced span, before the pause.
    expect(a.marks[1].at, lessThan(0.64));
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
    final text = List.generate(
      30,
      (i) => i % 5 == 4 ? 'w$i,' : 'w$i',
    ).join(' ');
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

  group('real voice samples', () {
    // The bundled previews are real model output (Supertonic, Kokoro,
    // Piper). Whatever the trim cuts must be inaudible: below -45 dB of
    // the clip's peak, and the kept clip must hold all of its energy.
    final files =
        [
            ...Directory('assets/voice_samples/advanced').listSync(),
            ...Directory('assets/voice_samples').listSync(),
          ].whereType<File>().where((f) => f.path.endsWith('.wav')).toList()
          ..sort((a, b) => a.path.compareTo(b.path));

    test('the samples are there', () {
      expect(
        files.where((f) => f.path.contains('supertonic3')),
        hasLength(greaterThanOrEqualTo(4)),
      );
    });

    for (final file in files) {
      final name = file.path.split('/').last;
      test('trimming never removes speech: $name', () {
        final (samples, rate) = _readWav(file);
        final a = alignSpeech(
          'one two three four five six seven eight nine ten',
          samples,
          rate,
        );
        // Locate the kept window inside the original.
        final start = _indexOf(samples, a.samples);
        expect(start, greaterThanOrEqualTo(0));
        final end = start + a.samples.length;

        double energy(int from, int to) {
          var e = 0.0;
          for (var i = from; i < to; i++) {
            e += samples[i] * samples[i];
          }
          return e;
        }

        final total = energy(0, samples.length);
        final kept = energy(start, end);
        expect(kept / total, greaterThan(0.9995), reason: name);

        // No 10 ms frame that was cut comes within 45 dB of the peak.
        final frame = rate ~/ 100;
        var peak = 0.0;
        final cutFrames = <double>[];
        for (var f = 0; f * frame < samples.length; f++) {
          final from = f * frame;
          final to = math.min(samples.length, from + frame);
          var sum = 0.0;
          for (var i = from; i < to; i++) {
            sum += samples[i] * samples[i];
          }
          final v = math.sqrt(sum / (to - from));
          peak = math.max(peak, v);
          if (to <= start || from >= end) cutFrames.add(v);
        }
        for (final v in cutFrames) {
          expect(v, lessThan(peak * 0.0056), reason: name);
        }
        // The voice ends inside the clip, with at most the kept tail of
        // air after it (less when the recording itself ends sooner).
        expect(a.speechEnd, lessThanOrEqualTo(a.duration));
        expect(a.duration - a.speechEnd, lessThanOrEqualTo(0.13));
      });
    }
  });

  group('pauses', () {
    test('a sentence, a question, a paragraph, a chapter: rising pauses', () {
      double p(
        String t, {
        bool para = false,
        bool section = false,
        bool heading = false,
      }) => trailingPauseSeconds(
        t,
        paragraphEnd: para,
        sectionEnd: section,
        isHeading: heading,
      );
      final sentence = p('Hiç iyi değil.');
      final question = p('Neden geç kaldın?');
      final ellipsis = p('Bilmiyorum…');
      final paragraph = p('Kapıyı kapattı.', para: true);
      final section = p('Son.', section: true);
      final heading = p('Birinci Bölüm', heading: true);
      expect(sentence, inInclusiveRange(0.25, 0.4));
      expect(question, greaterThan(sentence));
      expect(ellipsis, greaterThan(question));
      expect(paragraph, inInclusiveRange(0.6, 0.8));
      expect(section, greaterThan(paragraph));
      expect(heading, greaterThan(paragraph));
      // A closing quote doesn't hide the question mark.
      expect(p('“Neden?”'), question);
    });

    test('pauses shrink with speed, but less than the words do', () {
      final slow = trailingPauseSeconds(
        'A.',
        paragraphEnd: false,
        sectionEnd: false,
        isHeading: false,
      );
      final fast = trailingPauseSeconds(
        'A.',
        paragraphEnd: false,
        sectionEnd: false,
        isHeading: false,
        speed: 1.3,
      );
      expect(fast, lessThan(slow));
      expect(fast, greaterThan(slow / 1.3));
    });

    test('trailing silence extends the clip and leaves the marks alone', () {
      final samples = _clip([(0.2, false), (0.8, true), (0.4, false)]);
      final a = alignSpeech('one two', samples, _rate);
      final b = a.withTrailingSilence(0.5);
      expect(b.duration, closeTo(a.duration + 0.5, 1e-3));
      expect(b.marks, a.marks);
      expect(b.speechEnd, a.speechEnd);
      expect(b.samples.sublist(a.samples.length).every((x) => x == 0), isTrue);
    });
  });

  group('pauses between grouped sentences', () {
    // Two sentences in one clip, the model's short 0.12 s breath between.
    final samples = _clip([
      (0.1, false),
      (0.9, true),
      (0.12, false),
      (1.1, true),
      (0.2, false),
    ]);
    const text = 'Hiç iyi değil. Neden bu kadar geç kaldın?';

    test('the breath after a full stop widens to a narrator pause', () {
      final a = alignSpeech(text, samples, _rate);
      final b = withSentencePauses(a, text);
      final target = trailingPauseSeconds(
        'değil.',
        paragraphEnd: false,
        sectionEnd: false,
        isHeading: false,
      );
      // About (target - 0.12 s) of silence went in.
      expect(b.duration - a.duration, closeTo(target - 0.12, 0.03));
      // Words before the sentence end keep their time, the rest move.
      expect(b.marks[2].at, a.marks[2].at); // "değil."
      expect(b.marks[3].at - a.marks[3].at, closeTo(target - 0.12, 0.03));
      expect(b.speechEnd - a.speechEnd, closeTo(target - 0.12, 0.03));
      // The spliced gap is real silence (no click at its edges).
      final mid = ((a.marks[3].at - 0.06 + (target - 0.12) / 2) * _rate)
          .round();
      expect(b.samples[mid], 0);
      double maxStep(List<double> x) {
        var m = 0.0;
        for (var i = 1; i < x.length; i++) {
          m = math.max(m, (x[i] - x[i - 1]).abs());
        }
        return m;
      }

      // No sharper edge than the source already had.
      expect(maxStep(b.samples), lessThanOrEqualTo(maxStep(a.samples) + 1e-6));
    });

    test('an abbreviation is not a sentence end', () {
      const abbr = 'Dr. Ahmet bu kadar geç kaldı mı?';
      final a = alignSpeech(abbr, samples, _rate);
      expect(withSentencePauses(a, abbr).duration, a.duration);
      expect(endsSentence('Dr.'), isFalse);
      expect(endsSentence('değil.'), isTrue);
      expect(endsSentence('kaldın?”'), isTrue);
      expect(endsSentence('Bilmem…'), isTrue);
      expect(endsSentence('ama,'), isFalse);
    });

    test('a dot before a lowercase word is not a sentence end', () {
      const lower = 'Elma armut vb. konulara değindi.';
      final a = alignSpeech(lower, samples, _rate);
      expect(withSentencePauses(a, lower).duration, a.duration);
    });

    test('a gap that is already long enough is left alone', () {
      final long = _clip([
        (0.1, false),
        (0.9, true),
        (0.5, false),
        (1.1, true),
        (0.2, false),
      ]);
      final a = alignSpeech(text, long, _rate);
      expect(withSentencePauses(a, text).duration, a.duration);
    });
  });

  test('marks map back to the words as written', () {
    final text = normalizeForSpeech(
      '“Dr. Ahmet geldi mi?” diye sordu¹ —',
      lang: 'tr',
    );
    expect(text.spoken, 'Doktor Ahmet geldi mi? diye sordu.');
    final samples = _clip([
      (0.1, false),
      for (var i = 0; i < 6; i++) ...[(0.3, true), (0.12, false)],
    ]);
    final aligned = mapToSource(alignSpeech(text.spoken, samples, _rate), text);
    final source = '“Dr. Ahmet geldi mi?” diye sordu¹ —';
    expect(
      [for (final m in aligned.marks) source.substring(m.start, m.end)],
      ['“Dr.', 'Ahmet', 'geldi', 'mi?”', 'diye', 'sordu¹'],
    );
    for (var i = 1; i < aligned.marks.length; i++) {
      expect(aligned.marks[i].at, greaterThan(aligned.marks[i - 1].at));
    }
  });
}

/// Mono 16-bit PCM WAV → samples in [-1, 1] and the sample rate.
(Float32List, int) _readWav(File f) {
  final bytes = f.readAsBytesSync();
  final b = ByteData.sublistView(bytes);
  var offset = 12;
  var rate = 0;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = b.getUint32(offset + 4, Endian.little);
    if (id == 'fmt ') {
      rate = b.getUint32(offset + 12, Endian.little);
      expect(b.getUint16(offset + 10, Endian.little), 1, reason: 'mono');
      expect(b.getUint16(offset + 22, Endian.little), 16, reason: '16-bit');
    } else if (id == 'data') {
      final n = size ~/ 2;
      final out = Float32List(n);
      for (var i = 0; i < n; i++) {
        out[i] = b.getInt16(offset + 8 + i * 2, Endian.little) / 32768.0;
      }
      return (out, rate);
    }
    offset += 8 + size + (size.isOdd ? 1 : 0);
  }
  throw StateError('no data chunk in ${f.path}');
}

/// Where [part] (a view into [whole], as alignSpeech returns it) starts.
int _indexOf(Float32List whole, Float32List part) {
  if (part.isEmpty) return -1;
  final i = (part.offsetInBytes - whole.offsetInBytes) ~/ 4;
  if (i < 0 || i + part.length > whole.length) return -1;
  for (var k = 0; k < part.length; k += 97) {
    if (whole[i + k] != part[k]) return -1;
  }
  return i;
}
