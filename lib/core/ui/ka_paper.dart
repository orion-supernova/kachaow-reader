import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_ambient.dart';

/// The material of every non-reading surface in the Ink & Light system:
/// paper in the light identity (warm stock with fibre), ink in the dark
/// ones (deep warm black with pigment grain).
///
/// A [KaPaper] paints, back to front: the canvas colour, a soft vignette
/// (the page darkens a touch toward its edges, as paper under a lamp
/// does), an optional [light] pooling where the lamp falls, and the grain.
/// Everything except the light is static and sits in its own
/// [RepaintBoundary], so it is rasterised once and cached: scrolling
/// content over it costs nothing.
///
/// Use it as the background of every top-level page, sheet and panel
/// ([KaPage], the home shell, book detail and `showKaSheet` already do).
/// Never put it behind the reading surface: the reader's page has its own
/// calm canvas and no texture.
class KaPaper extends StatelessWidget {
  const KaPaper({
    super.key,
    this.child,
    this.color,
    this.grain = true,
    this.vignette = true,
    this.light,
    this.lightFocus = const Alignment(-0.6, -0.75),
    this.lightIntensity = 1,
    this.guardFaint = true,
  });

  final Widget? child;

  /// The paper colour; the canvas by default (sheets pass the raised
  /// surface).
  final Color? color;

  /// Draw the grain (scaled by [KaTheme.grainOpacity]).
  final bool grain;

  /// Darken the edges a touch.
  final bool vignette;

  /// Lamplight: a colour already fit for the canvas
  /// ([KaAmbientGlow.lightFor]), pooling at [lightFocus]. Null = no light.
  final Color? light;
  final Alignment lightFocus;
  final double lightIntensity;

  /// Keep faint-tier text at AA inside the light (see [KaAmbientGlow]).
  final bool guardFaint;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final base = color ?? ka.canvas;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    // The style scales the theme's grain and says whether pages vignette.
    final depth = ka.tokens.depth;
    final grainLevel = grain ? ka.grainOpacity * depth.grain : 0.0;
    final vignette = this.vignette && depth.vignette;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(child: ColoredBox(color: base)),
        if (light != null)
          Positioned.fill(
            child: KaAmbientGlow(
              color: light!,
              focus: lightFocus,
              intensity: lightIntensity,
              guardFaint: guardFaint,
            ),
          ),
        if (grainLevel > 0 || vignette)
          Positioned.fill(
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _PaperPainter(
                      dark: ka.isDark,
                      grain: grainLevel,
                      vignette: vignette,
                      dpr: dpr,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ?child,
      ],
    );
  }
}

/// The grain tiles, made once per brightness and kept for the life of the
/// app. A tile is a small square of pigment specks (and, on paper, short
/// fibres), drawn into a picture and rasterised synchronously; painting a
/// page is then a single rectangle filled with a repeating image shader —
/// no per-frame work and no fragment shader.
abstract final class KaGrain {
  /// Tile edge in device pixels.
  static const int tileSize = 192;

  static final Map<bool, ui.Image> _tiles = {};

  /// The tile for a dark (ink) or light (paper) surface.
  static ui.Image tile({required bool dark}) =>
      _tiles.putIfAbsent(dark, () => _make(dark));

