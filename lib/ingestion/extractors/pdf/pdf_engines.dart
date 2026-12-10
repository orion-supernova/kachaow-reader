import 'dart:math' as math;
import 'dart:typed_data';

import 'pdf_layout.dart';

/// A rendered page: raw BGRA8888 pixels plus the page size in points, so
/// OCR boxes can be mapped back to PDF coordinates.
class PdfRaster {
  const PdfRaster({
    required this.pixels,
    required this.width,
    required this.height,
    required this.pageWidth,
    required this.pageHeight,
  });

  final Uint8List pixels;
  final int width;
  final int height;
  final double pageWidth;
  final double pageHeight;
}

/// A PDF opened with the *second* engine (pdfium via pdfrx). Used when
/// the primary engine can't open the file (damaged cross-reference
/// table), when a page's text comes out garbled, and to rasterize pages
/// for OCR.
abstract interface class PdfFallbackDocument {
  int get pageCount;

  /// The page's words, or null if the engine can't read it.
  Future<PdfPageInput?> readText(int pageIndex);

  /// Renders the page at [scale] (1.0 = 72 dpi), capped at [maxPixels]
  /// total so a poster-sized page can't exhaust memory.
  Future<PdfRaster?> render(
    int pageIndex, {
    double scale = 2.0,
    int maxPixels = 12000000,
  });

  Future<void> close();
}

// ignore: one_member_abstracts
abstract interface class PdfFallbackEngine {
  /// Opens [bytes]; null when the engine is unavailable or fails.
  Future<PdfFallbackDocument?> open(Uint8List bytes);
}

/// One recognized line, in *normalized image coordinates* (0–1, top-left
/// origin), with optional per-word boxes.
class OcrLine {
  const OcrLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.words = const [],
    this.confidence = 1,
  });

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;
  final List<OcrLine> words;
  final double confidence;
}

/// On-device text recognition (Apple Vision, ML Kit).
abstract interface class OcrEngine {
  Future<bool> isAvailable();

  Future<List<OcrLine>> recognize(
    PdfRaster raster, {
    List<String> languages = const ['en', 'tr'],
  });
}

/// Converts OCR lines into the analyzer's input so recognized pages go
/// through the same layout pipeline (columns, drop caps, headings) as
/// born-digital ones.
///
/// OCR reports no font size; a line box is roughly ascender-to-descender,
/// so `0.8 × box height` approximates the point size. Only *ratios*
/// between lines matter downstream, so a consistent estimate is enough.
PdfPageInput ocrPageInput(
  int pageIndex,
  double pageWidth,
  double pageHeight,
  List<OcrLine> lines,
) {
  final words = <PdfWord>[];
  for (final line in lines) {
    final top = line.top * pageHeight;
    final bottom = line.bottom * pageHeight;
    final fontSize = math.max(1.0, (bottom - top) * 0.8);
    if (line.words.isNotEmpty) {
      for (final w in line.words) {
        if (w.text.trim().isEmpty) continue;
        words.add(
          PdfWord(
            w.text.trim(),
            left: w.left * pageWidth,
            top: top,
            right: w.right * pageWidth,
            bottom: bottom,
            fontSize: fontSize,
          ),
        );
      }
      continue;
    }
    // No word boxes: spread the line's width over its words by length.
    final parts = line.text.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) continue;
    final left = line.left * pageWidth;
    final right = line.right * pageWidth;
    final totalChars = parts.fold<int>(0, (n, p) => n + p.length) +
        (parts.length - 1);
    final perChar = (right - left) / math.max(1, totalChars);
    var x = left;
    for (final p in parts) {
      final w = p.length * perChar;
      words.add(
        PdfWord(
          p,
          left: x,
          top: top,
          right: x + w,
          bottom: bottom,
          fontSize: fontSize,
        ),
      );
      x += w + perChar;
    }
  }
  return PdfPageInput(
    pageIndex: pageIndex,
    width: pageWidth,
    height: pageHeight,
    words: words,
  );
}
