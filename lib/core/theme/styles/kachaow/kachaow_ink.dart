import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ka_theme.dart';
import '../../ka_tokens.dart';

/// The comic's materials: ink, newsprint stock, halftone dots, hand-inked
/// panels, speech bubbles and brush strokes. Shared by every Ka-Chaow!
/// face; private to the style.

/// Ka-Chaow!'s colours, all derived from the theme.
abstract final class KcInk {
  /// The outline: the theme's ink.
  static Color line(KaTheme ka) => ka.ink;

  /// The hard, unblurred drop shadow under a panel. Ink on paper; on dark
  /// stock a lifted ink (a black shadow would vanish into the canvas).
  static Color shadow(KaTheme ka) =>
      ka.isDark ? Color.lerp(ka.canvas, ka.ink, 0.3)! : ka.ink;

  /// Yellowed caption stock: the accent turned round the colour wheel to
  /// a warm yellow, pale on light themes and a deep ochre on dark ones, so
  /// the theme's ink reads on it either way.
  static Color stock(KaTheme ka) => stockFor(ka.accent, dark: ka.isDark);

  static Color stockFor(Color accent, {required bool dark}) {
    final hsl = HSLColor.fromColor(accent);
    return hsl
        .withHue((hsl.hue + 46) % 360)
        .withSaturation(dark ? 0.42 : 0.92)
        .withLightness(dark ? 0.2 : 0.82)
        .toColor();
  }

  /// A panel's paper where it sits.
  static Color paper(KaTheme ka) => ka.isDark
      ? Color.lerp(ka.surface, ka.surfaceRaised, 0.6)!
      : ka.surfaceRaised;
}

/// Where a halftone field is densest and how it falls away.
@immutable
class Halftone {
  const Halftone({
    required this.color,
    this.origin = Alignment.topRight,
    this.spacing = 9,
    this.dot = 3.4,
    this.reach = 0.75,
  });

  final Color color;

  /// The corner (or point) the dots are biggest at.
  final Alignment origin;

  /// Distance between dot centres.
  final double spacing;

  /// The largest dot's radius.
  final double dot;

  /// How far the field reaches, as a share of the area's shorter side.
  final double reach;

  @override
  bool operator ==(Object other) =>
      other is Halftone &&
      other.color == color &&
      other.origin == origin &&
      other.spacing == spacing &&
      other.dot == dot &&
      other.reach == reach;

  @override
  int get hashCode => Object.hash(color, origin, spacing, dot, reach);

  /// Paints the field into [size] (clip first for a shaped area).
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final centre = origin.alongSize(size);
    final far = size.shortestSide * reach;
    final paint = Paint()..color = color;
    final rowStep = spacing * 0.866;
    var row = 0;
    for (var y = 0.0; y <= size.height + spacing; y += rowStep, row++) {
      final shift = row.isOdd ? spacing / 2 : 0.0;
      for (var x = -shift; x <= size.width + spacing; x += spacing) {
        final d = (Offset(x, y) - centre).distance / far;
        final r = dot * (1 - d);
        if (r < 0.4) continue;
        canvas.drawCircle(Offset(x, y), r, paint);
      }
    }
  }
}

/// A field of halftone dots (Ben-Day dots), biggest at its origin and
/// shrinking to nothing.
class HalftoneField extends StatelessWidget {
  const HalftoneField({super.key, required this.halftone});

  final Halftone halftone;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      painter: _HalftonePainter(halftone),
      child: const SizedBox.expand(),
    ),
  );
}

class _HalftonePainter extends CustomPainter {
  _HalftonePainter(this.h);

  final Halftone h;

  @override
  void paint(Canvas canvas, Size size) => h.paint(canvas, size);

  @override
  bool shouldRepaint(_HalftonePainter old) => old.h != h;
}

/// A hand-inked panel outline: a rounded quadrilateral whose corners sit
/// a point or two off true (seeded, so a panel keeps its shape), inset by
/// half the stroke so the line stays inside the box.
Path inkPath(
  Size size, {
  double inset = 0,
  double radius = 10,
  double wobble = 1.4,
  int seed = 0,
}) {
  final rnd = math.Random(seed);
  double j() => wobble <= 0 ? 0 : rnd.nextDouble() * wobble;
  final w = size.width, h = size.height;
  final pts = [
    Offset(inset + j(), inset + j()),
    Offset(w - inset - j(), inset + j()),
    Offset(w - inset - j(), h - inset - j()),
    Offset(inset + j(), h - inset - j()),
  ];
  return roundedPolygon(pts, radius);
}

