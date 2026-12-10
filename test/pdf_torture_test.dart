import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_engines.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_import.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_layout.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf_extractor.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'support/torture_pdf.dart';

/// End-to-end torture layouts: synthetic PDFs with text drawn at exact
/// positions, run through extract → cleanup → tokenize, asserting the
/// exact paragraphs (text, heading level, quote/centred/break flags).
void main() {
  const river =
      'The river ran dark and fast under the old stone bridge, and nobody in '
      'the village could remember a spring when the water had risen so high '
      'or so quickly as it did that year.';
  const bank =
      'She walked down to the bank each morning to look at the water, and '
      'each morning it was higher than the day before, brown and loud and '
      'full of branches torn from the hills.';
  const night =
      'At night the sound of it came in through the shutters and filled the '
      'house, and the children lay awake listening to the stones roll along '
      'the bottom of the river like distant thunder.';

  Future<List<Para>> run(TorturePdf pdf) async =>
      paragraphsOf((await ingestTorture(await pdf.save())).tokens);

  group('drop caps', () {
    test('a three-line drop cap rejoins its word', () async {
      final pdf = TorturePdf();
      final page = pdf.page();
      page.centered('Chapter One', 80, size: 20, bold: true);
      page.text('T', 50, 140, size: 44);
      var y = page.paragraph(
        river.substring(1),
        50,
        142,
        320,
        besideLines: 3,
        besideOffset: 34,
      );
      page.paragraph(bank, 50, y, 320, indent: 15);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        'H1 [c] Chapter One',
        river,
        bank,
      ]);
    });

    test('small-caps lead-in after a drop cap is lower-cased', () async {
      final pdf = TorturePdf();
      final page = pdf.page();
      page.text('T', 50, 100, size: 40);
      // "HE THAMES RAN" in small caps (capitals at a smaller size), then
      // the rest of the line in the body font. "Thames" is a name (it is
      // capitalised mid-sentence later), so it keeps its capital.
      page.text('HE THAMES RAN', 82, 102, size: 8.5);
      final w = page.measure('HE THAMES RAN', size: 8.5);
      page.text('dark and fast under the old bridge,', 82 + w + 3, 102);
      page.text('and nobody in the village could remember', 82, 116.3);
      page.text('a spring when the Thames had risen so high or so quickly as', 50, 130.6);
      page.text('it did that year, when Mary Lowell drowned.', 50, 144.9);
      final paras = await run(pdf);
      expect(
        paras.single.text,
        'The Thames ran dark and fast under the old bridge, and nobody in the '
        'village could remember a spring when the Thames had risen so high or '
        'so quickly as it did that year, when Mary Lowell drowned.',
      );
    });
  });

  group('reading order', () {
    test('two columns under a spanning title read column by column', () async {
      final pdf = TorturePdf();
      final page = pdf.page(size: const Size(595, 842));
      page.centered('Floods of the Northern Valley', 50, size: 18, bold: true);
      // Left column x 40–285, right column x 310–555 (25 pt gutter). The
      // second paragraph breaks mid-sentence at the bottom of the left
      // column and continues at the top of the right one.
      final y = page.paragraph('$river $bank', 40, 100, 245);
      final carry = '$night $river';
      final lines = page.wrap(carry, 245, indent: 12);
      page.lines(lines.sublist(0, 4), 40, y, xs: [52, 40, 40, 40], leading: 14.3);
      page.lines(lines.sublist(4), 310, 100, leading: 14.3);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        'H1 [c] Floods of the Northern Valley',
        '$river $bank',
        carry,
      ]);
    });

    test('three columns', () async {
      final pdf = TorturePdf();
      final page = pdf.page(size: const Size(842, 595));
      page.paragraph(river, 40, 60, 235);
      page.paragraph(bank, 303, 60, 235, indent: 10);
      page.paragraph(night, 566, 60, 235, indent: 10);
      final paras = await run(pdf);
      expect(paras.map((p) => p.text), [river, bank, night]);
    });

    test('a paragraph continues across a page with a footnote', () async {
      final pdf = TorturePdf();
      final p1 = pdf.page();
      // Fill the page so the paragraph runs into the next one.
      var y = p1.paragraph('$river $bank', 50, 60, 320);
      y = p1.paragraph('$night $river', 50, y, 320, indent: 15);
      final carry = '$bank And so the long wet spring went on.';
      // Last lines of page 1 belong to a paragraph that continues.
      y = p1.paragraph(carry.substring(0, 120), 50, y, 320, indent: 15);
      p1.text('1 The bridge was rebuilt in 1911.', 50, 540, size: 8);
      final p2 = pdf.page();
      p2.paragraph(carry.substring(121), 50, 60, 320);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        '$river $bank',
        '$night $river',
        carry,
        '[q] 1 The bridge was rebuilt in 1911.',
      ]);
    });
  });

  group('asides', () {
    test('margin notes, captions, rotated spine text and pull quotes', () async {
      final pdf = TorturePdf();
      final page = pdf.page(size: const Size(500, 700));
      final lines = page.wrap('$river $bank $night', 300);
      page.lines(lines, 100, 60, leading: 14.3);
      // A note in the outer margin, level with the second line.
      page.text('Spring 1909', 12, 74, size: 7);
      // Spine text running up the right edge.
      page.rotated('THE VALLEY CHRONICLE', 485, 600, -90, size: 9);
      // A figure caption below the text block.
      page.text('Figure 2. The bridge after the flood.', 100, 400, size: 9);
      // A pull quote repeating a sentence from the page, in large type.
      page.lines(
        ['each morning it was higher', 'than the day before'],
        140,
        470,
        size: 16,
        italic: true,
      );
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        '$river $bank $night',
        '[q] Spring 1909',
        '[q] Figure 2. The bridge after the flood.',
      ]);
    });
  });

  group('headings', () {
    test('size clusters, chapter labels with titles, running heads', () async {
      final pdf = TorturePdf();
      // Title page.
      final title = pdf.page();
      title.centered('THE FLOOD', 200, size: 30, bold: true);
      title.centered('A Novel', 250, size: 14);
      for (var c = 1; c <= 2; c++) {
        final open = pdf.page();
        open.centered('PART ${c == 1 ? 'ONE' : 'TWO'}', 60, size: 22, bold: true);
        open.centered('CHAPTER ${c == 1 ? 'XII' : 'XIII'}', 120, size: 16, bold: true);
        open.centered(c == 1 ? 'The Return' : 'The Water Falls', 145, size: 16);
        var y = open.paragraph(river, 50, 200, 320, indent: 15);
        // A short sentence alone on a line inside body text is NOT a
        // heading.
        y = open.paragraph('It rained.', 50, y, 320, indent: 15);
        open.paragraph(bank, 50, y, 320, indent: 15);
        open.centered('${c * 2}', 560, size: 9);
        for (var k = 0; k < 4; k++) {
          final p = pdf.page();
          // Alternating running heads: book title / chapter title.
          p.centered(k.isEven ? 'The Return' : 'THE FLOOD', 25, size: 8);
          final y2 = p.paragraph(night, 50, 60, 320, indent: 15);
          p.text('1.2 Notes on the bridge', 50, y2 + 20, size: 13, bold: true);
          p.paragraph(river, 50, y2 + 45, 320, indent: 15);
          p.centered('${c * 2 + k + 1}', 560, size: 9);
        }
      }
      final result = await ingestTorture(await pdf.save());
      final heads = paragraphsOf(result.tokens).where((p) => p.isHeading);
      expect(heads.map((p) => p.toString()), [
        'H1 [c] THE FLOOD',
        // Between the repeated chapter (2) and section (3) sizes.
        'H3 [c] A Novel',
        'H1 [c] PART ONE',
        'H2 [c] CHAPTER XII\nThe Return',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
        'H1 [c] PART TWO',
        'H2 [c] CHAPTER XIII\nThe Water Falls',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
        'H3 1.2 Notes on the bridge',
      ]);
      final all = paragraphsOf(result.tokens).map((p) => p.text).toList();
      expect(all, contains('It rained.'));
      // Both alternating running heads, on all eight body pages.
      expect(result.quality.headerFooterLinesStripped, 8);
      expect(result.quality.pageNumbersStripped, 10);
    });

    test('bookmarks win: outline entries become headings at their depth', () async {
      final pdf = TorturePdf();
      final p1 = pdf.page();
      p1.text('Before We Begin', 50, 60, size: 12, bold: true);
      p1.paragraph(river, 50, 90, 320, indent: 15);
      final p2 = pdf.page();
      p2.text('Where the Water Went', 50, 60, size: 12, bold: true);
      p2.paragraph(bank, 50, 90, 320, indent: 15);
      p2.text('Down by the Mill', 50, 200, size: 11, bold: true);
      p2.paragraph(night, 50, 225, 320, indent: 15);
      final b1 = pdf.doc.bookmarks.add('Before We Begin');
      b1.destination = PdfDestination(p1.page, Offset.zero);
      final b2 = pdf.doc.bookmarks.add('Where the Water Went');
      b2.destination = PdfDestination(p2.page, Offset.zero);
      final b3 = b2.add('Down by the Mill');
      b3.destination = PdfDestination(p2.page, const Offset(0, 200));
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        'H1 Before We Begin',
        river,
        'H1 Where the Water Went',
        bank,
        'H2 Down by the Mill',
        night,
      ]);
    });
  });

  group('text hygiene', () {
    test('letter spacing, kerning splits, superscripts, hyphenation', () async {
      final pdf = TorturePdf();
      final page = pdf.page();
      page.centered('C H A P T E R   O N E', 60, size: 14);
      // A word drawn in two glyph runs that touch (kerning split).
      page.text('The water was', 50, 120);
      // (measureString ignores trailing spaces.)
      final w1 = page.measure('The water was x') - page.measure('x');
      page.text('under', 50 + w1, 120);
      final w2 = page.measure('under');
      page.text('stood to be rising, and', 50 + w1 + w2, 120);
      // Raised small footnote digit glued to a word.
      final w3 = page.measure('everyone in the village knew it');
      page.text('everyone in the village knew it', 50, 134.3);
      page.text('3', 50 + w3 + 0.5, 131, size: 6);
      page.text('. They waited for the river to fall, but it rose', 50 + w3 + 4, 134.3);
      page.text('again and again until the whole valley was under-', 50, 148.6);
      page.text('water and the people had to leave their homes.', 50, 162.9);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        'H1 [c] CHAPTER ONE',
        'The water was understood to be rising, and everyone in the village '
            'knew it. They waited for the river to fall, but it rose again and '
            'again until the whole valley was underwater and the people had to '
            'leave their homes.',
      ]);
    });

    test('Turkish dehyphenation and ligatures with a TrueType font', () async {
      final pdf = TorturePdf();
      final page = pdf.page();
      final font = pdf.trueType(11);
      page.text('Nehir köprünün altından hızla akıyordu ve köylüler bu', 50, 100, font: font);
      page.text('kadar yüksek suyu hiç görmemişlerdi; çocuklar bütün geceyi kitapla-', 50, 114.3, font: font);
      page.text('rına sarılarak geçirdi. The ﬁrst ﬂood came.', 50, 128.6, font: font);
      final paras = await run(pdf);
      expect(
        paras.single.text,
        'Nehir köprünün altından hızla akıyordu ve köylüler bu kadar yüksek '
        'suyu hiç görmemişlerdi; çocuklar bütün geceyi kitaplarına sarılarak '
        'geçirdi. The first flood came.',
      );
    });
  });

  group('paragraph shapes', () {
    test('verse stanzas, centred epigraph, scene breaks', () async {
      final pdf = TorturePdf();
      final page = pdf.page();
      page.centered('Water, water, every where,', 50, size: 10);
      page.centered('Nor any drop to drink.', 63, size: 10);
      var y = page.paragraph(river, 50, 100, 320, indent: 15);
      // Two stanzas, indented as a block, a blank line between them.
      y = page.lines(
        ['The rain came down upon the town', 'and filled the river to its brim,', 'and no one slept'],
        80,
        y + 12,
        leading: 14,
      );
      y = page.lines(
        ['The morning broke on muddy streets', 'and silent bells'],
        80,
        y + 12,
        leading: 14,
      );
      y = page.paragraph(bank, 50, y + 12, 320, indent: 15);
      page.centered('* * *', y + 8);
      y = page.paragraph(night, 50, y + 30, 320, indent: 15);
      // A wide blank gap (no ornament) is a scene break too.
      page.paragraph(river, 50, y + 40, 320, indent: 15);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), [
        '[c] Water, water, every where,\nNor any drop to drink.',
        river,
        '[q] The rain came down upon the town\nand filled the river to its brim,\nand no one slept',
        '[q] The morning broke on muddy streets\nand silent bells',
        bank,
        '[*] $night',
        '[*] $river',
      ]);
    });
  });

  group('page furniture', () {
    test('roman and "Page N of M" numbers, alternating heads', () async {
      final pdf = TorturePdf();
      const romans = ['i', 'ii', 'iii', 'iv', 'v', 'vi'];
      final texts = [river, bank, night, river, bank, night];
      for (var i = 0; i < 6; i++) {
        final p = pdf.page();
        p.centered(i.isEven ? 'A History of the Valley' : 'Floods and Bridges', 25, size: 8);
        p.paragraph(texts[i], 50, 60, 320, indent: 15);
        p.centered(i < 3 ? romans[i] : 'Page ${i + 1} of 6', 565, size: 8);
      }
      final result = await ingestTorture(await pdf.save());
      expect(paragraphsOf(result.tokens).map((p) => p.text), texts);
      expect(result.quality.pageNumbersStripped, 6);
      expect(result.quality.headerFooterLinesStripped, 6);
    });
  });

  group('recovery', () {
    const garbled =
        'Wkh ulyhu udq gdun dqg idvw xqghu wkh rog vwrqh eulgjh dqg qrergb '
        'lq wkh yloodjh frxog uhphpehu d vsulqj zkhq wkh zdwhu kdg ulvhq vr '
        'kljk ru vr txlfnob dv lw glg wkdw bhdu';

    Future<Uint8List> twoPagesOneGarbled() async {
      final pdf = TorturePdf();
      pdf.page().paragraph(bank, 50, 60, 320, indent: 15);
      pdf.page().paragraph('$garbled $garbled', 50, 60, 320, indent: 15);
      return pdf.save();
    }

    test('a garbled page is re-read with the second engine', () async {
      final fake = _FakeEngine(_FakeDoc(2, texts: {1: _input(1, page2Lines)}));
      final result = await ingestPdf(
        bytes: await twoPagesOneGarbled(),
        fileName: 'g.pdf',
        frequencyText: kTortureFrequency,
        fallback: fake,
        ocr: _FakeOcr(available: false),
        useIsolates: false,
      );
      expect(paragraphsOf(result.tokens).map((p) => p.text), [
        bank,
        page2Lines.join(' '),
      ]);
      expect(result.quality.unreadablePages, 0);
    });

    test('the isolate hops carry only sendable data', () async {
      final result = await ingestPdf(
        bytes: await twoPagesOneGarbled(),
        fileName: 'g.pdf',
        frequencyText: kTortureFrequency,
        fallback: _FakeEngine(_FakeDoc(2, texts: {1: _input(1, page2Lines)})),
        ocr: _FakeOcr(available: false),
        onProgress: (_) {},
      );
      expect(paragraphsOf(result.tokens).last.text, page2Lines.join(' '));
    });

    test('a garbled page with no working fallback lowers quality', () async {
      final result = await ingestPdf(
        bytes: await twoPagesOneGarbled(),
        fileName: 'g.pdf',
        frequencyText: kTortureFrequency,
        fallback: null,
        ocr: _FakeOcr(available: false),
        useIsolates: false,
      );
      expect(result.quality.unreadablePages, 1);
      expect(result.quality.isDegraded, isTrue);
      expect(result.quality.warnings.join(), contains('text map'));
    });

    test('scanned pages are recognized with OCR and laid out', () async {
      final pdf = TorturePdf();
      pdf.page();
      pdf.page();
      final ocr = _FakeOcr(
        available: true,
        pages: [
          [
            _ocrLine('Chapter One', 150, 80, 22),
            for (var i = 0; i < page2Lines.length; i++)
              _ocrLine(page2Lines[i], i == 0 ? 65 : 50, 140 + i * 14.3, 11),
          ],
          [
            for (var i = 0; i < page3Lines.length; i++)
              _ocrLine(page3Lines[i], 50, 60 + i * 14.3, 11),
          ],
        ],
      );
      final progress = <PdfImportProgress>[];
      final result = await ingestPdf(
        bytes: await pdf.save(),
        fileName: 'scan.pdf',
        frequencyText: kTortureFrequency,
        fallback: _FakeEngine(_FakeDoc(2)),
        ocr: ocr,
        onProgress: progress.add,
        useIsolates: false,
      );
      expect(paragraphsOf(result.tokens).map((p) => p.toString()), [
        'H1 Chapter One',
        '${page2Lines.join(' ')} ${page3Lines.join(' ')}',
      ]);
      expect(result.quality.pagesRecognized, 2);
      expect(
        progress.where((p) => p.phase == PdfImportPhase.recognizing).last.done,
        2,
      );
    });

    test('scanned PDF without OCR fails with a clear message', () async {
      final pdf = TorturePdf();
      pdf.page();
      pdf.page();
      final bytes = await pdf.save();
      await expectLater(
        ingestPdf(
          bytes: bytes,
          fileName: 'scan.pdf',
          frequencyText: kTortureFrequency,
          fallback: _FakeEngine(_FakeDoc(2)),
          ocr: _FakeOcr(available: false),
          useIsolates: false,
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('text recognition isn’t available on this device'),
          ),
        ),
      );
    });

    test('OCR can be cancelled between pages', () async {
      final pdf = TorturePdf();
      pdf.page();
      pdf.page();
      final bytes = await pdf.save();
      await expectLater(
        ingestPdf(
          bytes: bytes,
          fileName: 'scan.pdf',
          frequencyText: kTortureFrequency,
          fallback: _FakeEngine(_FakeDoc(2)),
          ocr: _FakeOcr(available: true, pages: const [[], []]),
          isCancelled: () => true,
          useIsolates: false,
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('cancelled'),
          ),
        ),
      );
    });

    test('password-protected PDFs get a clear error', () async {
      final pdf = TorturePdf();
      pdf.page().text('Secret text', 50, 60);
      pdf.doc.security.userPassword = 'secret';
      final bytes = await pdf.save();
      await expectLater(
        const PdfExtractor().extract(bytes, fileName: 'x.pdf'),
        throwsA(isA<EncryptedPdfException>()),
      );
      await expectLater(
        ingestPdf(
          bytes: bytes,
          fileName: 'x.pdf',
          frequencyText: kTortureFrequency,
          useIsolates: false,
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('password-protected'),
          ),
        ),
      );
    });

    test('a damaged file is read with the fallback engine', () async {
      final bytes = Uint8List.fromList('%PDF-1.4\n garbage, no xref'.codeUnits);
      await expectLater(
        const PdfExtractor().extract(bytes, fileName: 'x.pdf'),
        throwsA(isA<PdfOpenException>()),
      );
      final result = await ingestPdf(
        bytes: bytes,
        fileName: 'x.pdf',
        frequencyText: kTortureFrequency,
        fallback: _FakeEngine(_FakeDoc(1, texts: {0: _input(0, page2Lines)})),
        ocr: _FakeOcr(available: false),
        useIsolates: false,
      );
      expect(paragraphsOf(result.tokens).single.text, page2Lines.join(' '));
      expect(result.quality.warnings.join(), contains('recovery mode'));
    });

    test('a PDF with zero pages fails cleanly', () async {
      await expectLater(
        const PdfExtractor().extract(_zeroPagePdf(), fileName: 'z.pdf'),
        throwsA(isA<ExtractionException>()),
      );
    });

    test('a poster-sized page is handled', () async {
      final pdf = TorturePdf();
      final page = pdf.page(size: const Size(2400, 3400));
      page.centered('FLOOD WARNING', 200, size: 120, bold: true);
      page.paragraph(river, 300, 600, 1800, size: 48, leading: 60);
      final paras = await run(pdf);
      expect(paras.map((p) => p.toString()), ['H1 [c] FLOOD WARNING', river]);
    });

    test('a 600-page book extracts page by page in reasonable time', () async {
      final pdf = TorturePdf();
      for (var i = 0; i < 600; i++) {
        final p = pdf.page();
        p.paragraph('$river $bank', 50, 60, 320, indent: 15);
        p.centered('${i + 1}', 565, size: 8);
      }
      final bytes = await pdf.save();
      final watch = Stopwatch()..start();
      final result = await ingestTorture(bytes);
      watch.stop();
      expect(paragraphsOf(result.tokens).length, 600);
      expect(result.quality.pageNumbersStripped, 600);
      // Generous bound for slow CI machines.
      expect(watch.elapsed.inSeconds, lessThan(120));
    });
  });
}

