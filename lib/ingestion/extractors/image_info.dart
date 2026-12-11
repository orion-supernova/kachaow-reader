import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Image formats every platform's decoder reads natively.
enum ImageFormat { png, jpeg, gif, webp, bmp }

/// An image ready to store: bytes in a natively decodable format, plus its
/// pixel size.
class SizedImage {
  const SizedImage(this.bytes, this.width, this.height, this.format);
  final Uint8List bytes;
  final int width;
  final int height;
  final ImageFormat format;
}

/// Reads [bytes]' format and pixel size from the header alone — no
/// decoding, so sizing every picture of a large book stays cheap.
/// Null for anything that isn't PNG, JPEG, GIF, WebP or BMP (or whose
/// header is damaged).
SizedImage? sniffImage(Uint8List bytes) {
  try {
    return _sniff(bytes);
  } on RangeError {
    return null;
  }
}

/// [sniffImage], or for any other raster format the `image` package reads
/// (TIFF, TGA, ICO, PSD…) a PNG re-encode of it. SVG and undecodable data
/// give null.
SizedImage? normalizeImage(Uint8List bytes, {int maxConvertBytes = 8 << 20}) {
  final sniffed = sniffImage(bytes);
  if (sniffed != null) return sniffed;
  if (bytes.length > maxConvertBytes || _looksLikeText(bytes)) return null;
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      return null;
    }
    final png = Uint8List.fromList(img.encodePng(decoded));
    return SizedImage(png, decoded.width, decoded.height, ImageFormat.png);
  } catch (_) {
    return null;
  }
}

/// SVG/XML (or any text) — never a raster image.
bool _looksLikeText(Uint8List b) {
  var i = 0;
  // Skip a UTF-8 BOM and whitespace.
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) i = 3;
  while (i < b.length &&
      (b[i] == 0x20 ||
          b[i] == 0x09 ||
          b[i] == 0x0A || //
          b[i] == 0x0D)) {
    i++;
  }
  return i < b.length && b[i] == 0x3C; // '<'
}

SizedImage? _sniff(Uint8List b) {
  if (b.length < 12) return null;
  final view = ByteData.sublistView(b);

  // PNG: signature, then the IHDR chunk.
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
    if (b.length < 24) return null;
    final w = view.getUint32(16);
    final h = view.getUint32(20);
    return _sized(b, w, h, ImageFormat.png);
  }

  // GIF87a / GIF89a.
  if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38) {
    final w = view.getUint16(6, Endian.little);
    final h = view.getUint16(8, Endian.little);
    return _sized(b, w, h, ImageFormat.gif);
  }

  // BMP.
  if (b[0] == 0x42 && b[1] == 0x4D && b.length >= 26) {
    final w = view.getInt32(18, Endian.little).abs();
    final h = view.getInt32(22, Endian.little).abs();
    return _sized(b, w, h, ImageFormat.bmp);
  }

  // WebP: RIFF....WEBP, then VP8 / VP8L / VP8X.
  if (b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 && //
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    if (b.length < 30) return null;
    final chunk = String.fromCharCodes(b.sublist(12, 16));
    switch (chunk) {
      case 'VP8 ':
        final w = view.getUint16(26, Endian.little) & 0x3FFF;
        final h = view.getUint16(28, Endian.little) & 0x3FFF;
        return _sized(b, w, h, ImageFormat.webp);
      case 'VP8L':
        final b0 = b[21], b1 = b[22], b2 = b[23], b3 = b[24];
        final w = 1 + (b0 | ((b1 & 0x3F) << 8));
        final h = 1 + ((b1 >> 6) | (b2 << 2) | ((b3 & 0x0F) << 10));
        return _sized(b, w, h, ImageFormat.webp);
      case 'VP8X':
        final w = 1 + (b[24] | (b[25] << 8) | (b[26] << 16));
        final h = 1 + (b[27] | (b[28] << 8) | (b[29] << 16));
        return _sized(b, w, h, ImageFormat.webp);
    }
    return null;
  }

  // JPEG: walk the segments to the first start-of-frame.
  if (b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < b.length) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++; // fill byte
        continue;
      }
      if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && //
              marker <= 0xD7)) {
        i += 2; // standalone markers
        continue;
      }
      final segment = view.getUint16(i + 2);
      final isFrame =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isFrame) {
        final h = view.getUint16(i + 5);
        final w = view.getUint16(i + 7);
        return _sized(b, w, h, ImageFormat.jpeg);
      }
      if (segment < 2) return null;
      i += 2 + segment;
    }
    return null;
  }
  return null;
}

SizedImage? _sized(Uint8List b, int w, int h, ImageFormat f) =>
    w <= 0 || h <= 0 || w > 1 << 16 || h > 1 << 16
    ? null
    : SizedImage(b, w, h, f);