/// A closed polygon through [pts] with its corners rounded by [radius].
Path roundedPolygon(List<Offset> pts, double radius) {
  final path = Path();
  final n = pts.length;
  for (var i = 0; i < n; i++) {
    final p = pts[i];
    final prev = pts[(i + n - 1) % n];
    final next = pts[(i + 1) % n];
    final toPrev = prev - p, toNext = next - p;
    final r = math.max(
      0.0,
      math.min(radius, math.min(toPrev.distance, toNext.distance) / 2),
    );
    final a = p + toPrev / math.max(toPrev.distance, 0.001) * r;
    final b = p + toNext / math.max(toNext.distance, 0.001) * r;
    if (i == 0) {
      path.moveTo(a.dx, a.dy);
    } else {
      path.lineTo(a.dx, a.dy);
    }
    path.quadraticBezierTo(p.dx, p.dy, b.dx, b.dy);
  }
  return path..close();
}

/// A comic panel: paper inside a thick, slightly hand-drawn ink line,
/// sitting on a hard, unblurred shadow. Optionally a halftone field in a
/// corner, clipped to the panel.
class InkPanel extends StatelessWidget {
  const InkPanel({
    super.key,
    required this.child,
    required this.fill,
    required this.line,
    this.shadow,
    this.lineWidth = 2.5,
    this.radius = 10,
    this.offset = const Offset(4, 4),
    this.wobble = 1.4,
    this.seed = 0,
    this.halftone,
    this.padding = EdgeInsets.zero,
    this.lineOnTop = false,
  });

  final Widget child;
  final Color fill;
  final Color line;

  /// Ink the line over the content (for content clipped to the panel)
  /// rather than under it (content that runs past the edge, such as a
  /// sideways scroller, then passes over the line, not under it).
  final bool lineOnTop;

  /// The hard shadow's colour; null = no shadow.
  final Color? shadow;
  final double lineWidth;
  final double radius;
  final Offset offset;
  final double wobble;
  final int seed;
  final Halftone? halftone;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _PanelBackPainter(
      fill: fill,
      shadow: shadow,
      offset: offset,
      radius: radius,
      wobble: wobble,
      seed: seed,
      inset: lineWidth / 2,
      halftone: halftone,
      line: lineOnTop ? null : line,
      lineWidth: lineWidth,
    ),
    foregroundPainter: lineWidth <= 0 || !lineOnTop
        ? null
        : _PanelLinePainter(
            line: line,
            width: lineWidth,
            radius: radius,
            wobble: wobble,
            seed: seed,
          ),
    child: Padding(padding: padding, child: child),
  );
}

class _PanelBackPainter extends CustomPainter {
  _PanelBackPainter({
    required this.fill,
    required this.shadow,
    required this.offset,
    required this.radius,
    required this.wobble,
    required this.seed,
    required this.inset,
    required this.halftone,
    required this.line,
    required this.lineWidth,
  });

  final Color? line;
  final double lineWidth;
  final Color fill;
  final Color? shadow;
  final Offset offset;
  final double radius;
  final double wobble;
  final int seed;
  final double inset;
  final Halftone? halftone;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final path = inkPath(
      size,
      inset: inset,
      radius: radius,
      wobble: wobble,
      seed: seed,
    );
    if (shadow != null && offset != Offset.zero) {
      canvas.drawPath(path.shift(offset), Paint()..color = shadow!);
    }
    canvas.drawPath(path, Paint()..color = fill);
    if (halftone != null) {
      canvas.save();
      canvas.clipPath(path);
      halftone!.paint(canvas, size);
      canvas.restore();
    }
    if (line != null && lineWidth > 0) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = lineWidth
          ..strokeJoin = StrokeJoin.round
          ..color = line!,
      );
    }
  }

  @override
  bool shouldRepaint(_PanelBackPainter old) =>
      old.fill != fill ||
      old.shadow != shadow ||
      old.offset != offset ||
      old.radius != radius ||
      old.wobble != wobble ||
      old.seed != seed ||
      old.inset != inset ||
      old.halftone != halftone ||
      old.line != line ||
      old.lineWidth != lineWidth;
}

class _PanelLinePainter extends CustomPainter {
  _PanelLinePainter({
    required this.line,
    required this.width,
    required this.radius,
    required this.wobble,
    required this.seed,
  });

  final Color line;
  final double width;
  final double radius;
  final double wobble;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawPath(
      inkPath(
        size,
        inset: width / 2,
        radius: radius,
        wobble: wobble,
        seed: seed,
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(_PanelLinePainter old) =>
      old.line != line ||
      old.width != width ||
      old.radius != radius ||
      old.wobble != wobble ||
      old.seed != seed;
}

/// A brush stroke: an ink line that swells in the middle and tapers to
/// nothing at both ends (a divider that is drawn, not ruled).
class BrushStroke extends StatelessWidget {
  const BrushStroke({
    super.key,
    required this.color,
    this.weight = 2,
    this.height,
  });

  final Color color;
  final double weight;
  final double? height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: height ?? weight + 2,
      width: double.infinity,
      child: CustomPaint(
        painter: _BrushPainter(color: color, weight: weight),
      ),
    ),
  );
}

class _BrushPainter extends CustomPainter {
  _BrushPainter({required this.color, required this.weight});

