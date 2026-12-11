import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../core/theme/ka_pigments.dart';
import '../../core/theme/ka_tokens.dart';

/// The Line Guide: a reading ruler. One band of lines is marked — kept lit
/// while the rest fades, washed with a soft tint, ruled underneath, or
/// framed in a frosted window — so the eye has exactly one place to be.
///
/// Apple Books' guide only dims, moves by tap, and only on iPhone; this one
/// spans 1–5 lines in four styles and five tints, snaps to the real text
/// lines of a paged layout, works while scrolling too, and can walk itself
/// down the page at your WPM (or its own).

/// A tint's colour on light paper and on dark paper. Light-paper values are
/// deep enough for an underline to read on cream; dark-paper ones are
/// lifted so they glow rather than mud on night.
Color lineGuideTintColor(LineGuideTint tint, {required bool dark}) =>
    switch (tint) {
      LineGuideTint.yellow =>
        dark ? KaPigments.guideYellowDark : KaPigments.guideYellowLight,
      LineGuideTint.blue =>
        dark ? KaPigments.guideBlueDark : KaPigments.guideBlueLight,
      LineGuideTint.green =>
        dark ? KaPigments.guideGreenDark : KaPigments.guideGreenLight,
      LineGuideTint.rose =>
        dark ? KaPigments.guideRoseDark : KaPigments.guideRoseLight,
      LineGuideTint.neutral =>
        dark ? KaPigments.guideNeutralDark : KaPigments.guideNeutralLight,
    };

/// Everything that decides how the band is drawn, resolved for one theme.
@immutable
class LineGuideLook {
  const LineGuideLook({
    required this.style,
    required this.tint,
    required this.strength,
    this.dimming = 0.55,
    required this.soft,
    required this.padding,
    required this.paper,
    required this.ink,
    required this.accent,
    required this.dark,
    this.lines = 1,
  });

  factory LineGuideLook.of(AppSettings s, KaTheme ka) => LineGuideLook(
    style: s.lineGuideStyle,
    tint: lineGuideTintColor(
      s.lineGuideTint,
      dark: ka.brightness == Brightness.dark,
    ),
    strength: s.lineGuideDim,
    dimming: lineGuideDimmingAlpha(s.lineGuideDimming),
    soft: s.lineGuideSoftEdges,
    padding: s.lineGuidePadding,
    paper: ka.readerCanvas,
    ink: ka.readerInk,
    accent: ka.accent,
    dark: ka.brightness == Brightness.dark,
    lines: s.lineGuideLines,
  );

  final LineGuideStyle style;

  /// The resolved tint (tint and underline styles).
  final Color tint;

  /// 0.2–0.85: how strongly the tint, the rule or the frost shows.
  final double strength;

  /// 0–1: the veil's opacity over the page outside the band (the
  /// "Background Dimming" level).
  final double dimming;
  final bool soft;

  /// Room the band leaves above and below its lines.
  final double padding;
  final Color paper;
  final Color ink;
  final Color accent;
  final bool dark;

  /// Lines in the band (the underline rules the last one).
  final int lines;

  /// The veil's feather: a hard veil edge slicing through ascenders reads
  /// as a rendering glitch, a ramp reads as light.
  double get feather => soft ? 14 : 0;

  /// This look with the veil at [dimming] (the veil animates between
  /// levels).
  LineGuideLook withDimming(double dimming) => LineGuideLook(
    style: style,
    tint: tint,
    strength: strength,
    dimming: dimming,
    soft: soft,
    padding: padding,
    paper: paper,
    ink: ink,
    accent: accent,
    dark: dark,
    lines: lines,
  );

  @override
  bool operator ==(Object other) =>
      other is LineGuideLook &&
      other.style == style &&
      other.tint == tint &&
      other.strength == strength &&
      other.dimming == dimming &&
      other.soft == soft &&
      other.padding == padding &&
      other.paper == paper &&
      other.ink == ink &&
      other.accent == accent &&
      other.dark == dark &&
      other.lines == lines;

  @override
  int get hashCode => Object.hash(
    style,
    tint,
    strength,
    dimming,
    soft,
    padding,
    paper,
    ink,
    accent,
    dark,
    lines,
  );
}

/// The guide over a reading surface. [bandTop]/[bandHeight] are the band
/// (lines plus padding) in this widget's coordinates.
class LineGuideVeil extends StatelessWidget {
  const LineGuideVeil({
    super.key,
    required this.bandTop,
    required this.bandHeight,
    required this.look,
    this.left = 0,
    this.textLeft,
    this.textRight,
    this.bandLeft,
    this.bandRight,
    this.playing = false,
    this.animate = true,
  });

