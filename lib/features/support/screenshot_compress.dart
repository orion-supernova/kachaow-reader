import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'report_payload.dart';

/// The size an image of [width] × [height] is scaled to so its long side
/// is at most [maxSide] (never enlarged).
(int, int) fitWithin(
  int width,
  int height, {
  int maxSide = ReportLimits.maxScreenshotSide,
}) {
  final long = math.max(width, height);
  if (long <= maxSide) return (width, height);
  final scale = maxSide / long;
  return (
    math.max(1, (width * scale).round()),
    math.max(1, (height * scale).round()),
  );
}

/// [image] as a JPEG of at most [maxBytes], at most [maxSide] px on the
/// long side: quality steps down first, then the size, until it fits.
Uint8List encodeForReport(
  img.Image image, {
  int maxSide = ReportLimits.maxScreenshotSide,
  int maxBytes = ReportLimits.maxScreenshotBytes,
}) {
  var (w, h) = fitWithin(image.width, image.height, maxSide: maxSide);
  var current = (w == image.width && h == image.height)
      ? image
      : img.copyResize(
          image,
          width: w,
          height: h,
          interpolation: img.Interpolation.average,
        );
  // JPEG has no alpha: flatten onto white.
  if (current.numChannels == 4) {
    final flat = img.Image(width: current.width, height: current.height);
    img.fill(flat, color: img.ColorRgb8(255, 255, 255));
    img.compositeImage(flat, current);
    current = flat;
  }
  while (true) {
    for (final q in const [85, 75, 65, 55, 45]) {
      final out = img.encodeJpg(current, quality: q);
      if (out.length <= maxBytes) return out;
    }
    final (nw, nh) = (
      math.max(1, (current.width * 0.75).round()),
      math.max(1, (current.height * 0.75).round()),
    );
    current = img.copyResize(current, width: nw, height: nh);
  }
}

/// Decodes a picked image (JPEG, PNG, HEIC is not supported by the decoder)
/// and re-encodes it for a report. Null when it can't be decoded.
Uint8List? compressImageBytesSync(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) return null;
  return encodeForReport(img.bakeOrientation(decoded));
}

/// [compressImageBytesSync] off the UI thread.
Future<Uint8List?> compressScreenshot(Uint8List bytes) =>
    Isolate.run(() => compressImageBytesSync(bytes));

/// A raw RGBA frame (a screen capture) encoded for a report, off the UI
/// thread.
Future<Uint8List> compressRgba(Uint8List rgba, int width, int height) =>
    Isolate.run(() {
      final data =
          rgba.offsetInBytes == 0 &&
              rgba.lengthInBytes == rgba.buffer.lengthInBytes
          ? rgba
          : Uint8List.fromList(rgba);
      final image = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: data.buffer,
        numChannels: 4,
        order: img.ChannelOrder.rgba,
      );
      return encodeForReport(image);
    });

/// The report's screenshots: at most [ReportLimits.maxScreenshots].
class ReportScreenshots {
  ReportScreenshots([List<Uint8List> initial = const []])
    : _items = initial.take(ReportLimits.maxScreenshots).toList();

  final List<Uint8List> _items;

  List<Uint8List> get items => List.unmodifiable(_items);
  int get length => _items.length;
  bool get isFull => _items.length >= ReportLimits.maxScreenshots;
  int get room => ReportLimits.maxScreenshots - _items.length;

  /// Adds what fits; answers how many were added.
  int addAll(Iterable<Uint8List> images) {
    var added = 0;
    for (final i in images) {
      if (isFull) break;
      _items.add(i);
      added++;
    }
    return added;
  }

  bool add(Uint8List image) => addAll([image]) == 1;

  void removeAt(int index) => _items.removeAt(index);
}
