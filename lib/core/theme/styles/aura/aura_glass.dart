import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../ka_skin.dart';
import '../../ka_theme.dart';
import '../../ka_tokens.dart';

/// Aura's materials: glass, frost and light.
///
/// Cost rules (the style must stay smooth on long lists):
///  * real blur ([AuraFrost], a `BackdropFilter`) only on chrome that sits
///    over moving content and appears once per screen: the tab rail, the
///    compact page bar, sheets, dialogs, popovers and the reader's bands;
///  * cards, rows, fields and toasts are *painted* glass ([AuraGlassBox]):
///    a pale wash, a vertical sheen and a bright top edge, no blur, so a
///    scrolling list never pays for a filter per item;
///  * light fields are plain radial gradients behind a `RepaintBoundary`;
///    the only ambient motion (the page aurora) repaints at a dozen frames
///    a second, stops once it has scrolled away and never runs under
///    reduce motion or in the reader.
abstract final class AuraGlass {
  /// The blur behind frosted chrome.
  static const double blur = 24;

  /// Glass laid on the page: the wash at its top and bottom edges.
  static (Color top, Color bottom) wash(KaTheme ka, {bool raised = false}) {
    if (ka.isDark) {
      final a = raised ? 0.055 : 0.075;
      return (
        Colors.white.withValues(alpha: a + 0.03),
        Colors.white.withValues(alpha: a - 0.025),
      );
    }
    if (raised) {
      // Milk glass inside a milk-glass sheet would vanish: a faint ink
      // well instead.
      return (ka.ink.withValues(alpha: 0.04), ka.ink.withValues(alpha: 0.055));
    }
    return (
      Color.alphaBlend(Colors.white.withValues(alpha: 0.82), ka.canvas),
      Color.alphaBlend(Colors.white.withValues(alpha: 0.55), ka.canvas),
    );
  }

  /// The frosted tint over blurred content (sheets, bars, the rail).
  static Color frost(KaTheme ka, {Color? base, double? opacity}) {
    final c = base ?? (ka.isDark ? ka.surface : ka.surfaceRaised);
    return c.withValues(alpha: opacity ?? (ka.isDark ? 0.74 : 0.78));
  }

  /// The light's companion hue: the tone turned a little round the wheel
  /// (a red cover pools with magenta, a green one with teal, a blue one
  /// with violet), so the aurora is two colours of one light, never a
  /// rainbow.
  static Color companion(Color tone) {
    final hsl = HSLColor.fromColor(tone);
    if (hsl.saturation < 0.12) {
      // A grey or cream cover: a cool, quiet partner.
      return hsl.withSaturation(0.4).withHue(225).toColor();
    }
    final h = hsl.hue;
    // Greens and blues lean cooler (green → teal, blue → violet); reds,
    // ambers and violets lean round toward magenta.
    final turned = h >= 70 && h < 250 ? h + 52 : h - 48;
    return hsl.withHue((turned + 360) % 360).toColor();
  }

  /// A tone fitted to glow on [ka]'s canvas: bright enough to read as
  /// light on dark glass, soft enough to stay a wash on milk glass.
  static Color glowTone(Color tone, KaTheme ka) {
    final hsl = HSLColor.fromColor(tone);
    final l = ka.isDark
        ? hsl.lightness.clamp(0.42, 0.62)
        : hsl.lightness.clamp(0.5, 0.7);
    final s = math.max(hsl.saturation, 0.45);
    return hsl.withLightness(l).withSaturation(s.clamp(0.0, 0.9)).toColor();
  }
}

/// Painted glass: the wash (lighter at the top, where the light falls),
/// a bright one-point edge along the top fading down the sides, and in
/// light themes a soft lift. No blur.
class AuraGlassBox extends StatelessWidget {
  const AuraGlassBox({
    super.key,
    required this.radius,
    required this.child,
    this.tint,
    this.tintAmount = 0,
    this.lift = true,
    this.padding,
    this.ring,
  });

  final double radius;
  final Widget child;

  /// A colour washed into the glass (a selected choice, a hero's tone).
  final Color? tint;
  final double tintAmount;

  /// Light themes: a soft shadow under the pane (never inside sheets).
  final bool lift;
  final EdgeInsetsGeometry? padding;