  final double bandTop;
  final double bandHeight;
  final LineGuideLook look;

  /// The left edge of the text column: the accent marker sits just
  /// outside it.
  final double left;

  /// Horizontal extent of the text the band covers (tint / underline /
  /// window frame); null = the full width.
  final double? textLeft;
  final double? textRight;

  /// Horizontal extent of the lit band (null = the full width). On a
  /// two-page spread the band lights only its own page; the facing page
  /// stays veiled.
  final double? bandLeft;
  final double? bandRight;
  final bool playing;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final motion = animate && !MediaQuery.disableAnimationsOf(context);
    // A new dimming level eases in rather than snapping, so the page
    // visibly settles to the chosen darkness.
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: look.dimming),
      duration: motion ? KaMotion.ease : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, dimming, _) =>
          _band(context, look.withDimming(dimming), motion),
    );
  }

  Widget _band(BuildContext context, LineGuideLook look, bool motion) {
    return TweenAnimationBuilder<Rect>(
      tween: _RectTween(end: Rect.fromLTWH(left, bandTop, 0, bandHeight)),
      duration: motion ? KaMotion.brisk : Duration.zero,
      curve: Curves.easeOutCubic,
      builder: (context, band, _) {
        final paint = CustomPaint(
          painter: LineGuidePainter(
            top: band.top,
            height: band.height,
            look: look,
            markerX: left,
            textLeft: textLeft,
            textRight: textRight,
            bandLeft: bandLeft,
            bandRight: bandRight,
            playing: playing,
          ),
          size: Size.infinite,
        );
        if (look.style != LineGuideStyle.window) return paint;
        return Stack(
          fit: StackFit.expand,
          children: [
            _Frost(top: band.top, bottom: band.bottom, look: look),
            paint,
          ],
        );
      },
    );
  }
}

class _RectTween extends Tween<Rect> {
  _RectTween({required Rect end}) : super(begin: end, end: end);

  @override
  Rect lerp(double t) => Rect.lerp(begin, end, t)!;
}

/// The window style's frost: the page above and below the band blurs a
/// touch, so the words there stay shapes rather than text.
class _Frost extends StatelessWidget {
  const _Frost({required this.top, required this.bottom, required this.look});

  final double top;
  final double bottom;
  final LineGuideLook look;

  @override
  Widget build(BuildContext context) {
    final sigma = 0.6 + look.strength * 1.8;
    // The frost stops at the band itself; the veil's feather softens the
    // join.
    const gap = 0.0;
    Widget frost() => ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: const SizedBox.expand(),
      ),
    );
    return LayoutBuilder(
      builder: (context, c) => Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: math.max(0.0, top - gap),
            child: frost(),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: math.min(c.maxHeight, bottom + gap),
            bottom: 0,
            child: frost(),
          ),
        ],
      ),
    );
  }
}

/// Paints the band in its [LineGuideLook] style.
class LineGuidePainter extends CustomPainter {
  LineGuidePainter({
    required this.top,
    required this.height,
    required this.look,
    required this.markerX,
    required this.playing,
    this.textLeft,
    this.textRight,
    this.bandLeft,
    this.bandRight,
  });

  final double top;
  final double height;
  final LineGuideLook look;
  final double markerX;
  final bool playing;
  final double? textLeft;
  final double? textRight;
  final double? bandLeft;
  final double? bandRight;

  double get bottom => top + height;

  @override
  void paint(Canvas canvas, Size size) {
    switch (look.style) {
      case LineGuideStyle.dim:
        _veil(canvas, size, look.dimming);
        _marker(canvas);
      case LineGuideStyle.window:
        // The frost already hides the rest; the veil only softens it.
        _veil(canvas, size, look.dimming * 0.6);
        _frame(canvas, size);
        if (playing) _marker(canvas);
      case LineGuideStyle.tint:
        _veil(canvas, size, look.dimming);
        _tint(canvas, size);
        if (playing) _marker(canvas);
      case LineGuideStyle.underline:
        _veil(canvas, size, look.dimming);
        _underline(canvas, size);
        if (playing) _marker(canvas);
    }
  }