const page2Lines = [
  'The water rose all through the night and by',
  'morning it had covered the lower fields, the',
  'road to the mill and the steps of the church',
];
const page3Lines = [
  'where the old men sat each evening to talk',
  'about the weather and the price of wool.',
];

PdfPageInput _input(int page, List<String> lines) => PdfPageInput(
  pageIndex: page,
  width: 420,
  height: 595,
  words: [
    for (var i = 0; i < lines.length; i++)
      ..._words(lines[i], i == 0 ? 65 : 50, 60 + i * 14.3, 11),
  ],
);

/// Words laid out at ~0.5 em per character with normal spaces.
List<PdfWord> _words(String line, double x, double y, double fs) {
  final out = <PdfWord>[];
  var cx = x;
  for (final w in line.split(' ')) {
    final width = w.length * fs * 0.5;
    out.add(
      PdfWord(
        w,
        left: cx,
        top: y,
        right: cx + width,
        bottom: y + fs,
        fontSize: fs,
      ),
    );
    cx += width + fs * 0.25;
  }
  return out;
}

/// An OCR line (normalized coordinates on a 420×595 page) with word boxes.
OcrLine _ocrLine(String text, double x, double y, double fs) {
  final ws = _words(text, x, y, fs);
  final bottom = (y + fs * 1.25) / 595;
  return OcrLine(
    text: text,
    left: x / 420,
    top: y / 595,
    right: ws.last.right / 420,
    bottom: bottom,
    words: [
      for (final w in ws)
        OcrLine(
          text: w.text,
          left: w.left / 420,
          top: y / 595,
          right: w.right / 420,
          bottom: bottom,
        ),
    ],
  );
}

