import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'extractor.dart';
import 'raw_block.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// PDF text extractor built on Syncfusion's pure-Dart `PdfTextExtractor`.
/// Emits one [BlockKind.line] per physical line, carrying page index and
/// y/x coordinates so the header/footer and line-merge passes can rebuild
/// clean paragraphs and strip running furniture.
///
/// Reading order follows Syncfusion's line extraction (content-stream
/// order), which is correct for single-column layouts; multi-column PDFs
/// may interleave — surfaced to the user via the import quality report.
class PdfExtractor implements Extractor {
  const PdfExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    PdfDocument? document;
    try {
      document = PdfDocument(inputBytes: bytes);
    } catch (e) {
      throw ExtractionException('This PDF could not be opened. ($e)');
    }

    try {
      final pageCount = document.pages.count;
      // Per-page dimensions for band-based header/footer detection.
      final pageSizes = <int, ({double w, double h})>{};
      for (var i = 0; i < pageCount; i++) {
        final size = document.pages[i].size;
        pageSizes[i] = (w: size.width, h: size.height);
      }

      final extractor = PdfTextExtractor(document);
      final lines = extractor.extractTextLines();

      final blocks = <RawBlock>[];
      var totalChars = 0;
      for (final line in lines) {
        final text = line.text.trim();
        if (text.isEmpty) continue;
        totalChars += text.length;
        final size = pageSizes[line.pageIndex];
        blocks.add(
          RawBlock(
            text,
            kind: BlockKind.line,
            pageIndex: line.pageIndex,
            y: line.bounds.top,
            x: line.bounds.left,
            width: line.bounds.width,
            pageHeight: size?.h,
            pageWidth: size?.w,
            fontSize: line.fontSize,
          ),
        );
      }

      _guardScanned(blocks, totalChars, pageCount);

      final subject = document.documentInformation.subject.trim();
      return ExtractionResult(
        blocks: blocks,
        title: _title(document, fileName),
        author: _docAuthor(document),
        pageCount: pageCount,
        description: subject.isNotEmpty ? subject : null,
      );
    } finally {
      document.dispose();
    }
  }

  /// A PDF whose text yield is near zero for its page count is almost
  /// certainly scanned images — reject with an actionable message.
  void _guardScanned(List<RawBlock> blocks, int totalChars, int pageCount) {
    if (blocks.isEmpty || (pageCount > 0 && totalChars / pageCount < 20)) {
      throw const ExtractionException(
        'Almost no selectable text was found. This looks like a scanned '
        'PDF (images of pages). Text recognition (OCR) is not supported.',
      );
    }
  }

  String _title(PdfDocument document, String fileName) {
    final t = document.documentInformation.title.trim();
    return t.isNotEmpty ? t : titleFromFileName(fileName);
  }

  String _docAuthor(PdfDocument document) =>
      document.documentInformation.author.trim();
}
