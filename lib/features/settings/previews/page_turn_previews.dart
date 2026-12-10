import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../reader/paged/page_turn.dart';
import 'preview_clock.dart';
import 'preview_paint.dart';

/// A mini book page turning the way [style] turns it in Read mode, on a
/// loop, in the reader's page theme and font. Curl uses the reader's own
/// curl shader ([PageCurlPainter]) when the platform has it, and a folded
/// paper drawing otherwise.
class PageTurnPreview extends StatelessWidget {
  const PageTurnPreview({
    super.key,
    required this.style,
    required this.settings,
    this.pagePadding = 10,
    this.playing = true,
  });

  /// False rests the preview on a still frame (see [PreviewLoop.playing]).
  final bool playing;

  final PageTurnStyle style;
  final AppSettings settings;

  /// Room between the stage's edge and the page.
  final double pagePadding;

  /// When motion is off: a turn caught halfway, which says it best — a
  /// fade only just begun, so the two pages' words don't jumble.
  static double stillFor(PageTurnStyle style) => switch (style) {
    PageTurnStyle.curl => 1.3,
    PageTurnStyle.slide => 1.25,
    PageTurnStyle.fade => 0.85,
    PageTurnStyle.scroll => 1.0,
  };

  /// The two turns in each clock cycle, as (start, end) seconds.
  static const turns = [(0.6, 2.1), (3.6, 5.1)];

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: PreviewLoop(
        stillAt: stillFor(style),
        playing: playing,
        builder: (context, time) => PageTurnStage(
          style: style,
          look: PreviewLook(settings),
          repaint: time,
          pagePadding: pagePadding,
          frame: (size) {
            final (front, e) = turnStateAt(time.t, time.cycle);
            return TurnFrame(
              front: front,
              progress: e,
              curl: curlAt(size, e),
              scroll: time.playhead * size.height * 0.11,
            );
          },
        ),
      ),
    );
  }
}

/// Where a looping page turn is at [t] seconds into cycle [cycle]: the page
/// in front, and how far it has turned (0 = flat, 1 = gone).
(int front, double progress) turnStateAt(double t, int cycle) {
  var done = 0;
  var progress = 0.0;
  for (final (a, b) in PageTurnPreview.turns) {
    if (t >= b) {
      done++;
    } else if (t > a) {
      progress = (t - a) / (b - a);
    }
  }
  return (cycle * PageTurnPreview.turns.length + done, progress);
}

/// One frame of a page turn: the page in front, how far it has turned
/// (0 = flat, 1 = gone), the curl's fold, and the scroll offset.
@immutable
class TurnFrame {
  const TurnFrame({
    required this.front,
    required this.progress,
    this.curl,
    this.scroll = 0,
  });

  final int front;
  final double progress;
  final CurlGeometry? curl;
  final double scroll;
}

/// Draws a mini page turning, frame by frame: the looping previews feed it
/// the clock, the swipe demo feeds it a finger.
class PageTurnStage extends StatefulWidget {
  const PageTurnStage({
    super.key,
    required this.style,
    required this.look,
    required this.repaint,
    required this.frame,
    this.pagePadding = 10,
  });

  final PageTurnStyle style;
  final PreviewLook look;

  /// Repaints when this fires.
  final Listenable repaint;

  /// The frame to draw, for a page of the given size.
  final TurnFrame Function(Size pageSize) frame;
  final double pagePadding;

  /// The page's rect on a stage of [size] with [pad] around it: a book's
  /// proportions, centred.
  static Rect pageRectIn(Size size, double pad) {
    var h = math.max(10.0, size.height - pad * 2);
    var w = h * 0.7;
    if (w > size.width - pad * 2) {
      w = math.max(10.0, size.width - pad * 2);
      h = w / 0.7;
    }
    return Rect.fromCenter(
      center: size.center(Offset.zero),
      width: w.floorToDouble(),
      height: h.floorToDouble(),
    );
  }

  @override
  State<PageTurnStage> createState() => _PageTurnStageState();
}

