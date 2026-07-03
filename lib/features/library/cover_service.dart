import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:pdfrx/pdfrx.dart';

/// Renders the first page of a PDF to PNG bytes for use as a library
/// cover. Runs on the main isolate (pdfium is native) and fails soft —
/// returns null on any error so the library falls back to a generated
/// cover.
class CoverService {
  const CoverService();

  Future<Uint8List?> renderPdfCover(
    Uint8List pdfBytes, {
    int targetWidth = 400,
  }) async {
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openData(pdfBytes);
      if (doc.pages.isEmpty) return null;
      final page = doc.pages.first;
      final scale = targetWidth / page.width;
      final width = targetWidth;
      final height = (page.height * scale).round();

      final image = await page.render(width: width, height: height);
      if (image == null) return null;
      try {
        return await _bgraToPng(image.pixels, image.width, image.height);
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    } finally {
      await doc?.dispose();
    }
  }

  Future<Uint8List?> _bgraToPng(Uint8List pixels, int width, int height) async {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.bgra8888,
      completer.complete,
    );
    final image = await completer.future;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }
}
