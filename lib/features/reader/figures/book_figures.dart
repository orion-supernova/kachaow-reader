import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../models/book_figure.dart';
import '../reader_context.dart';
import '../../../core/theme/ka_pigments.dart';

/// A book's illustrations for one reading session: where each one goes
/// among the paragraphs, and their pictures, decoded on demand.
///
/// A figure is shown *after* the paragraph holding the token just before
/// its anchor — so art that ends a chapter stays in that chapter, and the
/// text above a picture never moves (the scroll surfaces' line geometry is
/// measured from each paragraph's own text, which a picture below it can't
/// shift).
///
/// Pictures are decoded lazily, at the size they are shown, and kept in a
/// small memory-bounded cache; listeners hear when one becomes ready.
class BookFigures extends ChangeNotifier {
  BookFigures({
    required this.path,
    required List<BookFigure> figures,
    required List<ParagraphSlice> paragraphs,
    Future<Uint8List?> Function(BookFigure figure)? readBytes,
  }) : all = List.unmodifiable(figures),
       _readBytes = readBytes {
    if (paragraphs.isEmpty) return;
    for (var i = 0; i < all.length; i++) {
      final f = all[i];
      final p = ReaderContext.paragraphIndexFor(
        paragraphs,
        math.max(0, f.anchor - 1),
      );
      (_after[p] ??= []).add(i);
    }
  }

  /// No figures (a book without pictures, or imported before they were
  /// kept).
  BookFigures.none() : path = null, all = const [], _readBytes = null;

  /// Shared "no pictures" instance for layouts built without figures.
  /// Never disposed.
  static final BookFigures empty = BookFigures.none();

  /// The figure pack the pictures are read from.
  final String? path;
  final List<BookFigure> all;
  final Future<Uint8List?> Function(BookFigure figure)? _readBytes;
  final Map<int, List<int>> _after = {};

  bool get isEmpty => all.isEmpty;

  /// Indices (into [all]) of the figures shown after paragraph [p].
  List<int> after(int p) => _after[p] ?? const [];

  // ---- Pictures ----------------------------------------------------------

  /// Decoded pictures by figure index, least recently used first.
  final LinkedHashMap<int, ui.Image> _images = LinkedHashMap();
  final Map<int, int> _pending = {};
  final Set<int> _failed = {};
  int _cachedBytes = 0;
  bool _disposed = false;

  /// Decoded pictures held at once, in bytes of pixels.
  static const int cacheBudgetBytes = 96 << 20;

  /// The encoded bytes of figure [index] (the full viewer decodes them at
  /// its own size). Null when they can't be read.
  Future<Uint8List?> bytesOf(int index) async {
    if (index < 0 || index >= all.length) return null;
    final f = all[index];
    final reader = _readBytes;
    if (reader != null) return reader(f);
    final p = path;
    if (p == null || kIsWeb) return null;
    RandomAccessFile? raf;
    try {
      raf = await File(p).open();
      await raf.setPosition(f.offset);
      final bytes = await raf.read(f.length);
      return bytes.length == f.length ? bytes : null;
    } catch (_) {
      return null;
    } finally {
      try {
        await raf?.close();
      } catch (_) {}
    }
  }

  /// Figure [index]'s picture if it is decoded (at any size), else null —
  /// and asks for it at [targetWidth] device pixels, so it arrives (with a
  /// notification) soon after. Cheap; safe to call while painting.
  ui.Image? imageFor(int index, {required double targetWidth}) {
    final image = _images.remove(index);
    if (image != null) _images[index] = image; // refresh its LRU spot
    final wanted = _bucket(index, targetWidth);
    if (image == null || image.width < wanted * 0.8) request(index, wanted);
    return image;
  }

  /// Starts decoding figure [index] at [width] device pixels, unless it is
  /// already there (or on its way) at least that large.
  void request(int index, int width) {
    if (_disposed || index < 0 || index >= all.length) return;
    if (_failed.contains(index)) return;
    final have = _images[index];
    if (have != null && have.width >= width * 0.8) return;
    final inFlight = _pending[index];
    if (inFlight != null && inFlight >= width) return;
    _pending[index] = width;
    // After the current frame: a request can come from paint.
    scheduleMicrotask(() => _load(index, width));
  }

