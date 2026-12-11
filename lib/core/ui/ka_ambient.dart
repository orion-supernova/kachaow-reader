import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';

/// Stage light: a soft wash of [color] pooling at the top of a screen and
/// dissolving into the canvas — the book you're reading lights the room.
///
/// Two overlapping radial pools (the colour itself, and a warmer, shifted
/// echo of it) make the light feel uneven and real rather than a flat
/// gradient band. Colour changes drift over [KaMotion.ambient]; under
/// reduce motion they snap. Purely decorative: it takes no touch and says
/// nothing to screen readers.
///
/// The light can never cost legibility: its strength is capped per colour
/// ([KaAmbientGlow.budget]) so that, at its brightest, every text tier on
/// top — including muted text on a recessed field — still holds WCAG AA.
///
/// Size it with a parent (e.g. a [Positioned] at the top of a [Stack]);
/// the light fades to fully transparent at the bottom edge.
class KaAmbientGlow extends StatelessWidget {
  const KaAmbientGlow({
    super.key,
    required this.color,
    this.intensity = 1,
    this.focus = const Alignment(-0.55, -0.7),
    this.guardFaint = true,
    this.keepLegible = const [],
  });

  /// Other text colours that sit inside the light and must keep AA too
  /// (an accent eyebrow, an accent text button).
  final List<Color> keepLegible;

  /// Keep [KaTheme.inkFaint] at AA over the light too. Turn off only where
  /// no faint-tier text sits inside the light (the library's hero), which
  /// lets the light show at full strength. On paper the faint tier holds
  /// about 5.2:1, so a guarded light still shows (budget above 0.2 for
  /// typical covers, `test/design_system_test.dart`).
  final bool guardFaint;

  /// The light's colour, already fit for the canvas (see
  /// [KaAmbientGlow.lightFor]).
  final Color color;

  /// 0 – 1: how strongly the light shows.
  final double intensity;

  /// Where the brightest pool sits.
  final Alignment focus;

  /// A cover's [tone] turned into stage light for [ka]'s canvas: rich but
  /// held back in the dark identities, a pale tint on paper in the light
  /// one, so text on top keeps its contrast in both.
  static Color lightFor(Color tone, KaTheme ka) {
    final hsl = HSLColor.fromColor(tone);
    // Hue shows through saturation, not brightness: on dark canvases the
    // light stays deep and rich, so it colours the room without lifting
    // the background under light text.
    if (ka.isDark) {
      return hsl
          .withSaturation(hsl.saturation.clamp(0.0, 0.7))
          .withLightness(hsl.lightness.clamp(0.18, 0.22))
          .toColor();
    }
    // On paper the light is a pale tint: paper is already the brightest
    // thing on screen, so the cover's colour can only wash it, never
    // darken it into grey.
    return hsl
        .withSaturation(hsl.saturation.clamp(0.0, 0.6))
        .withLightness(hsl.lightness.clamp(0.8, 0.88))
        .toColor();
  }

  /// The echo pool's colour: the light nudged warmer.
  static Color echoOf(Color light) {
    final hsl = HSLColor.fromColor(light);
    return hsl.withHue((hsl.hue + 24) % 360).toColor();
  }

  /// The most of [light] (and its echo) that may show over [ka]'s canvas:
  /// the largest alpha, up to [max], at which [KaTheme.inkFaint] on the lit
  /// canvas and [KaTheme.inkMuted] on a recessed field ([KaTheme.fill]) over
  /// it both keep WCAG AA (4.5:1), and [KaTheme.ink] keeps 7:1.
  static double budget(
    Color light,
    KaTheme ka, {
    double max = 0.7,
    bool faint = true,
    List<Color> keep = const [],
  }) {
    bool ok(double a) {
      for (final c in [light, echoOf(light)]) {
        final lit = Color.alphaBlend(c.withValues(alpha: a), ka.canvas);
        final field = Color.alphaBlend(ka.fill, lit);
        if (faint && contrast(ka.inkFaint, lit) < 4.52) return false;
        for (final k in keep) {
          if (contrast(k, lit) < 4.52) return false;
        }
        if (contrast(ka.inkMuted, field) < 4.52) return false;
        if (contrast(ka.ink, lit) < 7) return false;
      }
      return true;
    }

    if (ok(max)) return max;
    var lo = 0.0, hi = max;
    for (var i = 0; i < 14; i++) {
      final mid = (lo + hi) / 2;
      if (ok(mid)) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// WCAG contrast ratio of two opaque colours.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: TweenAnimationBuilder<Color?>(
          tween: ColorTween(end: color),
          duration: KaMotion.duration(context, KaMotion.ambient),
          curve: KaMotion.standard,
          builder: (context, c, _) {
            final light = c ?? color;
            return CustomPaint(
              painter: _GlowPainter(
                color: light,
                strength:
                    budget(
                      light,
                      ka,
                      max: ka.isDark ? 0.62 : 0.7,
                      faint: guardFaint,
                      keep: keepLegible,
                    ) *
                    intensity.clamp(0.0, 1.0),
                focus: focus,
              ),
              size: Size.infinite,
            );
          },
        ),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter({
    required this.color,
    required this.strength,
    required this.focus,
  });

  final Color color;

  /// Peak alpha of the light (already within its legibility budget).
  final double strength;
  final Alignment focus;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty || strength <= 0) return;
    final rect = Offset.zero & size;
    // The echo: the same light nudged warmer and to the other side.
    final echo = KaAmbientGlow.echoOf(color);

    void pool(Alignment at, double radius, Color col, double alpha) {
      final center = at.alongSize(size);
      final r = size.longestSide * radius;
      c.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              col.withValues(alpha: alpha),
              col.withValues(alpha: alpha * 0.45),
              col.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }

    c.saveLayer(rect, Paint());
    // Where the pools overlap their alphas compound: 0.62 + 0.4 of the
    // budget composite to no more than the budget itself.
    pool(focus, 0.95, color, strength * 0.62);
    pool(Alignment(-focus.x * 0.9, focus.y + 0.25), 0.7, echo, strength * 0.4);
    // Dissolve into the canvas toward the bottom edge.
    c.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
          stops: [0, 0.5, 1],
        ).createShader(rect),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.color != color || old.strength != strength || old.focus != focus;
}

/// A soft fade of [color] toward one edge: content dissolves into the
/// canvas under floating chrome instead of colliding with it (under the
/// tab bar, under the reader's title line).
class KaEdgeFade extends StatelessWidget {
  const KaEdgeFade({
    super.key,
    required this.color,
    this.fromBottom = true,
    this.solid = 0,
  });

  final Color color;

  /// Fade toward the bottom edge (true) or the top one.
  final bool fromBottom;

  /// 0 – 1: how much of the fade, from its edge, is fully opaque.
  final double solid;

  @override
  Widget build(BuildContext context) {
    final s = solid.clamp(0.0, 0.95);
    // An eased ramp (not a straight line) so the fade has no visible
    // starting edge.
    final colors = [
      color,
      color,
      color.withValues(alpha: 0.82),
      color.withValues(alpha: 0.45),
      color.withValues(alpha: 0.12),
      color.withValues(alpha: 0),
    ];
    final rest = 1 - s;
    final stops = [
      0.0,
      s,
      s + rest * 0.25,
      s + rest * 0.55,
      s + rest * 0.82,
      1.0,
    ];
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: fromBottom ? Alignment.bottomCenter : Alignment.topCenter,
            end: fromBottom ? Alignment.topCenter : Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ),
        ),
      ),
    );
  }
}
