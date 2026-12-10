import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The Line Guide: a reading ruler. One band of lines stays at full
/// strength while a paper-coloured veil fades everything above and below
/// it, so the eye has exactly one place to be.
///
/// Apple Books' guide only dims, moves by tap, and only on iPhone; this one
/// spans 1–5 lines, snaps to the real text lines of a paged layout, works
/// while scrolling too, and can walk itself down the page at your WPM.
class LineGuideVeil extends StatelessWidget {
  const LineGuideVeil({
    super.key,
    required this.bandTop,
    required this.bandHeight,
    required this.dim,
    required this.veil,
    required this.accent,
    this.left = 0,
    this.right,
    this.bandLeft,
    this.bandRight,
    this.playing = false,
    this.animate = true,
  });

  final double bandTop;
  final double bandHeight;

  /// Veil opacity, 0–1.
  final double dim;

  /// The veil colour — the page's own paper, so dimmed text fades toward
  /// the page instead of greying out.
  final Color veil;
  final Color accent;

  /// Horizontal extent of the band's accent marker.
  final double left;
  final double? right;

  /// Horizontal extent of the lit band (null = the full width). On a
  /// two-page spread the band lights only its own page; the facing page
  /// stays veiled.
  final double? bandLeft;
  final double? bandRight;
  final bool playing;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<Rect>(
      tween: _RectTween(end: Rect.fromLTWH(left, bandTop, 0, bandHeight)),
      duration: animate ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, band, _) => CustomPaint(
        painter: _VeilPainter(
          top: band.top,
          height: band.height,
          dim: dim,
          veil: veil,
          accent: accent,
          markerX: left,
          bandLeft: bandLeft,
          bandRight: bandRight,
          playing: playing,
        ),
        size: Size.infinite,
      ),
    );
  }
}

class _RectTween extends Tween<Rect> {
  _RectTween({required Rect end}) : super(begin: end, end: end);

  @override
  Rect lerp(double t) => Rect.lerp(begin, end, t)!;
}

class _VeilPainter extends CustomPainter {
  _VeilPainter({
    required this.top,
    required this.height,
    required this.dim,
    required this.veil,
    required this.accent,
    required this.markerX,
    required this.playing,
    this.bandLeft,
    this.bandRight,
  });

  final double top;
  final double height;
  final double dim;
  final Color veil;
  final Color accent;
  final double markerX;
  final bool playing;
  final double? bandLeft;
  final double? bandRight;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = veil.withValues(alpha: dim.clamp(0.0, 1.0));
    final bottom = top + height;
    // Beside a band confined to one page, the band's rows stay veiled too.
    final l = bandLeft, r = bandRight;
    if (l != null && l > 0) {
      canvas.drawRect(Rect.fromLTRB(0, top, l, bottom), paint);
    }
    if (r != null && r < size.width) {
      canvas.drawRect(Rect.fromLTRB(r, top, size.width, bottom), paint);
    }
    // Feathered edges: a hard veil edge slicing through ascenders reads as
    // a rendering glitch; a 6px ramp reads as light.
    const feather = 6.0;
    canvas.drawRect(
      Rect.fromLTRB(0, 0, size.width, math.max(0, top - feather)),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTRB(0, bottom + feather, size.width, size.height),
      paint,
    );
    final ramp = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          veil.withValues(alpha: dim),
          veil.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTRB(0, top - feather, size.width, top));
    canvas.drawRect(Rect.fromLTRB(0, top - feather, size.width, top), ramp);
    final ramp2 = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          veil.withValues(alpha: 0),
          veil.withValues(alpha: dim),
        ],
      ).createShader(Rect.fromLTRB(0, bottom, size.width, bottom + feather));
    canvas.drawRect(
      Rect.fromLTRB(0, bottom, size.width, bottom + feather),
      ramp2,
    );

    // A slim accent capsule in the left margin anchors the band; while the
    // guide walks by itself it glows softly, so "playing" reads at a glance.
    final x = math.max(4.0, markerX - 10);
    final marker = RRect.fromRectAndRadius(
      Rect.fromLTWH(x, top + 4, 3, math.max(4, height - 8)),
      const Radius.circular(1.5),
    );
    if (playing) {
      canvas.drawRRect(
        marker.inflate(2),
        Paint()
          ..color = accent.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawRRect(
      marker,
      Paint()..color = accent.withValues(alpha: playing ? 0.95 : 0.7),
    );
  }

  @override
  bool shouldRepaint(_VeilPainter old) =>
      old.top != top ||
      old.height != height ||
      old.dim != dim ||
      old.veil != veil ||
      old.accent != accent ||
      old.playing != playing ||
      old.markerX != markerX ||
      old.bandLeft != bandLeft ||
      old.bandRight != bandRight;
}

/// How long the guide rests on a band of [words] at [wpm], with a little
/// slack for the eye's return sweep to the next line.
Duration lineGuideDwell({required int words, required int wpm}) {
  final perWord = 60000.0 / math.max(50, wpm);
  return Duration(milliseconds: (words * perWord + 120).round());
}

/// Auto-scroll speed for the scrolling surface at [wpm]: lines per second
/// (from an estimated words-per-line) times the line's height.
double autoScrollPixelsPerSecond({
  required int wpm,
  required double lineExtent,
  required double textWidth,
  required double fontSize,
}) {
  // An average English word plus its space is ~5.7 characters, and a
  // proportional face averages ~0.5 em per character.
  final wordsPerLine = math.max(2.0, textWidth / (fontSize * 0.5 * 5.7));
  final linesPerSecond = math.max(50, wpm) / 60.0 / wordsPerLine;
  return linesPerSecond * lineExtent;
}
