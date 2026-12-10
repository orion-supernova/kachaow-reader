import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_alignment.dart';
import 'package:kachaow_reader/features/audio/engines/timed_playback.dart';

/// Builds an alignment where character i starts at i * [step] seconds.
CharAlignment _align(String text, {double step = 0.1, double offset = 0}) =>
    CharAlignment(
      characters: [for (final c in text.split('')) c],
      starts: [for (var i = 0; i < text.length; i++) offset + i * step],
      ends: [for (var i = 0; i < text.length; i++) offset + (i + 1) * step],
    );

void main() {
  group('wordMarksFromAlignment', () {
    test('maps each word to its first character time', () {
      const text = 'Hello big world';
      final marks = wordMarksFromAlignment(text, _align(text));
      expect(marks, [
        const WordMark(start: 0, end: 5, at: 0),
        const WordMark(start: 6, end: 9, at: 0.6000000000000001),
        const WordMark(start: 10, end: 15, at: 1.0),
      ]);
    });

    test('offsets are UTF-16 offsets into the request text (Turkish)', () {
      const text = 'Şu kitabı oku';
      final marks = wordMarksFromAlignment(text, _align(text));
      expect(marks.map((m) => text.substring(m.start, m.end)), [
        'Şu',
        'kitabı',
        'oku',
      ]);
    });

    test('tolerates normalised quotes and dropped whitespace', () {
      const text = 'He said “go”  now';
      // Service normalised quotes and collapsed the double space.
      const aligned = 'He said "go" now';
      final marks = wordMarksFromAlignment(text, _align(aligned));
      expect(marks.length, 4);
      expect(text.substring(marks.last.start, marks.last.end), 'now');
      expect(marks.last.at, greaterThan(marks[2].at));
    });

    test('times are monotonic even if the service reports otherwise', () {
      const text = 'a b c';
      final a = CharAlignment(
        characters: text.split(''),
        starts: const [0.5, 0.6, 0.2, 0.7, 0.9],
        ends: const [0.6, 0.7, 0.3, 0.8, 1.0],
      );
      final marks = wordMarksFromAlignment(text, a);
      for (var i = 1; i < marks.length; i++) {
        expect(marks[i].at, greaterThanOrEqualTo(marks[i - 1].at));
      }
    });

    test('partial alignment only yields words already aligned', () {
      const text = 'one two three';
      final partial = _align('one tw');
      final marks = wordMarksFromAlignment(text, partial, partial: true);
      expect(marks.map((m) => text.substring(m.start, m.end)), ['one', 'two']);
      final none = wordMarksFromAlignment(
        text,
        CharAlignment.empty,
        partial: true,
      );
      expect(none, isEmpty);
    });

    test('an empty alignment still yields every word (at 0) when final', () {
      final marks = wordMarksFromAlignment('x y', CharAlignment.empty);
      expect(marks.length, 2);
    });
  });

  group('AlignmentAccumulator', () {
    test('absolute chunk times are kept as is', () {
      final acc = AlignmentAccumulator()
        ..add(_align('ab'), audioSecondsBefore: 0)
        ..add(_align('cd', offset: 0.2), audioSecondsBefore: 0.2);
      expect(acc.alignment.starts, [0, 0.1, 0.2, 0.30000000000000004]);
    });

    test('chunk-relative times are shifted by the audio before them', () {
      final acc = AlignmentAccumulator()
        ..add(_align('ab'), audioSecondsBefore: 0)
        ..add(_align('cd'), audioSecondsBefore: 0.25);
      expect(acc.alignment.starts.sublist(2), [0.25, 0.35]);
    });
  });

  test('CharAlignment JSON round trip and tolerance', () {
    final a = CharAlignment.fromJson({
      'characters': ['h', 'i'],
      'character_start_times_seconds': [0, 0.1],
      'character_end_times_seconds': [0.1], // short array
    });
    expect(a.length, 1);
    final b = CharAlignment.fromJson(_align('hi').toJson());
    expect(b.characters, ['h', 'i']);
    expect(CharAlignment.fromJson(null).isEmpty, isTrue);
  });

  test('estimateWordMarks spreads duration by word length', () {
    final marks = estimateWordMarks('aa bbbb', 1.0);
    expect(marks.first.at, 0);
    expect(marks.last.at, closeTo(3 / 8, 1e-9));
  });
}
