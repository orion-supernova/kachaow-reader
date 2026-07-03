import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/footnote_marker_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/header_footer_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/toc_junk_pass.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

void main() {
  RawBlock pdfLine(String text, int page, double y, {double h = 800}) =>
      RawBlock(
        text,
        kind: BlockKind.line,
        pageIndex: page,
        y: y,
        x: 50,
        width: 400,
        pageHeight: h,
        pageWidth: 500,
      );

  group('HeaderFooterPass', () {
    test('strips a running header that recurs across pages', () {
      final blocks = <RawBlock>[];
      for (var p = 0; p < 6; p++) {
        blocks.add(pdfLine('A History of Reading', p, 20)); // top band header
        blocks.add(pdfLine('Body text on page ${p + 1} goes here.', p, 400));
        blocks.add(pdfLine('${p + 1}', p, 780)); // bottom page number
      }
      final stats = CleanupStats();
      final result = const HeaderFooterPass().run(blocks, stats);

      expect(stats.headerFooterLinesStripped, 6);
      expect(stats.pageNumbersStripped, 6);
      expect(result.length, 6); // only the body lines survive
      expect(result.every((b) => b.text.startsWith('Body')), isTrue);
    });

    test('keeps genuinely distinct lines that sit near the top', () {
      // Distinct wording per page (not just a changing number) must NOT be
      // mistaken for a running header.
      const openings = [
        'Snow fell across the northern valley',
        'The merchant counted his silver coins',
        'Beyond the ridge lay an ancient forest',
        'She opened the letter with trembling hands',
        'Thunder rolled over the darkened harbor',
        'A single candle burned in the tower',
      ];
      final blocks = <RawBlock>[];
      for (var p = 0; p < 6; p++) {
        blocks.add(pdfLine('Shared footer note', p, 780));
        blocks.add(pdfLine(openings[p], p, 20));
      }
      final result = const HeaderFooterPass().run(blocks, CleanupStats());
      expect(result.where((b) => openings.contains(b.text)).length, 6);
      expect(result.any((b) => b.text == 'Shared footer note'), isFalse);
    });

    test('no-ops on blocks without coordinates', () {
      final blocks = [RawBlock('plain'), RawBlock('paragraph')];
      final result = const HeaderFooterPass().run(blocks, CleanupStats());
      expect(result.length, 2);
    });
  });

  group('TocJunkPass', () {
    test('removes dot-leader TOC lines', () {
      final stats = CleanupStats();
      final result = const TocJunkPass().run([
        RawBlock('Chapter 1 The Beginning .......... 12'),
        RawBlock('Real paragraph of prose.'),
        RawBlock('Index . . . . . . . . 245'),
      ], stats);
      expect(result.length, 1);
      expect(stats.tocLinesStripped, 2);
    });
  });

  group('FootnoteMarkerPass', () {
    String clean(String s) => const FootnoteMarkerPass()
        .run([RawBlock(s)], CleanupStats())
        .single
        .text;

    test('strips bracketed and superscript markers', () {
      expect(clean('as noted[12] before'), 'as noted before');
      expect(clean('a claim³ here'), 'a claim here');
    });

    test('strips digits glued to end punctuation', () {
      expect(clean('the end.3 Next'), 'the end. Next');
    });
  });
}
