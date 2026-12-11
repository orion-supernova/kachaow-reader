import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import 'cover_generator.dart';
import '../../data/repositories/cover_paths.dart';

/// A book's signature colour, taken from its cover: the hue the hero
/// gradients, the mini-player and the expanded player are washed in.
///
/// Real cover art is decoded once at a tiny size and averaged with weight
/// on saturated, mid-light pixels (so a white title band or a black frame
/// doesn't win); generated jackets simply use their paper colour. Results
/// are cached per cover file for the session.
abstract final class CoverTone {
  static final Map<String, Color> _cache = {};
  static final Map<String, Future<Color>> _pending = {};

  /// The colour of a generated jacket (also the fallback while real art
  /// is being read).
  static Color generated(Book book) {
    final author = book.format == 'web' && (book.publisher ?? '').isNotEmpty
        ? book.publisher!
        : book.author;
    return coverDesignFor(book.title, author).$1.paper;
  }

  /// The tone if already known (no I/O), else null.
  static Color? cached(Book book) {
    final path = CoverPaths.resolve(book.coverPath);
    if (path == null) return generated(book);
    return _cache[path];
  }

  /// The book's tone; reads the cover file the first time.
  static Future<Color> of(Book book) {
    final path = CoverPaths.resolve(book.coverPath);
    if (path == null) return Future.value(generated(book));
    final hit = _cache[path];
    if (hit != null) return Future.value(hit);
    return _pending[path] ??= _read(path, generated(book)).then((c) {
      _cache[path] = c;
      _pending.remove(path);
      return c;
    });
  }

  static Future<Color> _read(String path, Color fallback) async {
    try {
      final file = File(path);
      if (!await file.exists()) return fallback;
      final bytes = await file.readAsBytes();
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 16,
        targetHeight: 24,
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (data == null) return fallback;
      return dominant(data.buffer.asUint8List()) ?? fallback;
    } catch (_) {
      return fallback;
    }
  }

  /// The weighted dominant colour of raw RGBA [pixels], or null when the
  /// image is empty / fully transparent.
  static Color? dominant(List<int> pixels) {
    double r = 0, g = 0, b = 0, total = 0;
    for (var i = 0; i + 3 < pixels.length; i += 4) {
      final a = pixels[i + 3] / 255;
      if (a < 0.5) continue;
      final c = Color.fromARGB(255, pixels[i], pixels[i + 1], pixels[i + 2]);
      final hsl = HSLColor.fromColor(c);
      // Favour colourful, mid-light pixels; keep a floor so a greyscale
      // cover still yields its own grey.
      final w =
          0.15 + hsl.saturation * (1 - (hsl.lightness - 0.5).abs() * 1.6);
      final weight = math.max(0.05, w) * a;
      r += pixels[i] * weight;
      g += pixels[i + 1] * weight;
      b += pixels[i + 2] * weight;
      total += weight;
    }
    if (total == 0) return null;
    return Color.fromARGB(
      255,
      (r / total).round().clamp(0, 255),
      (g / total).round().clamp(0, 255),
      (b / total).round().clamp(0, 255),
    );
  }

  /// [tone] made fit to sit behind text on [ka]'s canvas: deepened for the
  /// dark identities, softened toward the paper for the light one, with
  /// its saturation held in check so no cover shouts.
  static Color stage(Color tone, KaTheme ka) {
    final hsl = HSLColor.fromColor(tone);
    final sat = math.min(hsl.saturation, 0.55);
    if (ka.brightness == Brightness.dark) {
      return hsl
          .withSaturation(sat)
          .withLightness(hsl.lightness.clamp(0.14, 0.24))
          .toColor();
    }
    return Color.lerp(
      hsl.withSaturation(sat).toColor(),
      ka.canvas,
      0.72,
    )!;
  }
}

/// Resolves a book's [CoverTone] for a builder: the cached or generated
/// tone at once, the real cover's tone as soon as it has been read.
class CoverToneBuilder extends StatefulWidget {
  const CoverToneBuilder({
    super.key,
    required this.book,
    required this.builder,
  });

  final Book book;
  final Widget Function(BuildContext context, Color tone) builder;

  @override
  State<CoverToneBuilder> createState() => _CoverToneBuilderState();
}

class _CoverToneBuilderState extends State<CoverToneBuilder> {
  late Color _tone;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(CoverToneBuilder old) {
    super.didUpdateWidget(old);
    if (old.book.id != widget.book.id ||
        old.book.coverPath != widget.book.coverPath) {
      _resolve();
    }
  }

  void _resolve() {
    final book = widget.book;
    _tone = CoverTone.cached(book) ?? CoverTone.generated(book);
    if (CoverTone.cached(book) != null) return;
    CoverTone.of(book).then((c) {
      if (!mounted || widget.book.id != book.id || c == _tone) return;
      setState(() => _tone = c);
    });
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _tone);
}
