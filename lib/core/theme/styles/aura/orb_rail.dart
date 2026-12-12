import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../ka_skin.dart';
import '../../ka_theme.dart';
import '../../ka_tokens.dart';
import 'aura_glass.dart';

/// The orb rail: Aura's tab bar. A short floating row of round glass
/// orbs, each a tab (its glyph over its name). The current one holds a
/// drop of glowing light; change tabs and the light flows to the new orb
/// as a liquid drop: its head leaves first, the tail stretches after it
/// in a metaball neck across the gap, and the two merge again inside the
/// new orb. Under reduce motion the light simply moves.
///
/// One `BackdropFilter`, clipped to the union of the orbs, frosts the
/// content beneath; the light, the glass and the rims are painted.
class AuraOrbRail extends StatefulWidget {
  const AuraOrbRail({
    super.key,
    required this.spec,
    required this.orb,
    required this.gap,
  });

  final KaNavBarSpec spec;

  /// An orb's diameter.
  final double orb;

  /// The space between two orbs.
  final double gap;

  @override
  State<AuraOrbRail> createState() => _AuraOrbRailState();
}

class _AuraOrbRailState extends State<AuraOrbRail>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flow = AnimationController(
    vsync: this,
    value: 1,
  );
  late double _from = widget.spec.selectedIndex.toDouble();
  late double _to = _from;

  @override
  void didUpdateWidget(AuraOrbRail old) {
    super.didUpdateWidget(old);
    final next = widget.spec.selectedIndex.toDouble();
    if (next == _to) return;
    // A second tap mid-flow starts from where the head is now.
    _from = _flow.isAnimating ? _head : _to;
    _to = next;
    final d = KaMotion.duration(context, const Duration(milliseconds: 560));
    if (d == Duration.zero) {
      _flow.value = 1;
    } else {
      _flow
        ..duration = d
        ..forward(from: 0);
    }
  }

  // The head leaves first and arrives early; the tail lingers, then
  // catches up. Both land without overshoot.
  static const Curve _headCurve = Cubic(0.45, 0, 0.15, 1);
  static const Curve _tailCurve = Cubic(0.7, 0, 0.3, 1);

  double get _head => _from + (_to - _from) * _headCurve.transform(_flow.value);

  /// The tail never lags more than half a slot behind the head, so the
  /// drop stretches but never tears in two.
  double get _tail {
    final raw = _from + (_to - _from) * _tailCurve.transform(_flow.value);
    final h = _head;
    final lag = (h - raw).clamp(-0.5, 0.5);
    return h - lag;
  }

  /// How much of the light is in orb [i] (0 – 1): the face turns white as
  /// the drop arrives, so a label is never white on bare glass.
  double _lit(int i) {
    if (!_flow.isAnimating) return i == _to ? 1 : 0;
    final d = (_head - i).abs();
    return (1 - d * 1.6).clamp(0.0, 1.0);
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final s = widget.spec;
    final n = s.items.length;
    final d = widget.orb;
    final slot = d + widget.gap;
    final width = slot * n;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    double cx(double i) => rtl ? width - slot * (i + 0.5) : slot * (i + 0.5);
    final centers = [
      for (var i = 0; i < n; i++) Offset(cx(i.toDouble()), d / 2),
    ];
    final r = d / 2;

    final glass = ClipPath(
      clipper: _OrbsClipper(centers: centers, radius: r),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: AuraGlass.blur,
          sigmaY: AuraGlass.blur,
        ),
        child: CustomPaint(
          painter: _OrbGlassPainter(
            centers: centers,
            radius: r,
            fill: AuraGlass.frost(ka, opacity: ka.isDark ? 0.62 : 0.7),
            dark: ka.isDark,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );

    return SizedBox(
      width: width,
      height: d,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // A soft shadow round each orb, outside the glass only.
          Positioned.fill(
            child: CustomPaint(
              painter: _OrbShadowPainter(
                centers: centers,
                radius: r,
                alpha: (ka.isDark ? 0.5 : 0.14) * ka.tokens.depth.shadow,
              ),
            ),
          ),
          Positioned.fill(child: glass),
          // The light, flowing between the orbs.
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _flow,
                builder: (context, _) => CustomPaint(
                  painter: _LightDropPainter(
                    head: Offset(cx(_head), d / 2),
                    tail: Offset(cx(_tail), d / 2),
                    travel: _flow.isAnimating
                        ? math.sin(math.pi * _flow.value)
                        : 0,
                    radius: r - 3.5,
                    fill: ka.accentFill,
                    glow: AuraGlass.glowTone(ka.accent, ka),
                    dark: ka.isDark,
                  ),
                ),
              ),
            ),
          ),
          // Glass edges over everything: the light sits *inside* the orb.
          Positioned.fill(
            child: CustomPaint(
              painter: _OrbRimPainter(
                centers: centers,
                radius: r,
                dark: ka.isDark,
              ),
            ),
          ),
          Row(
            children: [
              for (final (i, item) in s.items.indexed)
                SizedBox(
                  width: slot,
                  height: d,
                  child: s.tab(
                    i,
                    AnimatedBuilder(
                      animation: _flow,
                      builder: (context, _) => _OrbFace(
                        item: item,
                        selected: i == s.selectedIndex,
                        lit: _lit(i),
                        textScale: s.textScale,
                        diameter: d,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A tab's face: the glyph over its name, white inside the light, muted
/// ink on the glass.
class _OrbFace extends StatelessWidget {
  const _OrbFace({
    required this.item,
    required this.selected,
    required this.lit,
    required this.textScale,
    required this.diameter,
  });

  final KaNavItem item;
  final bool selected;

  /// How much of the light is behind the face (0 – 1).
  final double lit;
  final TextScaler textScale;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = Color.lerp(ka.inkMuted, Colors.white, lit)!;
    return Center(
      child: SizedBox(
        width: diameter - 10,
        height: diameter - 10,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? item.activeIcon : item.icon,
              size: 22,
              color: color,
            ),
            const SizedBox(height: 2),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  textScaler: textScale,
                  style: ka.ui(
                    size: 11,
                    weight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Path _orbs(List<Offset> centers, double r) {
  final p = Path();
  for (final c in centers) {
    p.addOval(Rect.fromCircle(center: c, radius: r));
  }
  return p;
}

class _OrbsClipper extends CustomClipper<Path> {
  _OrbsClipper({required this.centers, required this.radius});

  final List<Offset> centers;
  final double radius;

  @override
  Path getClip(Size size) => _orbs(centers, radius);

  @override
  bool shouldReclip(_OrbsClipper old) =>
      old.radius != radius || !_sameCenters(old.centers, centers);
}

bool _sameCenters(List<Offset> a, List<Offset> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The frost's tint and a sheen: lighter toward the top of each orb.
class _OrbGlassPainter extends CustomPainter {
  _OrbGlassPainter({
    required this.centers,
    required this.radius,
    required this.fill,
    required this.dark,
  });

  final List<Offset> centers;
  final double radius;
  final Color fill;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final c in centers) {
      final rect = Rect.fromCircle(center: c, radius: radius);
      canvas.drawOval(rect, Paint()..color = fill);
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.75),
            radius: 0.9,
            colors: [
              Colors.white.withValues(alpha: dark ? 0.1 : 0.45),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbGlassPainter old) =>
      old.radius != radius ||
      old.fill != fill ||
      old.dark != dark ||
      !_sameCenters(old.centers, centers);
}

/// Each orb's soft shadow, cut away where the glass is (so it never
/// greys the glass from beneath).
class _OrbShadowPainter extends CustomPainter {
  _OrbShadowPainter({
    required this.centers,
    required this.radius,
    required this.alpha,
  });

  final List<Offset> centers;
  final double radius;
  final double alpha;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0) return;
    final glass = _orbs(centers, radius);
    final room = Path()
      ..addRect((Offset.zero & size).inflate(radius * 2))
      ..addPath(glass, Offset.zero)
      ..fillType = PathFillType.evenOdd;
    canvas.save();
    canvas.clipPath(room);
    final paint = Paint()
      ..color = Colors.black.withValues(alpha: alpha.clamp(0.0, 1.0))
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    for (final c in centers) {
      canvas.drawCircle(c + const Offset(0, 6), radius - 2, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OrbShadowPainter old) =>
      old.radius != radius ||
      old.alpha != alpha ||
      !_sameCenters(old.centers, centers);
}

/// The orbs' glass edges: bright where they face up, almost gone below.
class _OrbRimPainter extends CustomPainter {
  _OrbRimPainter({
    required this.centers,
    required this.radius,
    required this.dark,
  });

  final List<Offset> centers;
  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    for (final c in centers) {
      final rect = Rect.fromCircle(center: c, radius: radius - 0.5);
      canvas.drawOval(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: dark ? 0.3 : 0.95),
              (dark ? Colors.white : Colors.black).withValues(
                alpha: dark ? 0.05 : 0.06,
              ),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_OrbRimPainter old) =>
      old.radius != radius ||
      old.dark != dark ||
      !_sameCenters(old.centers, centers);
}

/// The drop of light: a head and a tail circle joined by a metaball neck
/// while it travels, one round light at rest. Filled with the accent
/// (white text on it keeps AA: the fill is `accentFill`), lit from the
/// top, haloed by its own glow.
class _LightDropPainter extends CustomPainter {
  _LightDropPainter({
    required this.head,
    required this.tail,
    required this.travel,
    required this.radius,
    required this.fill,
    required this.glow,
    required this.dark,
  });

  final Offset head;
  final Offset tail;

  /// 0 at rest, 1 mid-flight: the drop thins as it stretches.
  final double travel;
  final double radius;
  final Color fill;
  final Color glow;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rh = radius * (1 - 0.3 * travel);
    final rt = radius * (1 - 0.55 * travel);
    var path = Path()..addOval(Rect.fromCircle(center: head, radius: rh));
    if ((head - tail).distance > 0.5) {
      path = Path.combine(
        PathOperation.union,
        path,
        Path()..addOval(Rect.fromCircle(center: tail, radius: rt)),
      );
      final neck = _metaball(head, rh, tail, rt);
      if (neck != null) path = Path.combine(PathOperation.union, path, neck);
    }

    // The halo.
    canvas.drawPath(
      path,
      Paint()
        ..color = glow.withValues(alpha: dark ? 0.55 : 0.38)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
    );
    final bounds = path.getBounds();
    final lit = Color.lerp(fill, Colors.white, 0.3)!;
    final deep = Color.lerp(fill, Colors.black, 0.12)!;
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lit, fill, deep],
          stops: const [0, 0.42, 1],
        ).createShader(bounds),
    );
    // A specular glint near the head's top edge: the light is liquid.
    final glint = Rect.fromCenter(
      center: head + Offset(-rh * 0.25, -rh * 0.62),
      width: rh * 0.9,
      height: rh * 0.34,
    );
    canvas.drawOval(
      glint,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.42),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glint),
    );
  }

  /// The neck between two circles (Hiroyuki Sato's metaball construction):
  /// tangent points on each circle, joined by curves whose handles shrink
  /// as the circles part. Null when they are one or too far apart.
  static Path? _metaball(Offset c1, double r1, Offset c2, double r2) {
    const v = 0.5, handle = 2.4;
    final d = (c2 - c1).distance;
    final maxDist = r1 + r2 * 2.6;
    if (r1 <= 0 || r2 <= 0 || d > maxDist || d <= (r1 - r2).abs() + 0.5) {
      return null;
    }
    var u1 = 0.0, u2 = 0.0;
    if (d < r1 + r2) {
      u1 = math.acos(((r1 * r1 + d * d - r2 * r2) / (2 * r1 * d)).clamp(-1, 1));
      u2 = math.acos(((r2 * r2 + d * d - r1 * r1) / (2 * r2 * d)).clamp(-1, 1));
    }
    final between = math.atan2(c2.dy - c1.dy, c2.dx - c1.dx);
    final spread = math.acos(((r1 - r2) / d).clamp(-1, 1));
    final a1 = between + u1 + (spread - u1) * v;
    final a2 = between - u1 - (spread - u1) * v;
    final a3 = between + math.pi - u2 - (math.pi - u2 - spread) * v;
    final a4 = between - math.pi + u2 + (math.pi - u2 - spread) * v;
    Offset polar(Offset c, double a, double r) =>
        c + Offset(math.cos(a) * r, math.sin(a) * r);
    final p1 = polar(c1, a1, r1);
    final p2 = polar(c1, a2, r1);
    final p3 = polar(c2, a3, r2);
    final p4 = polar(c2, a4, r2);
    final total = r1 + r2;
    final d2 =
        math.min(v * handle, (p1 - p3).distance / total) *
        math.min(1, d * 2 / total);
    final h1 = polar(p1, a1 - math.pi / 2, r1 * d2);
    final h2 = polar(p2, a2 + math.pi / 2, r1 * d2);
    final h3 = polar(p3, a3 + math.pi / 2, r2 * d2);
    final h4 = polar(p4, a4 - math.pi / 2, r2 * d2);
    return Path()
      ..moveTo(p1.dx, p1.dy)
      ..cubicTo(h1.dx, h1.dy, h3.dx, h3.dy, p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..cubicTo(h4.dx, h4.dy, h2.dx, h2.dy, p2.dx, p2.dy)
      ..close();
  }

  @override
  bool shouldRepaint(_LightDropPainter old) =>
      old.head != head ||
      old.tail != tail ||
      old.travel != travel ||
      old.radius != radius ||
      old.fill != fill ||
      old.glow != glow ||
      old.dark != dark;
}
