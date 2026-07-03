import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Builds a multi-page PDF with a running header, a page-number footer,
/// and body prose — the classic "badly formatted" shape we must clean.
Future<Uint8List> _buildPdf({int pages = 5}) async {
  final doc = PdfDocument();
  final header = PdfStandardFont(PdfFontFamily.timesRoman, 10);
  final body = PdfStandardFont(PdfFontFamily.timesRoman, 12);

  const bodyByPage = [
    'The theory of rapid reading rests on a simple observation about the '
        'eye. It moves in jumps rather than gliding smoothly.',
    'Each jump is called a saccade, and during it the reader is briefly '
        'blind. Only the pauses between jumps deliver information.',
    'By presenting words at a single fixed point, the technology removes '
        'the need for these jumps entirely and saves their cost.',
    'Comprehension, however, depends on giving the mind time to integrate '
        'meaning at the ends of clauses and sentences.',
    'The best systems therefore vary the pace, lingering on punctuation '
        'and racing through familiar words the reader already knows.',
  ];

  for (var i = 0; i < pages; i++) {
    final page = doc.pages.add();
    final size = page.getClientSize();
    // Running header (top).
    page.graphics.drawString(
      'A Short History of Fast Reading',
      header,
      bounds: Rect.fromLTWH(0, 8, size.width, 20),
    );
    // Body (middle).
    page.graphics.drawString(
      bodyByPage[i % bodyByPage.length],
      body,
      bounds: Rect.fromLTWH(40, 120, size.width - 80, 300),
    );
    // Page-number footer (bottom).
    page.graphics.drawString(
      '${i + 1}',
      header,
      bounds: Rect.fromLTWH(0, size.height - 24, size.width, 20),
    );
  }
  final bytes = Uint8List.fromList(await doc.save());
  doc.dispose();
  return bytes;
}

void main() {
  const frequencyText =
      'the\nof\nand\na\nto\nin\neye\nit\nby\nreader\nreading\nwords';

  test('extracts lines with coordinates and page metadata', () async {
    final result = await const PdfExtractor().extract(
      await _buildPdf(),
      fileName: 'doc.pdf',
    );
    expect(result.blocks, isNotEmpty);
    expect(result.blocks.every((b) => b.hasCoordinates), isTrue);
    // Header text is present in the raw extraction (before cleanup).
    expect(result.blocks.any((b) => b.text.contains('Short History')), isTrue);
  });

  test('full pipeline strips the running header and page numbers', () async {
    final bytes = await _buildPdf(pages: 6);
    final result = await runIngestionPipeline(
      extractor: const PdfExtractor(),
      format: 'pdf',
      fileName: 'doc.pdf',
      bytes: bytes,
      frequencyText: frequencyText,
    );

    final allText = result.tokens.map((t) => t.text).join(' ');
    // The running header must be gone from the reading stream.
    expect(
      allText.contains('History'),
      isFalse,
      reason: 'running header should be stripped',
    );
    // Real body prose survives.
    expect(allText, contains('saccade'));
    // The quality report records the repairs.
    expect(result.quality.headerFooterLinesStripped, greaterThan(0));
    expect(result.quality.pageNumbersStripped, greaterThan(0));
  });

  test('rejects a scanned (imageless-text) PDF', () async {
    // A PDF with pages but no drawn text → near-zero yield.
    final doc = PdfDocument();
    for (var i = 0; i < 3; i++) {
      doc.pages.add();
    }
    final bytes = Uint8List.fromList(await doc.save());
    doc.dispose();

    expect(
      () => const PdfExtractor().extract(bytes, fileName: 'scan.pdf'),
      throwsA(
        isA<ExtractionException>().having(
          (e) => e.message,
          'message',
          contains('scanned'),
        ),
      ),
    );
  });
}
