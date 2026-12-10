import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// The fold of a curling page: a point on the fold line, the unit direction
/// from the fold toward the lifted edge, and the radius of the paper's bend.
@immutable
class CurlGeometry {
  const CurlGeometry({
    required this.origin,
    required this.direction,
    required this.radius,
  });

  final Offset origin;
  final Offset direction;
  final double radius;

  /// Signed distance of [p] from the fold, along [direction].
  double distanceOf(Offset p) =>
      (p.dx - origin.dx) * direction.dx + (p.dy - origin.dy) * direction.dy;
}

/// The bend radius for a page of [size]: big enough to read as paper, small
/// enough that the fold stays crisp on a phone.
double curlRadius(Size size) => (size.width * 0.075).clamp(18.0, 64.0);

/// Fold geometry that keeps the page's [grab] point under [finger].
///
/// A sheet folded over a cylinder of radius r carries a point at arc length
/// s from the fold to distance −(s − πr) on the far side. Requiring the
/// grabbed point to land on the finger puts the fold on the perpendicular
/// bisector of grab→finger, pushed back by πr/2:
///
///     s = (|grab − finger| + πr) / 2,   origin = grab − dir · s
///
/// so the corner tracks the finger exactly, a mid-edge grab folds straight
/// and a corner grab folds on the diagonal. Null when the finger is on the
/// grab point (the page lies flat).
CurlGeometry? curlFor({
  required Offset grab,
  required Offset finger,
  required Size size,
}) {
  final v = grab - finger;
  final length = v.distance;
  if (length < 0.5) return null;
  final dir = v / length;
  final r = curlRadius(size);
  final s = (length + math.pi * r) / 2;
  return CurlGeometry(origin: grab - dir * s, direction: dir, radius: r);
}

/// Where the finger has to be for a page grabbed at [grab] to be turned
/// completely off the left edge (the fold and its rolled-over part both
/// clear of the page).
Offset fullyTurnedFinger(Offset grab, Size size) =>
    Offset(-size.width - curlRadius(size) * 1.25, grab.dy);

/// Whether a fold leaves no part of a [size] page in view: every point of
/// the screen lies past the cylinder (d > r), where only the page beneath
/// shows — the sheet and its rolled-over back are both off the left edge.
bool isFullyTurned(CurlGeometry g, Size size) {
  for (final c in [
    Offset.zero,
    Offset(size.width, 0),
    Offset(0, size.height),
    Offset(size.width, size.height),
  ]) {
    if (g.distanceOf(c) < g.radius) return false;
  }
  return true;
}

/// The grab point for a drag starting at [start]: always on the right edge
/// (that's where a page is held), snapped to the corner when the touch is
/// near the top or bottom so the curl folds on the diagonal.
Offset grabPointFor(Offset start, Size size) {
  final h = size.height;
  final y = start.dy < h * 0.18
      ? 0.0
      : start.dy > h * 0.82
      ? h
      : start.dy;
  return Offset(size.width, y);
}

/// Loads the curl shader once; resolves to null if this platform can't
/// compile it, in which case the reader falls back to the slide turn.
abstract final class PageCurlShader {
  static Future<ui.FragmentProgram?>? _loading;
  static ui.FragmentProgram? _program;

  static ui.FragmentProgram? get programOrNull => _program;

  static Future<ui.FragmentProgram?> load() =>
      _loading ??= ui.FragmentProgram.fromAsset('shaders/page_curl.frag')
          .then<ui.FragmentProgram?>((p) => _program = p)
          .catchError((Object e) {
            debugPrint('Page curl shader unavailable ($e); using slide.');
            return null;
          });
}

/// Paints a page mid-curl over the page beneath it.
class PageCurlPainter extends CustomPainter {
  PageCurlPainter({
    required this.shader,
    required this.front,
    required this.under,
    required this.geometry,
    required this.paper,
    required this.dark,
  });

  final ui.FragmentShader shader;

  /// The turning sheet.
  final ui.Image front;

  /// The page revealed beneath it.
  final ui.Image under;
  final CurlGeometry? geometry;
  final Color paper;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    if (g == null) {
      // Lying flat: just the front sheet, scaled from its pixel size.
      paintImage(
        canvas: canvas,
        rect: Offset.zero & size,
        image: front,
        filterQuality: FilterQuality.medium,
      );
      return;
    }
    var i = 0;
    shader
      ..setFloat(i++, size.width)
      ..setFloat(i++, size.height)
      ..setFloat(i++, g.origin.dx)
      ..setFloat(i++, g.origin.dy)
      ..setFloat(i++, g.direction.dx)
      ..setFloat(i++, g.direction.dy)
      ..setFloat(i++, g.radius)
      ..setFloat(i++, paper.r)
      ..setFloat(i++, paper.g)
      ..setFloat(i++, paper.b)
      ..setFloat(i++, 1)
      ..setFloat(i++, dark ? 0.55 : 1.0) // shadows soften on dark paper
      ..setFloat(i++, dark ? 1.0 : 0.0)
      ..setImageSampler(0, front)
      ..setImageSampler(1, under);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(PageCurlPainter old) =>
      old.geometry != geometry ||
      old.front != front ||
      old.under != under ||
      old.paper != paper;
}