  final Color color;
  final double weight;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final y = size.height / 2;
    final w = size.width;
    final t = weight;
    final path = Path()
      ..moveTo(0, y)
      ..cubicTo(w * 0.18, y - t, w * 0.82, y - t * 0.8, w, y + 0.2)
      ..cubicTo(w * 0.8, y + t * 0.7, w * 0.2, y + t, 0, y)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BrushPainter old) =>
      old.color != color || old.weight != weight;
}

/// A speech bubble: a rounded body with a tail pointing down from its
/// lower edge (at [tailAt] across the width), filled and inked.
class BubblePainter extends CustomPainter {
  BubblePainter({
    required this.fill,
    required this.line,
    this.lineWidth = 2.5,
    this.tail = 10,
    this.tailAt = 0.3,
    this.radius,
    this.shadow,
    this.shadowOffset = const Offset(3, 3),
    this.rtl = false,
  });

  final Color fill;
  final Color line;
  final double lineWidth;

  /// How far the tail reaches below the body.
  final double tail;

  /// Where the tail leaves the body, 0 – 1 from the leading edge.
  final double tailAt;

  /// The body's corner radius (null: half its height, an oval capsule).
  final double? radius;
  final Color? shadow;
  final Offset shadowOffset;
  final bool rtl;

  /// The bubble's outline for a body of [size] (the tail hangs below it).
  Path outline(Size size) {
    final i = lineWidth / 2;
    final body = Rect.fromLTWH(i, i, size.width - i * 2, size.height - i * 2);
    final r = radius ?? body.height / 2;
    final bodyPath = Path()
      ..addRRect(RRect.fromRectAndRadius(body, Radius.circular(r)));
    if (tail <= 0) return bodyPath;
    final at = rtl ? 1 - tailAt : tailAt;
    final x = body.left + body.width * at;
    final base = math.min(16.0, body.width * 0.22);
    final dir = rtl ? 1.0 : -1.0;
    final tailPath = Path()
      ..moveTo(x - base / 2, body.bottom - r * 0.4)
      ..lineTo(x + base / 2, body.bottom - r * 0.4)
      ..lineTo(x + dir * base * 0.55, body.bottom + tail)
      ..close();
    return Path.combine(PathOperation.union, bodyPath, tailPath);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final path = outline(size);
    if (shadow != null) {
      canvas.drawPath(path.shift(shadowOffset), Paint()..color = shadow!);
    }
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lineWidth
        ..strokeJoin = StrokeJoin.round
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(BubblePainter old) =>
      old.fill != fill ||
      old.line != line ||
      old.lineWidth != lineWidth ||
      old.tail != tail ||
      old.tailAt != tailAt ||
      old.radius != radius ||
      old.shadow != shadow ||
      old.shadowOffset != shadowOffset ||
      old.rtl != rtl;
}

/// A burst of halftone dots flying out from a centre ([t] 0 → 1): two
/// rings of dots that travel outward and shrink away. Dots, not stars.
class DotBurstPainter extends CustomPainter {
  DotBurstPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final c = size.center(Offset.zero);
    final base = math.min(size.width, size.height) * 0.42;
    final paint = Paint()..color = color;
    final ease = Curves.easeOutCubic.transform(t);
    for (var ring = 0; ring < 2; ring++) {
      const n = 12;
      final reach = base + ease * (18 + ring * 14);
      final r = (ring == 0 ? 3.2 : 2.2) * (1 - t);
      if (r < 0.3) continue;
      for (var i = 0; i < n; i++) {
        final a = (i + ring * 0.5) * 2 * math.pi / n;
        // Wider than tall, like the bubble it bursts from.
        final p = c + Offset(math.cos(a) * reach * 1.25, math.sin(a) * reach);
        canvas.drawCircle(p, r, paint);
      }
    }
  }

  @override
  bool shouldRepaint(DotBurstPainter old) => old.t != t || old.color != color;
}

/// A little caption box (yellowed stock, inked edge, a hard shadow),
/// tilted a touch: the comic's way of saying where and when.
class CaptionBox extends StatelessWidget {
  const CaptionBox({
    super.key,
    required this.child,
    this.angle = -0.03,
    this.fill,
    this.padding = const EdgeInsets.symmetric(
      horizontal: KaSpace.s + 2,
      vertical: KaSpace.xs,
    ),
    this.lineWidth = 2,
    this.offset = const Offset(2.5, 2.5),
  });

  final Widget child;
  final double angle;
  final Color? fill;
  final EdgeInsetsGeometry padding;
  final double lineWidth;
  final Offset offset;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Transform.rotate(
      angle: angle,
      child: InkPanel(
        fill: fill ?? KcInk.stock(ka),
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        lineWidth: lineWidth,
        offset: offset,
        radius: 4,
        wobble: 0.8,
        seed: 7,
        padding: padding,
        child: child,
      ),
    );
  }
}