  /// A lit ring around the pane (a chosen card).
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    var (top, bottom) = AuraGlass.wash(ka, raised: raised);
    final t = tint;
    if (t != null && tintAmount > 0) {
      top = Color.alphaBlend(t.withValues(alpha: tintAmount), top);
      bottom = Color.alphaBlend(t.withValues(alpha: tintAmount * 0.8), bottom);
    }
    final r = BorderRadius.circular(radius);
    final shadows = <BoxShadow>[
      if (!ka.isDark && lift && !raised) ...KaShadows.soft(ka),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: shadows.isEmpty ? null : shadows,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
      ),
      child: CustomPaint(
        foregroundPainter: AuraRimPainter(
          dark: ka.isDark,
          radius: radius,
          ring: ring,
          raised: raised,
        ),
        child: padding == null
            ? child
            : Padding(padding: padding!, child: child),
      ),
    );
  }
}

/// Glass's edge: a one-point line, bright along the top where the light
/// catches it and fading to almost nothing down the sides. With [ring],
/// the whole edge is lit in that colour instead.
class AuraRimPainter extends CustomPainter {
  AuraRimPainter({
    required this.dark,
    required this.radius,
    this.ring,
    this.raised = false,
    this.circle = false,
    this.topOnly = false,
  });

  final bool dark;
  final double radius;
  final Color? ring;
  final bool raised;
  final bool circle;

  /// Only the top corners are round (a sheet rising from the edge).
  final bool topOnly;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = (Offset.zero & size).deflate(ring != null ? 1 : 0.5);
    final shape = circle
        ? (Path()..addOval(rect))
        : (Path()..addRRect(_rrect(rect, size)));
    final r = ring;
    if (r != null) {
      // A lit edge: a soft halo of the colour round a crisp line, drawn
      // as a stroke so it never floods the glass from beneath.
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = r.withValues(alpha: dark ? 0.55 : 0.35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = r,
      );
      return;
    }
    final top = Colors.white.withValues(
      alpha: dark ? (raised ? 0.12 : 0.2) : (raised ? 0.0 : 0.95),
    );
    final rest = (dark ? Colors.white : Colors.black).withValues(
      alpha: dark ? 0.035 : (raised ? 0.0 : 0.045),
    );
    if (top.a == 0 && rest.a == 0) return;
    canvas.drawPath(
      shape,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, rest, rest],
          stops: const [0, 0.45, 1],
        ).createShader(Offset.zero & size),
    );
  }

  RRect _rrect(Rect rect, Size size) {
    final c = Radius.circular(math.min(radius, size.shortestSide / 2));
    return topOnly
        ? RRect.fromRectAndCorners(rect, topLeft: c, topRight: c)
        : RRect.fromRectAndRadius(rect, c);
  }

  @override
  bool shouldRepaint(AuraRimPainter old) =>
      old.topOnly != topOnly ||
      old.dark != dark ||
      old.radius != radius ||
      old.ring != ring ||
      old.raised != raised ||
      old.circle != circle;
}

/// Frosted chrome: whatever is beneath, blurred, under a tint, clipped to
/// [radius] (or to its own box), with glass's bright edge on the side
/// that faces the light. One `BackdropFilter`.
class AuraFrost extends StatelessWidget {
  const AuraFrost({
    super.key,
    required this.child,
    this.radius = BorderRadius.zero,
    this.tint,
    this.rim = true,
    this.rimRadius = 0,
    this.rimTopOnly = false,
  });

  final Widget child;
  final BorderRadius radius;
  final Color? tint;
  final bool rim;
  final double rimRadius;
  final bool rimTopOnly;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final fill = tint ?? AuraGlass.frost(ka);
    return ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: AuraGlass.blur,
          sigmaY: AuraGlass.blur,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill),
          position: DecorationPosition.background,
          child: rim
              ? CustomPaint(
                  foregroundPainter: AuraRimPainter(
                    dark: ka.isDark,
                    radius: rimRadius,
                    topOnly: rimTopOnly,
                  ),
                  child: child,
                )
              : child,
        ),
      ),
    );
  }
}

