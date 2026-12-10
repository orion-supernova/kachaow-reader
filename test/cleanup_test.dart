import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/dehyphenation_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/empty_block_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/footnote_marker_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/line_merge_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/unicode_normalize_pass.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

void main() {
  RawBlock line(String t) => RawBlock(t, kind: BlockKind.line);

  group('UnicodeNormalizePass', () {
    final pass = const UnicodeNormalizePass();
    String clean(String s) =>
        pass.run([RawBlock(s)], CleanupStats()).single.text;

    test('expands common ligatures', () {
      expect(clean('ﬁnd the ﬂame'), 'find the flame');
      expect(clean('eﬃcient'), 'efficient');
    });

    test('collapses whitespace runs', () {
      expect(clean('too    many     spaces'), 'too many spaces');
    });

    test('normalizes hyphen variants and dashes', () {
      expect(clean('en–dash minus−sign'), contains('minus-sign'));
    });

    test('preserves style span alignment after ligature expansion', () {
      // "ﬁre" (3 chars) styled bold becomes "fire" (4 chars); the span
      // must still cover the whole expanded word.
      final block = RawBlock('ﬁre', spans: const [StyleSpan(0, 3, bold: true)]);
      final result = pass.run([block], CleanupStats()).single;
      expect(result.text, 'fire');
      expect(result.rangeBold(0, 4), isTrue);
    });
  });

  group('DehyphenationPass', () {
    final freq = FrequencySet([
      'understand',
      'well',
      'known',
      'the',
      'of',
      'evident',
      'self',
    ]);
    final pass = DehyphenationPass(freq);

    test('rejoins a word split across lines', () {
      final result = pass.run([
        line('I under-'),
        line('stand this'),
      ], CleanupStats());
      expect(result.first.text, startsWith('I understand'));
    });

    test('keeps a genuine compound hyphen', () {
      // "well-known" — both halves are common words, fused form unknown.
      final result = pass.run([
        line('a well-'),
        line('known fact'),
      ], CleanupStats());
      expect(result.first.text, contains('well-known'));
    });

    test('rejoins words whose tail starts with a Turkish letter', () {
      final result = pass.run([
        line('bir ka-'),
        line('ğıt parçası'),
      ], CleanupStats());
      expect(result.first.text, startsWith('bir kağıt'));
      final result2 = pass.run([line('çalı-'), line('şıyor')], CleanupStats());
      expect(result2.first.text, 'çalışıyor');
    });

    test('counts repairs', () {
      final stats = CleanupStats();
      pass.run([line('under-'), line('stand')], stats);
      expect(stats.hyphensRepaired, 1);
    });
  });

  group('LineMergePass', () {
    final pass = const LineMergePass();

    test('merges hard-wrapped lines into a paragraph', () {
      final stats = CleanupStats();
      final result = pass.run([
        line('This is a long sentence that has been'),
        line('hard-wrapped across two physical lines.'),
      ], stats);
      expect(result.length, 1);
      expect(result.single.kind, BlockKind.paragraph);
      expect(result.single.text, contains('been hard-wrapped'));
      expect(stats.linesMerged, 1);
    });

    test('blank line forces a paragraph boundary', () {
      final result = pass.run([
        line('First paragraph.'),
        line(''),
        line('Second paragraph.'),
      ], CleanupStats());
      expect(result.length, 2);
    });

    test('one-paragraph-per-line text splits on every newline', () {
      final para = 'This paragraph was saved on a single line ' * 4;
      final result = pass.run([
        line('$para one'),
        line('$para two'),
        line('$para three'),
        line(''), // trailing newline
      ], CleanupStats());
      expect(result.length, 3);
      expect(result.last.text, endsWith('three'));
    });

    test('long lines separated by blank lines still merge normally', () {
      final para = 'A very long line of text that keeps going on ' * 4;
      final result = pass.run([
        line(para),
        line(para),
        line(''),
        line(para),
      ], CleanupStats());
      expect(result.length, 2);
    });

    test('list markers start new blocks', () {
      final result = pass.run([
        line('Intro line here'),
        line('- first bullet'),
        line('- second bullet'),
      ], CleanupStats());
      expect(result.length, 3);
    });
  });

  group('FootnoteMarkerPass', () {
    final pass = const FootnoteMarkerPass();
    String clean(String s) =>
        pass.run([RawBlock(s)], CleanupStats()).single.text;

    test('strips digits glued to a word\'s end punctuation', () {
      expect(clean('as he said.12 Then'), 'as he said. Then');
      expect(clean('the end.3'), 'the end.');
      expect(clean('çok güzel.4 Sonra'), 'çok güzel. Sonra');
    });

    test('leaves numbers with their own punctuation intact', () {
      expect(clean('It cost 1,000 dollars.'), 'It cost 1,000 dollars.');
      expect(clean('Only \$4.99 today.'), 'Only \$4.99 today.');
      expect(clean('Meet at 10:30 sharp.'), 'Meet at 10:30 sharp.');
      expect(clean('Version 2.5 shipped.'), 'Version 2.5 shipped.');
    });

    test('still strips bracketed and superscript markers', () {
      expect(clean('A claim[12] here²'), 'A claim here');
    });
  });

  group('EmptyBlockPass', () {
    test('drops letterless and empty blocks', () {
      final result = const EmptyBlockPass().run([
        RawBlock('real content'),
        RawBlock('   '),
        RawBlock('* * *'),
        RawBlock('More content.'),
      ], CleanupStats());
      expect(result.map((b) => b.text).toList(), [
        'real content',
        'More content.',
      ]);
    });
  });
}