  static ui.Image _make(bool dark) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final random = math.Random(dark ? 11 : 7);
    const s = tileSize * 1.0;
    final paint = Paint()..isAntiAlias = false;
    // Pigment: single-pixel specks, mostly the paper's own tone a shade
    // lighter or darker, so it reads as texture rather than dust.
    final light = dark ? const Color(0xFFFFF6E6) : const Color(0xFFFFFFFF);
    final deep = dark ? const Color(0xFF000000) : const Color(0xFF3B2A17);
    for (var i = 0; i < 5200; i++) {
      final x = random.nextDouble() * s;
      final y = random.nextDouble() * s;
      final up = random.nextDouble() < (dark ? 0.62 : 0.35);
      final a = random.nextDouble();
      paint.color = (up ? light : deep).withValues(
        alpha: up ? (dark ? 0.035 : 0.25) * a : (dark ? 0.2 : 0.06) * a,
      );
      canvas.drawRect(Rect.fromLTWH(x, y, 1, 1), paint);
    }
    // Fibres: short, slightly curved strands, very faint.
    final fibre = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..isAntiAlias = true;
    for (var i = 0; i < (dark ? 26 : 60); i++) {
      final x = random.nextDouble() * s;
      final y = random.nextDouble() * s;
      final len = 5 + random.nextDouble() * 14;
      final angle = random.nextDouble() * math.pi;
      final bend = (random.nextDouble() - 0.5) * 6;
      final dx = math.cos(angle) * len, dy = math.sin(angle) * len;
      fibre.color = (dark ? light : deep).withValues(
        alpha: dark ? 0.025 : 0.05 + random.nextDouble() * 0.04,
      );
      canvas.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(
            x + dx / 2 - dy / len * bend,
            y + dy / 2 + dx / len * bend,
            x + dx,
            y + dy,
          ),
        fibre,
      );
    }
    return recorder.endRecording().toImageSync(tileSize, tileSize);
  }
}

class _PaperPainter extends CustomPainter {
  _PaperPainter({
    required this.dark,
    required this.grain,
    required this.vignette,
    required this.dpr,
  });

  final bool dark;
  final double grain;
  final bool vignette;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    if (vignette) {
      // Edges a touch deeper than the middle: lamplight falling on a page.
      final edge = dark
          ? Colors.black.withValues(alpha: 0.32)
          : const Color(0xFF5A4630).withValues(alpha: 0.07);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.2, -0.45),
            radius: 1.15,
            colors: [
              edge.withValues(alpha: 0),
              edge.withValues(alpha: 0),
              edge,
            ],
            stops: const [0, 0.5, 1],
          ).createShader(rect),
      );
    }
    if (grain > 0) {
      final tile = KaGrain.tile(dark: dark);
      // The tile is in device pixels: scale it down so one speck is one
      // physical pixel at any density.
      final m = Matrix4.diagonal3Values(1 / dpr, 1 / dpr, 1).storage;
      canvas.drawRect(
        rect,
        Paint()
          ..color = Colors.white.withValues(alpha: grain.clamp(0.0, 1.0))
          ..shader = ImageShader(tile, TileMode.repeated, TileMode.repeated, m),
      );
    }
  }

  @override
  bool shouldRepaint(_PaperPainter old) =>
      old.dark != dark ||
      old.grain != grain ||
      old.vignette != vignette ||
      old.dpr != dpr;
}

/// Lamplight over a page: the book's colour (or the accent) pooling where
/// a reading lamp would fall, warm, uneven and gone before the content
/// below. A thin wrapper over [KaAmbientGlow] with the system's defaults,
/// for pages that draw the light separately from their [KaPaper] (so it
/// can move with the scroll).
class KaLamplight extends StatelessWidget {
  const KaLamplight({
    super.key,
    required this.tone,
    this.focus = const Alignment(-0.55, -0.6),
    this.intensity = 1,
    this.guardFaint = true,
  });

  /// The colour the light takes on (a cover tone, the accent); it is
  /// fitted to the canvas here.
  final Color tone;
  final Alignment focus;
  final double intensity;
  final bool guardFaint;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaAmbientGlow(
      color: KaAmbientGlow.lightFor(warm(tone), ka),
      focus: focus,
      intensity: intensity,
      guardFaint: guardFaint,
    );
  }

  /// Nudges a colour toward a lamp's warmth (a few degrees toward amber),
  /// so even a cold blue cover lights the room like a bulb, not a screen.
  static Color warm(Color c) {
    final hsl = HSLColor.fromColor(c);
    if (hsl.saturation < 0.08) return c;
    final h = hsl.hue;
    // Pull toward 38° (amber) by an eighth of the way round.
    final d = ((38 - h + 540) % 360) - 180;
    return hsl.withHue((h + d * 0.12 + 360) % 360).toColor();
  }
}