class _FakeDoc implements PdfFallbackDocument {
  _FakeDoc(this.pageCount, {this.texts = const {}});

  @override
  final int pageCount;
  final Map<int, PdfPageInput> texts;

  @override
  Future<PdfPageInput?> readText(int pageIndex) async => texts[pageIndex];

  @override
  Future<PdfRaster?> render(
    int pageIndex, {
    double scale = 2.0,
    int maxPixels = 12000000,
  }) async => PdfRaster(
    pixels: Uint8List(4),
    width: 1,
    height: 1,
    pageWidth: 420,
    pageHeight: 595,
  );

  @override
  Future<void> close() async {}
}

class _FakeEngine implements PdfFallbackEngine {
  _FakeEngine(this.doc);

  final _FakeDoc doc;

  @override
  Future<PdfFallbackDocument?> open(Uint8List bytes) async => doc;
}

class _FakeOcr implements OcrEngine {
  _FakeOcr({required this.available, this.pages = const []});

  final bool available;
  final List<List<OcrLine>> pages;
  var _next = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<List<OcrLine>> recognize(
    PdfRaster raster, {
    List<String> languages = const [],
  }) async => _next < pages.length ? pages[_next++] : const [];
}

/// A minimal, valid PDF whose page tree is empty.
Uint8List _zeroPagePdf() {
  const objects = [
    '1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n',
    '2 0 obj\n<< /Type /Pages /Kids [] /Count 0 >>\nendobj\n',
  ];
  final buf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  for (final o in objects) {
    offsets.add(buf.length);
    buf.write(o);
  }
  final xref = buf.length;
  buf.write('xref\n0 3\n0000000000 65535 f \n');
  for (final off in offsets) {
    buf.write('${off.toString().padLeft(10, '0')} 00000 n \n');
  }
  buf.write('trailer\n<< /Size 3 /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(buf.toString().codeUnits);
}
