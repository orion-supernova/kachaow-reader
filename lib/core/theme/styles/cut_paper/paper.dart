import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ka_theme.dart';
import '../../ka_tokens.dart';

/// The paper stocks of Cut Paper, all mixed from the theme's own colours
/// so every theme gets its own box of paper.
///
///  * [card]: the plain sheet (cards, sheets).
///  * [blush]: a tint of the accent.
///  * [slate]: a tint of ink, a grey kraft.
///  * [deep]: a stronger accent stock for backing sheets.
///
/// Shadows are never blurred: [shadowOn] is the paper underneath a shade
/// darker, at full opacity.
@immutable
class PaperStocks {
  const PaperStocks(this.ka);

  final KaTheme ka;

  bool get _dark => ka.isDark;

  /// The plain sheet laid on the page.
  Color get card =>
      _dark ? Color.lerp(ka.surfaceRaised, ka.ink, 0.035)! : ka.surfaceRaised;

  /// A tint of the accent.
  Color get blush => Color.lerp(card, ka.accent, _dark ? 0.15 : 0.11)!;

  /// A tint of ink: grey kraft.
  Color get slate => Color.lerp(card, ka.ink, _dark ? 0.08 : 0.065)!;

  /// A plain stock a little off the page (the back board of the tab strip).
  Color get board => _dark
      ? Color.lerp(ka.canvas, ka.surfaceRaised, 0.55)!
      : Color.lerp(ka.canvas, ka.ink, 0.035)!;

  /// A stronger accent stock for sheets peeking from behind.
  Color get deep => Color.lerp(card, ka.accent, _dark ? 0.42 : 0.38)!;

  /// A stock in [tone] (a cover's colour) for a backing sheet.
  Color toned(Color tone, {double amount = 0.4}) =>
      Color.lerp(card, tone, _dark ? amount * 0.9 : amount)!;

  /// A recess cut into the paper: tracks, search slots, idle fields.
  Color get recess => _dark
      ? Color.lerp(ka.canvas, Colors.black, 0.32)!
      : Color.lerp(ka.canvas, ka.ink, 0.075)!;

  /// The darker shadow edge of a cut recess.
  Color get recessEdge => _dark
      ? Color.lerp(ka.canvas, Colors.black, 0.62)!
      : Color.lerp(ka.canvas, ka.ink, 0.17)!;

  /// The hard shadow a sheet throws on paper of colour [under].
  Color shadowOn(Color under) => _dark
      ? Color.lerp(under, Colors.black, 0.62)!
      : Color.lerp(under, ka.ink, 0.15)!;

  /// The hard shadow under a solid colour [fill] (an accent ticket).
  Color shadowOfFill(Color fill) => _dark
      ? Color.lerp(fill, Colors.black, 0.5)!
      : Color.lerp(fill, Colors.black, 0.32)!;

  /// The cut edge of a sheet of [stock]: its thickness, catching shade.
  Color edgeOf(Color stock) => _dark
      ? Color.lerp(stock, Colors.black, 0.5)!
      : Color.lerp(stock, ka.ink, 0.2)!;

  /// One hard, unblurred shadow.
  static List<BoxShadow> hard(
    Color color, [
    Offset offset = const Offset(0, 3),
  ]) => [BoxShadow(color: color, offset: offset)];
}

/// Which corner of a card the scissors took off.
enum PaperCorner { topLeft, topRight, bottomRight, bottomLeft }

/// A card with small round corners and one corner cut off on the diagonal
/// (a ticket's notch).
class CutCornerBorder extends ShapeBorder {
  const CutCornerBorder({
    this.radius = 6,
    this.cut = 12,
    this.corner = PaperCorner.topRight,
  });

  final double radius;
  final double cut;
  final PaperCorner corner;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    // The notch keeps its side of the card in right-to-left layouts too.
    var c = corner;
    if (textDirection == TextDirection.rtl) {
      c = switch (c) {
        PaperCorner.topLeft => PaperCorner.topRight,
        PaperCorner.topRight => PaperCorner.topLeft,
        PaperCorner.bottomRight => PaperCorner.bottomLeft,
        PaperCorner.bottomLeft => PaperCorner.bottomRight,
      };
    }
    return cutCornerPath(rect, radius: radius, cut: cut, corner: c);
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  ShapeBorder scale(double t) =>
      CutCornerBorder(radius: radius * t, cut: cut * t, corner: corner);

  @override
  bool operator ==(Object other) =>
      other is CutCornerBorder &&
      other.radius == radius &&
      other.cut == cut &&
      other.corner == corner;

  @override
  int get hashCode => Object.hash(radius, cut, corner);
}

