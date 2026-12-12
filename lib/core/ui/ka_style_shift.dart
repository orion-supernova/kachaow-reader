import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/ka_style.dart';
import '../theme/ka_tokens.dart';

/// The change of app style, made visible: the new style opens out of the
/// place you touched (the preview you chose) as a widening circle, the
/// old one lifting away around it like a page being turned back. Under
/// reduce motion the app simply changes.
///
/// It sits once around the whole app (`app.dart`). A control that changes
/// the style calls [KaStyleShift.prepare] first, with the point it was
/// touched at, and then writes the setting: [prepare] keeps a picture of
/// the app as it is, and when [style] changes the picture is drawn over
/// the new app and opened from that point.
class KaStyleShift extends StatefulWidget {
  const KaStyleShift({super.key, required this.style, required this.child});

  /// The active style; a change after [prepare] plays the shift.
  final KaStyle style;
  final Widget child;

  /// Keeps a picture of the app as it looks now, to open the next style
  /// change out of [origin] (global). A no-op outside the app, without a
  /// frame to capture, or under reduce motion.
  static void prepare(BuildContext context, {Offset? origin}) {
    if (KaMotion.reduced(context)) return;
    context.findAncestorStateOfType<_KaStyleShiftState>()?._prepare(origin);
  }

  @override
  State<KaStyleShift> createState() => _KaStyleShiftState();
}

class _KaStyleShiftState extends State<KaStyleShift>
    with SingleTickerProviderStateMixin {
  final _boundary = GlobalKey();
  late final AnimationController _open = AnimationController(
    vsync: this,
    duration: KaMotion.draw,
  );
  ui.Image? _picture;
  Offset? _origin;
  bool _armed = false;

  void _prepare(Offset? origin) {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize) return;
    try {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final picture = box.toImageSync(pixelRatio: dpr);
      _picture?.dispose();
      setState(() {
        _picture = picture;
        _origin = origin == null ? null : box.globalToLocal(origin);
        _armed = true;
      });
      // If no new style follows (the setting didn't change), let go.
      Future<void>.delayed(KaMotion.beat, () {
        if (mounted && _armed) {
          _armed = false;
          _done();
        }
      });
    } catch (_) {
      // No picture, no shift: the style still changes.
    }
  }

  @override
  void didUpdateWidget(KaStyleShift old) {
    super.didUpdateWidget(old);
    if (old.style == widget.style || !_armed || _picture == null) return;
    _armed = false;
    _open
      ..duration = KaMotion.draw
      ..forward(from: 0).whenCompleteOrCancel(_done);
  }

  void _done() {
    if (!mounted) return;
    setState(() {
      _picture?.dispose();
      _picture = null;
      _origin = null;
    });
  }

  @override
  void dispose() {
    _open.dispose();
    _picture?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    return Stack(
      fit: StackFit.expand,
      textDirection: TextDirection.ltr,
      children: [
        RepaintBoundary(key: _boundary, child: widget.child),
        if (picture != null)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _open,
                builder: (context, _) => CustomPaint(
                  painter: _ShiftPainter(
                    picture: picture,
                    origin: _origin,
                    // Held still until the new style is in (the picture
                    // covers the app exactly while the setting lands).
                    t: _armed ? 0 : KaMotion.emphasized.transform(_open.value),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The old app as a picture, with a soft-edged hole opening out of
/// [origin] to the new one.
class _ShiftPainter extends CustomPainter {
  _ShiftPainter({required this.picture, required this.origin, required this.t});

  final ui.Image picture;
  final Offset? origin;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t >= 1) return;
    final bounds = Offset.zero & size;
    final c = origin ?? size.center(Offset.zero);
    final far = [
      bounds.topLeft,
      bounds.topRight,
      bounds.bottomLeft,
      bounds.bottomRight,
    ].map((p) => (p - c).distance).reduce(math.max);
    const feather = 48.0;
    final r = (far + feather) * t;
    canvas.saveLayer(bounds, Paint());
    canvas.drawImageRect(
      picture,
      Rect.fromLTWH(0, 0, picture.width.toDouble(), picture.height.toDouble()),
      bounds,
      Paint()..filterQuality = FilterQuality.medium,
    );
    if (r > 0) {
      final inner = r <= feather ? 0.0 : (r - feather) / r;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = RadialGradient(
            colors: const [
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0, inner, 1],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ShiftPainter old) =>
      old.t != t || old.picture != picture || old.origin != origin;
}