  /// The paper-coloured veil over everything but the band, so dimmed text
  /// fades toward the page instead of greying out.
  void _veil(Canvas canvas, Size size, double alpha) {
    final a = alpha.clamp(0.0, 1.0);
    if (a <= 0.001) return;
    final paint = Paint()..color = look.paper.withValues(alpha: a);
    // Beside a band confined to one page, the band's rows stay veiled too.
    final l = bandLeft, r = bandRight;
    if (l != null && l > 0) {
      canvas.drawRect(Rect.fromLTRB(0, top, l, bottom), paint);
    }
    if (r != null && r < size.width) {
      canvas.drawRect(Rect.fromLTRB(r, top, size.width, bottom), paint);
    }
    final feather = look.feather;
    canvas.drawRect(
      Rect.fromLTRB(0, 0, size.width, math.max(0, top - feather)),
      paint,
    );
    canvas.drawRect(
      Rect.fromLTRB(0, bottom + feather, size.width, size.height),
      paint,
    );
    if (feather <= 0) return;
    void ramp(double from, double to, bool down) {
      final rect = Rect.fromLTRB(0, from, size.width, to);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              look.paper.withValues(alpha: down ? a : 0),
              look.paper.withValues(alpha: down ? 0 : a),
            ],
          ).createShader(rect),
      );
    }

    ramp(top - feather, top, true);
    ramp(bottom, bottom + feather, false);
  }

  Rect _textBand(Size size, {double inflate = 8}) {
    final l = (textLeft ?? bandLeft ?? 0) - inflate;
    final r = (textRight ?? bandRight ?? size.width) + inflate;
    return Rect.fromLTRB(math.max(0, l), top, math.min(size.width, r), bottom);
  }

  /// A highlighter wash behind the band. On light paper it multiplies (the
  /// ink stays ink, the paper turns the colour); on dark paper it screens
  /// (the paper lifts toward the colour, light text stays light).
  void _tint(Canvas canvas, Size size) {
    final rect = _textBand(size, inflate: 10);
    final radius = Radius.circular(look.soft ? 8 : 3);
    final mix = 0.22 + look.strength * 0.38;
    final paint = Paint()
      ..blendMode = look.dark ? BlendMode.screen : BlendMode.multiply
      ..color = look.dark
          ? Color.lerp(KaPigments.black, look.tint, mix * 0.62)!
          : Color.lerp(KaPigments.white, look.tint, mix)!;
    if (look.soft) {
      paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
  }

  /// A slim rule under the band's last line.
  void _underline(Canvas canvas, Size size) {
    final band = _textBand(size, inflate: 2);
    final thick = 2.0 + look.strength * 2.4;
    // Just under the baseline of the band's last line: in the line's
    // own leading, clear of the next line's ascenders.
    final perLine = (height - look.padding * 2) / math.max(1, look.lines);
    final y = bottom - look.padding - perLine * 0.17;
    final rect = Rect.fromLTRB(
      band.left,
      y - thick / 2,
      band.right,
      y + thick / 2,
    );
    final color = look.tint.withValues(alpha: 0.55 + look.strength * 0.45);
    final paint = Paint()..color = color;
    if (look.soft) {
      // Ends that fade out, like a pencil line rather than a printed rule.
      paint.shader = LinearGradient(
        colors: [
          color.withValues(alpha: 0),
          color,
          color,
          color.withValues(alpha: 0),
        ],
        stops: const [0, 0.05, 0.95, 1],
      ).createShader(rect);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(thick / 2)),
      paint,
    );
  }

  /// The window's frame: a hairline round the band.
  void _frame(Canvas canvas, Size size) {
    final band = _textBand(size, inflate: 12);
    final rect = Rect.fromLTRB(band.left, top - 2, band.right, bottom + 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(look.soft ? 10 : 4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = look.ink.withValues(alpha: look.dark ? 0.18 : 0.14),
    );
  }

  /// A slim accent capsule in the left margin anchors the band; while the
  /// guide walks by itself it glows softly, so "playing" reads at a glance.
  void _marker(Canvas canvas) {
    // Outside the window's frame, else just outside the text.
    final inset = look.style == LineGuideStyle.window ? 20 : 10;
    final x = math.max(4.0, markerX - inset);
    final marker = RRect.fromRectAndRadius(
      Rect.fromLTWH(x, top + 4, 3, math.max(4, height - 8)),
      const Radius.circular(1.5),
    );
    if (playing) {
      canvas.drawRRect(
        marker.inflate(2),
        Paint()
          ..color = look.accent.withValues(alpha: 0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawRRect(
      marker,
      Paint()..color = look.accent.withValues(alpha: playing ? 0.95 : 0.7),
    );
  }

  @override
  bool shouldRepaint(LineGuidePainter old) =>
      old.top != top ||
      old.height != height ||
      old.look != look ||
      old.playing != playing ||
      old.markerX != markerX ||
      old.textLeft != textLeft ||
      old.textRight != textRight ||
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
