import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/drop_cap_pass.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

void main() {
  final dictionary = FrequencySet([
    'the', 'it', 'was', 'in', 'once', 'and', 'small', 'dog', 'as', 'he',
    'when', 'if', 'on', 'at', 'an', 'saw', 'him', 'quick', 'brown',
  ]);
  final pass = DropCapPass(dictionary);

  List<String> texts(List<RawBlock> blocks, [CleanupStats? stats]) => [
    for (final b in pass.run(blocks, stats ?? CleanupStats())) b.text,
  ];

  RawBlock line(String t, {double? fs, double y = 100}) => RawBlock(
    t,
    kind: BlockKind.line,
    fontSize: fs,
    pageIndex: fs == null ? null : 0,
    y: fs == null ? null : y,
    x: fs == null ? null : 50,
    width: fs == null ? null : 300,
  );

  group('size evidence (PDF/OCR lines)', () {
    test('a 4× initial merges into the next line', () {
      final stats = CleanupStats();
      final out = pass.run([
        line('T', fs: 44),
        line('he quick brown fox', fs: 11),
      ], stats);
      expect(out.single.text, 'The quick brown fox');
      expect(out.single.fontSize, 11, reason: 'keeps the body metadata');
      expect(stats.dropCapsRepaired, 1);
    });

    test('a one-letter-word cap keeps its space ("A" + "small")', () {
      expect(texts([line('A', fs: 33), line('small dog ran', fs: 11)]), [
        'A small dog ran',
      ]);
      expect(texts([line('A', fs: 33), line('s he said', fs: 11)]), [
        'As he said',
      ]);
    });

    test('an opening quote travels with the cap', () {
      expect(texts([line('“W', fs: 40), line('hen? Never.”', fs: 11)]), [
        '“When? Never.”',
      ]);
    });

    test('a same-size lone letter is never a drop cap', () {
      expect(texts([line('A', fs: 11), line('small dog ran', fs: 11)]), [
        'A',
        'small dog ran',
      ]);
    });
  });

  group('text evidence (any extractor)', () {
    test('lone capital + lower-case fragment', () {
      expect(texts([RawBlock('T'), RawBlock('he house stood alone.')]), [
        'The house stood alone.',
      ]);
    });

    test('A/I/O consult the dictionary', () {
      expect(texts([RawBlock('I'), RawBlock('t was late.')]), ['It was late.']);
      expect(texts([RawBlock('O'), RawBlock('nce upon a time')]), [
        'Once upon a time',
      ]);
      // "small" is a word and "asmall" is not: the pronoun/article stays.
      expect(texts([RawBlock('A'), RawBlock('small dog barked.')]), [
        'A',
        'small dog barked.',
      ]);
    });

    test('blank TXT lines between cap and text are skipped', () {
      expect(
        texts([
          RawBlock('W', kind: BlockKind.line),
          RawBlock('', kind: BlockKind.line),
          RawBlock('hen it rained', kind: BlockKind.line),
        ]),
        ['When it rained'],
      );
    });

    test('a heading is never the continuation', () {
      expect(
        texts([
          RawBlock('T'),
          RawBlock('he End', kind: BlockKind.heading),
        ]),
        ['T', 'he End'],
      );
    });

    test('in-paragraph split "T he" joins only into a real word', () {
      expect(texts([RawBlock('T he quick brown fox.')]), [
        'The quick brown fox.',
      ]);
      expect(texts([RawBlock('Q and A followed.')]), ['Q and A followed.']);
      expect(texts([RawBlock('A small dog.')]), ['A small dog.']);
    });
  });

  group('small-caps lead-in', () {
    test('caps run after a drop cap is lower-cased, names kept', () {
      final out = texts([
        line('T', fs: 40),
        line('HE DAY MARGARET LEFT was cold and grey.', fs: 11),
        line('Nobody had seen Margaret since the spring.', fs: 11),
      ]);
      expect(out.first, 'The day Margaret left was cold and grey.');
    });

    test('"I" stays a capital inside the lead-in', () {
      final out = texts([
        line('W', fs: 40),
        line('HEN I SAW him he smiled.', fs: 11),
      ]);
      expect(out.single, 'When I saw him he smiled.');
    });

    test('an all-caps block is left alone (no lower-case after it)', () {
      final out = texts([line('T', fs: 40), line('HE END', fs: 11)]);
      expect(out.single, 'THE END');
    });
  });

  test('paragraph sources (EPUB/HTML blocks) merge the same way', () {
    final out = texts([
      RawBlock('Chapter 1', kind: BlockKind.heading, level: 1),
      RawBlock('I'),
      RawBlock('n the beginning the river was quiet.'),
    ]);
    expect(out, ['Chapter 1', 'In the beginning the river was quiet.']);
  });
}