  /// Decodes the pictures of [indices] at [targetWidth] logical pixels ×
  /// [pixelRatio] ahead of time (the pages about to be turned to).
  void prefetch(
    Iterable<int> indices, {
    required double targetWidth,
    double pixelRatio = 1,
  }) {
    for (final i in indices) {
      if (i < 0 || i >= all.length) continue;
      if (_images.containsKey(i)) continue;
      request(i, _bucket(i, targetWidth * pixelRatio));
    }
  }

  /// Device pixels to decode figure [index] at for a [width]-pixel box:
  /// rounded up to a step (so small layout changes reuse the decode) and
  /// never above the picture's own width.
  int _bucket(int index, double width) {
    final intrinsic = all[index].width;
    final step = (width / 256).ceil() * 256;
    return math.max(1, math.min(intrinsic, step));
  }

  Future<void> _load(int index, int width) async {
    if (_disposed) return;
    final bytes = await bytesOf(index);
    if (_disposed) return;
    if (bytes == null) {
      _failed.add(index);
      _pending.remove(index);
      return;
    }
    ui.Image? image;
    try {
      final f = all[index];
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: width < f.width ? width : null,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      image = frame.image;
    } catch (_) {
      _failed.add(index);
    }
    if (_pending[index] == width) _pending.remove(index);
    if (image == null) return;
    if (_disposed) {
      image.dispose();
      return;
    }
    final old = _images.remove(index);
    if (old != null) _cachedBytes -= _sizeOf(old);
    _images[index] = image;
    _cachedBytes += _sizeOf(image);
    // Over budget: let the least recently used go. They are not disposed
    // here — one may still be on screen this frame; the engine frees them
    // once nothing holds them.
    while (_cachedBytes > cacheBudgetBytes && _images.length > 2) {
      final oldest = _images.keys.first;
      _cachedBytes -= _sizeOf(_images.remove(oldest)!);
    }
    notifyListeners();
  }

  static int _sizeOf(ui.Image i) => i.width * i.height * 4;

  @override
  void dispose() {
    _disposed = true;
    _images.clear();
    _pending.clear();
    super.dispose();
  }
}

// ---- Geometry ----------------------------------------------------------

/// The box a figure is drawn in: wide pictures (at least
/// [kFigureFillFraction] of the measure) fill the text width, smaller ones
/// keep their own size (one image pixel per logical pixel), and anything
/// taller than [maxHeight] shrinks to it. Aspect ratio always kept.
Size fitFigure(
  BookFigure figure, {
  required double maxWidth,
  required double maxHeight,
}) {
  final mw = math.max(1.0, maxWidth);
  final mh = math.max(1.0, maxHeight);
  var w = figure.width >= mw * kFigureFillFraction
      ? mw
      : figure.width.toDouble();
  w = math.min(w, mw);
  var h = w / figure.aspect;
  if (h > mh) {
    h = mh;
    w = h * figure.aspect;
  }
  return Size(math.max(1, w), math.max(1, h));
}

/// Pictures at least this fraction of the measure wide fill it.
const double kFigureFillFraction = 0.45;

/// The most lines a caption takes.
const int kFigureCaptionMaxLines = 6;

/// A caption's type: the body face a size down, italic, in a softer ink.
TextStyle figureCaptionStyle(TextStyle body) {
  final size = (body.fontSize ?? 14) * 0.82;
  final color = body.color;
  return body.copyWith(
    fontSize: size,
    fontStyle: FontStyle.italic,
    height: 1.3,
    color: color?.withValues(alpha: color.a * 0.72),
    decoration: TextDecoration.none,
  );
}

/// Whether [paper] is a dark page, where pictures are dimmed a touch so a
/// white plate doesn't glare.
bool figureDimsOn(Color paper) => paper.computeLuminance() < 0.25;

/// The modulation pictures get on a dark page: about 86% brightness.
const Color kFigureDarkModulate = KaPigments.figureDarkModulate;
