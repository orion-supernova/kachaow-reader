import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart' as rx;

import 'pdf_engines.dart';
import 'pdf_layout.dart';

/// The second PDF engine: pdfium through pdfrx. It is native code, so it
/// runs on the main isolate (pdfrx does its own threading), never inside
/// the ingestion isolate. pdfium is far more forgiving of broken files
/// than the pure-Dart parser, and maps glyphs to text differently — on
/// pages where one engine produces garbage the other often doesn't.
class PdfrxFallbackEngine implements PdfFallbackEngine {
  const PdfrxFallbackEngine();

  @override
  Future<PdfFallbackDocument?> open(Uint8List bytes) async {
    try {
      // pdfium may take ownership of the buffer; give it its own copy.
      final doc = await rx.PdfDocument.openData(Uint8List.fromList(bytes));
      return _PdfrxDocument(doc);
    } catch (_) {
      return null;
    }
  }
}

class _PdfrxDocument implements PdfFallbackDocument {
  _PdfrxDocument(this._doc);

  final rx.PdfDocument _doc;

  @override
  int get pageCount => _doc.pages.length;

  @override
  Future<PdfPageInput?> readText(int pageIndex) async {
    try {
      final page = _doc.pages[pageIndex];
      final text = await page.loadStructuredText();
      final h = page.height;
      final words = <PdfWord>[];
      for (final f in text.fragments) {
        final vertical = f.direction == rx.PdfTextDirection.vrtl;
        // Split fragments on whitespace into words with their char boxes.
        final s = f.text;
        var start = -1;
        for (var i = 0; i <= s.length; i++) {
          final isSpace = i == s.length || s[i].trim().isEmpty;
          if (!isSpace && start < 0) start = i;
          if (isSpace && start >= 0) {
            final rects = f.charRects.sublist(
              math.min(start, f.charRects.length),
              math.min(i, f.charRects.length),
            );
            if (rects.isNotEmpty) {
              final left = rects.map((r) => r.left).reduce(math.min);
              final right = rects.map((r) => r.right).reduce(math.max);
              final top = rects.map((r) => r.top).reduce(math.max);
              final bottom = rects.map((r) => r.bottom).reduce(math.min);
              final height = top - bottom;
              words.add(
                PdfWord(
                  s.substring(start, i),
                  left: left,
                  top: h - top,
                  right: right,
                  bottom: h - bottom,
                  // pdfium char boxes are tight glyph boxes; scale up to
                  // approximate the em size the other engine reports.
                  fontSize: math.max(1.0, height * 1.15),
                  rotated: vertical,
                ),
              );
            }
            start = -1;
          }
        }
      }
      return PdfPageInput(
        pageIndex: pageIndex,
        width: page.width,
        height: page.height,
        words: words,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<PdfRaster?> render(
    int pageIndex, {
    double scale = 2.0,
    int maxPixels = 12000000,
  }) async {
    try {
      final page = _doc.pages[pageIndex];
      var s = scale;
      final area = page.width * page.height * s * s;
      if (area > maxPixels) s = math.sqrt(maxPixels / (page.width * page.height));
      final width = math.max(1, (page.width * s).round());
      final height = math.max(1, (page.height * s).round());
      final image = await page.render(
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
        width: width,
        height: height,
        backgroundColor: 0xffffffff,
      );
      if (image == null) return null;
      try {
        return PdfRaster(
          pixels: Uint8List.fromList(image.pixels),
          width: image.width,
          height: image.height,
          pageWidth: page.width,
          pageHeight: page.height,
        );
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> close() async {
    try {
      await _doc.dispose();
    } catch (_) {}
  }
}