class _PageTurnStageState extends State<PageTurnStage> {
  MiniPages? _pages;
  (ui.Picture, double)? _strip;
  double _stripWidth = 0;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    if (widget.style == PageTurnStyle.curl) _initShader();
  }

  @override
  void didUpdateWidget(PageTurnStage old) {
    super.didUpdateWidget(old);
    if (old.look != widget.look) _dropStrip();
    if (widget.style == PageTurnStyle.curl && _shader == null) _initShader();
  }

  void _initShader() {
    final program = PageCurlShader.programOrNull;
    if (program != null) {
      _shader = program.fragmentShader();
      return;
    }
    PageCurlShader.load().then((p) {
      if (!mounted || p == null || _shader != null) return;
      setState(() => _shader = p.fragmentShader());
    });
  }

  void _dropStrip() {
    _strip?.$1.dispose();
    _strip = null;
  }

  @override
  void dispose() {
    _pages?.dispose();
    _dropStrip();
    _shader?.dispose();
    super.dispose();
  }

  MiniPages _pagesFor(Size size, double dpr, PreviewText text) {
    final p = _pages;
    if (p != null && p.matches(size, widget.look, dpr)) return p;
    p?.dispose();
    return _pages = MiniPages(
      size: size,
      look: widget.look,
      text: text,
      pixelRatio: dpr,
    );
  }

  (ui.Picture, double) _stripFor(double width, PreviewText text) {
    if (_strip != null && _stripWidth == width) return _strip!;
    _dropStrip();
    _stripWidth = width;
    return _strip = recordTextStrip(width, widget.look, text);
  }

  @override
  Widget build(BuildContext context) {
    final text = PreviewText(AppLocalizations.of(context)!);
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
    return LayoutBuilder(
      builder: (context, c) {
        final pageRect = PageTurnStage.pageRectIn(
          Size(c.maxWidth, c.maxHeight),
          widget.pagePadding,
        );
        final pages = _pagesFor(pageRect.size, dpr, text);
        final strip = widget.style == PageTurnStyle.scroll
            ? _stripFor(pageRect.width, text)
            : null;
        return CustomPaint(
          size: Size(c.maxWidth, c.maxHeight),
          painter: _TurnPainter(
            style: widget.style,
            repaint: widget.repaint,
            frame: widget.frame,
            pages: pages,
            strip: strip,
            pageRect: pageRect,
            look: widget.look,
            shader: _shader,
          ),
        );
      },
    );
  }
}

class _TurnPainter extends CustomPainter {
  _TurnPainter({
    required this.style,
    required Listenable repaint,
    required this.frame,
    required this.pages,
    required this.strip,
    required this.pageRect,
    required this.look,
    required this.shader,
  }) : super(repaint: repaint);

  final PageTurnStyle style;
  final TurnFrame Function(Size pageSize) frame;
  final MiniPages pages;
  final (ui.Picture, double)? strip;
  final Rect pageRect;
  final PreviewLook look;
  final ui.FragmentShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    final r = pageRect;
    paintPageShadow(canvas, r, dark: look.dark);
    final f = frame(r.size);
    if (style == PageTurnStyle.scroll) {
      _paintScroll(canvas, r, f.scroll);
      return;
    }
    final front = f.front;
    final e = f.progress;
    canvas.save();
    canvas.translate(r.left, r.top);
    final s = r.size;
    switch (style) {
      case PageTurnStyle.curl:
        _paintCurl(canvas, s, front, e, f.curl);
      case PageTurnStyle.slide:
        _paintSlide(canvas, s, front, e);
      case PageTurnStyle.fade:
        _paintFade(canvas, s, front, e);
      case PageTurnStyle.scroll:
        break;
    }
    canvas.restore();
  }

  void _paintCurl(
    Canvas canvas,
    Size s,
    int front,
    double e,
    CurlGeometry? g,
  ) {
    if (e <= 0 || g == null) {
      canvas.drawPicture(pages.picture(front));
      return;
    }
    final sh = shader;
    if (sh != null) {
      PageCurlPainter(
        shader: sh,
        front: pages.image(front),
        under: pages.image(front + 1),
        geometry: g,
        paper: look.paper,
        dark: look.dark,
      ).paint(canvas, s);
      return;
    }
    paintFoldFallback(
      canvas,
      s,
      front: pages.picture(front),
      under: pages.picture(front + 1),
      geometry: g,
      paper: look.paper,
      dark: look.dark,
    );
  }

  void _paintSlide(Canvas canvas, Size s, int front, double e) {
    canvas.save();
    canvas.clipRect(Offset.zero & s);
    final x = -e * s.width;
    canvas.save();
    canvas.translate(x, 0);
    canvas.drawPicture(pages.picture(front));
    canvas.restore();
    if (e > 0) {
      canvas.save();
      canvas.translate(x + s.width, 0);
      canvas.drawPicture(pages.picture(front + 1));
      // A soft shadow where the incoming page meets the outgoing one.
      canvas.drawRect(
        Rect.fromLTWH(-6, 0, 6, s.height),
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.black.withValues(alpha: 0),
              Colors.black.withValues(alpha: look.dark ? 0.28 : 0.1),
            ],
          ).createShader(Rect.fromLTWH(-6, 0, 6, s.height)),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  void _paintFade(Canvas canvas, Size s, int front, double e) {
    if (e > 0) canvas.drawPicture(pages.picture(front + 1));
    if (e >= 1) return;
    canvas.saveLayer(
      Offset.zero & s,
      Paint()..color = Colors.white.withValues(alpha: 1 - e),
    );
    canvas.drawPicture(pages.picture(front));
    canvas.restore();
  }

  void _paintScroll(Canvas canvas, Rect r, double scroll) {
    final (pic, period) = strip!;
    canvas.save();
    canvas.clipRect(r);
    canvas.drawRect(r, Paint()..color = look.paper);
    // A steady glide, with the clock's breaths as natural pauses.
    final offset = scroll % period;
    for (var y = r.top - offset; y < r.bottom; y += period) {
      canvas.save();
      canvas.translate(r.left, y);
      canvas.drawPicture(pic);
      canvas.restore();
    }
    // The scroll indicator on the right edge.
    final trackH = r.height - 8;
    final thumbH = trackH * 0.28;
    final y = r.top + 4 + (trackH - thumbH) * (offset / period);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(r.right - 3.5, y, 2, thumbH),
        const Radius.circular(1),
      ),
      Paint()..color = look.ink.withValues(alpha: 0.28),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TurnPainter old) =>
      old.style != style ||
      old.frame != frame ||
      old.pages != pages ||
      old.strip != strip ||
      old.pageRect != pageRect ||
      old.shader != shader ||
      old.look != look;
}

