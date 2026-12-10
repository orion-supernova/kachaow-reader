import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

import 'pdf_engines.dart';

/// [OcrEngine] backed by the native `ka_chow_reader/ocr` channel:
/// Apple Vision (`VNRecognizeTextRequest`, accurate level, language
/// correction) on iOS/macOS and ML Kit text recognition on Android.
///
/// Channel contract:
///  * `isAvailable` → bool
///  * `recognize` {pixels: BGRA8888 bytes, width, height, languages:
///    [BCP-47 tags]} → list of {text, left, top, right, bottom,
///    confidence, words: [{text, left, top, right, bottom}]} with
///    coordinates normalized to 0–1, top-left origin.
///
/// Platforms without the handler answer `MissingPluginException`, which
/// reads as "not available".
class PlatformOcrEngine implements OcrEngine {
  const PlatformOcrEngine();

  static const MethodChannel _channel = MethodChannel('ka_chow_reader/ocr');

  @override
  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<List<OcrLine>> recognize(
    PdfRaster raster, {
    List<String> languages = const ['en', 'tr'],
  }) async {
    final raw = await _channel.invokeListMethod<Object?>('recognize', {
      'pixels': raster.pixels,
      'width': raster.width,
      'height': raster.height,
      'languages': languages,
    });
    return [
      for (final item in raw ?? const <Object?>[])
        if (item is Map) _line(item),
    ];
  }

  static double _d(Object? v) => v is num ? v.toDouble() : 0;

  static OcrLine _line(Map<Object?, Object?> m) => OcrLine(
    text: '${m['text'] ?? ''}',
    left: _d(m['left']),
    top: _d(m['top']),
    right: _d(m['right']),
    bottom: _d(m['bottom']),
    confidence: m['confidence'] is num ? _d(m['confidence']) : 1,
    words: [
      for (final w in (m['words'] as List?) ?? const <Object?>[])
        if (w is Map) _line(w),
    ],
  );
}