/// Two soft fields of light: [tone] and its companion, at two places in
/// the box. Plain radial gradients, painted once (no blur, no shader
/// work per frame unless [drift] moves).
class AuraLightPainter extends CustomPainter {
  AuraLightPainter({
    required this.tone,
    required this.companion,
    required this.strength,
    required this.a,
    required this.b,
    this.reach = 0.85,
    this.drift,
  }) : super(repaint: drift);

  final Color tone;
  final Color companion;

  /// Peak opacity of the first field (the second is a little fainter).
  final double strength;
  final Alignment a;
  final Alignment b;

  /// Each field's radius as a share of the box's longer side.
  final double reach;

  /// Phase 0 – 1 of a slow orbit of both fields (null: still).
  final ValueListenable<double>? drift;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strength <= 0) return;
    final p = (drift?.value ?? 0) * 2 * math.pi;
    final moving = drift != null;
    Offset at(Alignment al) => al.alongSize(size);
    final ca =
        at(a) +
        (moving
            ? Offset(math.sin(p) * size.width * 0.14, math.cos(p * 2) * 18)
            : Offset.zero);
    final cb =
        at(b) +
        (moving
            ? Offset(math.cos(p) * size.width * 0.12, math.sin(p) * 26)
            : Offset.zero);
    final r = size.longestSide * reach;
    void field(Offset c, Color col, double alpha, double rx) {
      final rect = Rect.fromCenter(center: c, width: rx * 2, height: rx * 1.3);
      canvas.drawOval(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withValues(alpha: alpha),
              col.withValues(alpha: alpha * 0.45),
              col.withValues(alpha: 0),
            ],
            stops: const [0, 0.42, 1],
          ).createShader(rect),
      );
    }

    field(ca, tone, strength, r);
    field(cb, companion, strength * 0.8, r * 0.85);
  }

  @override
  bool shouldRepaint(AuraLightPainter old) =>
      old.tone != tone ||
      old.companion != companion ||
      old.strength != strength ||
      old.a != a ||
      old.b != b ||
      old.reach != reach ||
      old.drift != drift;
}

/// The aurora behind a page title: the page's light (the accent, a
/// book's cover) and its companion drifting slowly round each other. The
/// drift repaints about twelve times a second (the fields are wide and
/// soft: more would only spend battery), pauses once scrolled away, and
/// is still under reduce motion or when tickers are off (a miniature).
class AuraAurora extends StatefulWidget {
  const AuraAurora({
    super.key,
    required this.tone,
    required this.scroll,
    required this.height,
    required this.strength,
  });

  final Color tone;
  final ValueListenable<double> scroll;
  final double height;
  final double strength;

  @override
  State<AuraAurora> createState() => _AuraAuroraState();
}

class _AuraAuroraState extends State<AuraAurora>
    with SingleTickerProviderStateMixin {
  /// One slow orbit.
  static const Duration _cycle = Duration(seconds: 36);
  static const int _fps = 12;

  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: _cycle,
  )..addListener(_tick);
  final ValueNotifier<double> _phase = ValueNotifier<double>(0.18);
  int _frame = -1;
  bool _still = true;

  void _tick() {
    final f = (_clock.value * _cycle.inSeconds * _fps).floor();
    if (f == _frame) return;
    _frame = f;
    _phase.value = 0.18 + _clock.value;
  }

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = KaMotion.reduced(context);
    _sync();
  }

  @override
  void didUpdateWidget(AuraAurora old) {
    super.didUpdateWidget(old);
    if (old.scroll != widget.scroll) {
      old.scroll.removeListener(_onScroll);
      widget.scroll.addListener(_onScroll);
    }
  }

  void _onScroll() => _sync();

  void _sync() {
    final away = widget.scroll.value >= widget.height;
    final run = !_still && !away;
    if (run && !_clock.isAnimating) {
      _clock.repeat();
    } else if (!run && _clock.isAnimating) {
      _clock.stop();
    }
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_onScroll);
    _clock.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final tone = AuraGlass.glowTone(widget.tone, ka);
    return RepaintBoundary(
      child: CustomPaint(
        painter: AuraLightPainter(
          tone: tone,
          companion: AuraGlass.glowTone(AuraGlass.companion(widget.tone), ka),
          strength: widget.strength,
          a: const Alignment(-0.7, -0.55),
          b: const Alignment(0.75, -0.2),
          reach: 0.62,
          drift: _phase,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}