/// The fold for a page of [size] turned [e] of the way: the bottom corner
/// lifts in an arc and sweeps off the left edge, as a thumb does it.
CurlGeometry? curlAt(Size size, double e) {
  final grab = Offset(size.width, size.height);
  final end = fullyTurnedFinger(grab, size);
  final k = Curves.easeInOutSine.transform(e.clamp(0.0, 1.0));
  final finger = Offset.lerp(grab, end, k)! -
      Offset(0, size.height * 0.32 * math.sin(math.pi * k));
  return curlFor(grab: grab, finger: finger, size: size);
}

/// A folded-paper stand-in for the curl shader: the page creased along the
/// fold line, its turned-over part mirrored and washed like the back of a
/// thin sheet, shadows either side of the crease.
void paintFoldFallback(
  Canvas canvas,
  Size s, {
  required ui.Picture front,
  required ui.Picture under,
  required CurlGeometry? geometry,
  required Color paper,
  required bool dark,
}) {
  final g = geometry;
  if (g == null) {
    canvas.drawPicture(front);
    return;
  }
  final page = Offset.zero & s;
  final n = g.direction;
  // A flat fold sits about where the cylinder's top is.
  final o = g.origin + n * g.radius * 0.6;
  final tangent = Offset(-n.dy, n.dx);
  Path half(double sign) {
    const big = 4000.0;
    return Path()
      ..moveTo(o.dx + tangent.dx * big, o.dy + tangent.dy * big)
      ..lineTo(o.dx - tangent.dx * big, o.dy - tangent.dy * big)
      ..lineTo(
        o.dx - tangent.dx * big + n.dx * big * sign,
        o.dy - tangent.dy * big + n.dy * big * sign,
      )
      ..lineTo(
        o.dx + tangent.dx * big + n.dx * big * sign,
        o.dy + tangent.dy * big + n.dy * big * sign,
      )
      ..close();
  }

  final pagePath = Path()..addRect(page);
  final flat = Path.combine(PathOperation.intersect, pagePath, half(-1));
  // The page beneath, darkened toward the crease.
  canvas.save();
  canvas.clipRect(page);
  canvas.drawPicture(under);
  final shadowW = s.width * 0.18;
  canvas.drawPath(
    Path.combine(PathOperation.intersect, pagePath, half(1)),
    Paint()
      ..shader = ui.Gradient.linear(
        o,
        o + n * shadowW,
        [
          Colors.black.withValues(alpha: dark ? 0.4 : 0.22),
          Colors.black.withValues(alpha: 0),
        ],
      ),
  );
  canvas.restore();

  // The flat part still lying down.
  canvas.save();
  canvas.clipPath(flat);
  canvas.drawPicture(front);
  canvas.restore();

  // The turned-over flap: the far part of the page mirrored across the
  // fold, landing on the flat side.
  final m = Matrix4.identity()
    ..translateByDouble(o.dx, o.dy, 0, 1)
    ..multiply(
      Matrix4(
        1 - 2 * n.dx * n.dx, -2 * n.dx * n.dy, 0, 0, //
        -2 * n.dx * n.dy, 1 - 2 * n.dy * n.dy, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
      ),
    )
    ..translateByDouble(-o.dx, -o.dy, 0, 1);
  final beyond = Path.combine(PathOperation.intersect, pagePath, half(1));
  final flap = beyond.transform(m.storage);
  final visibleFlap = Path.combine(PathOperation.intersect, flap, pagePath);
  canvas.drawPath(
    visibleFlap,
    Paint()
      ..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
  );
  canvas.save();
  canvas.clipPath(visibleFlap);
  canvas.transform(m.storage);
  canvas.drawPicture(front);
  canvas.restore();
  // Wash it toward the paper (the back of a thin sheet), shaded at the
  // crease.
  canvas.drawPath(
    visibleFlap,
    Paint()..color = paper.withValues(alpha: dark ? 0.86 : 0.9),
  );
  canvas.drawPath(
    visibleFlap,
    Paint()
      ..shader = ui.Gradient.linear(
        o,
        o - n * s.width * 0.3,
        [
          Colors.black.withValues(alpha: dark ? 0.25 : 0.1),
          Colors.white.withValues(alpha: dark ? 0.04 : 0.12),
        ],
      ),
  );
}