/// [rect] with round corners of [radius], except [corner], cut straight
/// across [cut] points from its tip.
Path cutCornerPath(
  Rect rect, {
  required double radius,
  required double cut,
  PaperCorner? corner,
}) {
  final maxR = math.min(rect.width, rect.height) / 2;
  final r = math.min(radius, maxR);
  final k = math.min(cut, maxR);
  final l = rect.left, t = rect.top, ri = rect.right, b = rect.bottom;
  final p = Path();
  // Top-left.
  if (corner == PaperCorner.topLeft) {
    p.moveTo(l, t + k);
    p.lineTo(l + k, t);
  } else {
    p.moveTo(l, t + r);
    p.arcToPoint(Offset(l + r, t), radius: Radius.circular(r));
  }
  // Top-right.
  if (corner == PaperCorner.topRight) {
    p.lineTo(ri - k, t);
    p.lineTo(ri, t + k);
  } else {
    p.lineTo(ri - r, t);
    p.arcToPoint(Offset(ri, t + r), radius: Radius.circular(r));
  }
  // Bottom-right.
  if (corner == PaperCorner.bottomRight) {
    p.lineTo(ri, b - k);
    p.lineTo(ri - k, b);
  } else {
    p.lineTo(ri, b - r);
    p.arcToPoint(Offset(ri - r, b), radius: Radius.circular(r));
  }
  // Bottom-left.
  if (corner == PaperCorner.bottomLeft) {
    p.lineTo(l + k, b);
    p.lineTo(l, b - k);
  } else {
    p.lineTo(l + r, b);
    p.arcToPoint(Offset(l, b - r), radius: Radius.circular(r));
  }
  p.close();
  return p;
}

/// A hand-cut edge: a few long scissor strokes, each a little off the
/// straight, never torn. The same edge for a given [seed].
class HandCut {
  HandCut._();

  static final Map<int, List<(double, double)>> _cache = {};

  /// Scissor stops along an edge for [seed]: (fraction of a 100pt step
  /// length, 0…1 depth). Long, uneven strokes.
  static List<(double, double)> _stops(int seed) =>
      _cache.putIfAbsent(seed, () {
        var s = seed * 7919 + 17;
        double next() {
          s = (s * 1103515245 + 12345) & 0x7fffffff;
          return s / 0x7fffffff;
        }

        final out = <(double, double)>[];
        for (var i = 0; i < 64; i++) {
          out.add((0.45 + next() * 0.75, next()));
        }
        return out;
      });

  /// The edge's depth (0…[depth]) at stops across [width], starting at x 0.
  static List<Offset> edge(
    double width, {
    required int seed,
    double depth = 3,
    double stroke = 70,
  }) {
    final stops = _stops(seed);
    final pts = <Offset>[Offset(0, depth * stops.last.$2)];
    var x = 0.0;
    var i = 0;
    while (x < width) {
      final (len, d) = stops[i % stops.length];
      x = math.min(width, x + stroke * len);
      pts.add(Offset(x, depth * d));
      i++;
    }
    return pts;
  }

  /// A rect whose [top] (or bottom) edge is hand cut, [depth] deep, inside
  /// [size]. The other edges are straight.
  static Path rect(
    Size size, {
    required int seed,
    bool top = true,
    double depth = 3,
    double stroke = 70,
    double dy = 0,
  }) {
    final e = edge(size.width, seed: seed, depth: depth, stroke: stroke);
    final p = Path();
    if (top) {
      p.moveTo(0, size.height);
      for (final o in e) {
        p.lineTo(o.dx, o.dy + dy);
      }
      p
        ..lineTo(size.width, size.height)
        ..close();
    } else {
      p.moveTo(0, 0);
      p.lineTo(size.width, 0);
      for (final o in e.reversed) {
        p.lineTo(o.dx, size.height - o.dy + dy);
      }
      p.close();
    }
    return p;
  }
}

/// A sheet of paper with a hand-cut [top] (or bottom) edge and its
/// darker cut edge showing a point and a half beyond it.
class HandCutPainter extends CustomPainter {
  HandCutPainter({
    required this.color,
    required this.edge,
    required this.seed,
    this.top = true,
    this.depth = 3,
    this.edgeWidth = 1.5,
    this.stroke = 70,
  });

  final Color color;
  final Color edge;
  final int seed;
  final bool top;
  final double depth;
  final double edgeWidth;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final shift = top ? -edgeWidth : edgeWidth;
    canvas.drawPath(
      HandCut.rect(
        size,
        seed: seed,
        top: top,
        depth: depth,
        stroke: stroke,
        dy: shift,
      ),
      Paint()..color = edge,
    );
    canvas.drawPath(
      HandCut.rect(size, seed: seed, top: top, depth: depth, stroke: stroke),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(HandCutPainter old) =>
      old.color != color ||
      old.edge != edge ||
      old.seed != seed ||
      old.top != top ||
      old.depth != depth ||
      old.edgeWidth != edgeWidth ||
      old.stroke != stroke;
}

/// Clips to a hand-cut top edge.
class HandCutClipper extends CustomClipper<Path> {
  const HandCutClipper({required this.seed, this.depth = 3, this.stroke = 70});

  final int seed;
  final double depth;
  final double stroke;

  @override
  Path getClip(Size size) =>
      HandCut.rect(size, seed: seed, depth: depth, stroke: stroke);

  @override
  bool shouldReclip(HandCutClipper old) =>
      old.seed != seed || old.depth != depth || old.stroke != stroke;
}

/// A card laid down as it appears: it lands from a tilt and a few points
/// above, and settles flat. Once, when it is built; never under reduce
/// motion.
class PaperSettle extends StatelessWidget {
  const PaperSettle({super.key, required this.child, this.turn = 0.022});

  final Widget child;

  /// The tilt it lands from, in radians.
  final double turn;

  @override
  Widget build(BuildContext context) {
    final d = KaMotion.duration(context, KaMotion.slow);
    if (d == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: d,
      curve: KaTheme.of(context).tokens.motion.glide,
      child: child,
      builder: (context, t, child) {
        final u = 1 - t;
        return Transform.translate(
          offset: Offset(0, -7 * u),
          child: Transform.rotate(angle: turn * u, child: child),
        );
      },
    );
  }
}
