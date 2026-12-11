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
  if (!length.isFinite || length < 0.5) return null;
  final dir = v / length;
  final r = curlRadius(size);
  final s = (length + math.pi * r) / 2;
  return CurlGeometry(origin: grab - dir * s, direction: dir, radius: r);
}

/// Fold geometry for the right-hand page of a spread, bound at [spineX].
///
/// A bound leaf can't peel away from its spine: whenever the free fold
/// would put the spine edge on the curling side, the fold is held at the
/// spine instead. As the fold closes on the spine the bend tightens, so
/// the leaf comes to lie flat on the facing page — its outer edge landing
/// on the facing page's outer edge — rather than stopping a cylinder's
/// width short of it.
CurlGeometry? curlForSpread({
  required Offset grab,
  required Offset finger,
  required Size size,
  required double spineX,
}) {
  final page = Size(size.width - spineX, size.height);
  if (page.width <= 0 || page.height <= 0) return null;
  final g = curlFor(grab: grab, finger: finger, size: page);
  if (g == null) return null;
  // How far past the fold (toward the lifted edge) the spine reaches.
  final spineD = math.max(
    g.distanceOf(Offset(spineX, 0)),
    g.distanceOf(Offset(spineX, size.height)),
  );
  final origin = spineD > 0 ? g.origin + g.direction * spineD : g.origin;
  // Room left between the spine and the fold, as a share of the page.
  final flat = spineD > 0 ? 0.0 : -spineD;
  final tighten = (flat / (page.width * 0.3)).clamp(0.03, 1.0);
  return CurlGeometry(
    origin: origin,
    direction: g.direction,
    radius: g.radius * tighten,
  );
}

/// Where the finger has to be for a spread's right-hand page, grabbed at
/// [grab], to lie turned flat on the facing page: mirrored about the spine.
Offset spreadTurnedFinger(Offset grab, double spineX) =>
    Offset(2 * spineX - grab.dx - 2, grab.dy);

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

/// The steepest a fold may lean from vertical. A page is lifted by its
/// outer edge: past this the sheet would be peeling from its head or foot.
const double kMaxFoldAngle = 50 * math.pi / 180;

/// Keeps a turn's finger where a real page could follow it.
///
/// The raw finger can be anywhere — above or below the screen, past the
/// spine, off either side after a hard flick — and the fold geometry has
/// to stay sane for all of it:
///
///  * horizontally it stays between [grab] (nothing turned) and [turned]
///    (fully turned);
///  * vertically it may rise or drop from the grab height only as far as
///    the fold's lean allows ([kMaxFoldAngle]), so at the start of a drag
///    the edge lifts straight and only tilts as it travels;
///  * it never leaves the page's height, so a sheet held by its top corner
///    can't be pulled up off the page (nor the bottom corner down) — that
///    would fold the sheet back over itself.
///
/// Non-finite input falls back to [grab] (the page lies flat).
Offset clampTurnFinger({
  required Offset finger,
  required Offset grab,
  required Offset turned,
  required Size size,
}) {
  if (!finger.dx.isFinite || !finger.dy.isFinite) return grab;
  final lo = math.min(grab.dx, turned.dx);
  final hi = math.max(grab.dx, turned.dx);
  final x = finger.dx.clamp(lo, hi);
  final rise = (grab.dx - x).abs() * math.tan(kMaxFoldAngle);
  final dy = (finger.dy - grab.dy).clamp(-rise, rise);
  final y = (grab.dy + dy).clamp(0.0, math.max(0.0, size.height)).toDouble();
  return Offset(x, y);
}

/// Flick speed (px/s, along the turn) that finishes a turn however short
/// the drag.
const double kTurnFlingVelocity = 380;

/// Speed back against the turn (px/s) that cancels it however far along.
const double kTurnReverseVelocity = 140;

/// How far (as progress) the finger must have come back from its furthest
/// point for the release to count as a change of mind.
const double kTurnReverseProgress = 0.08;

/// Whether a released drag finishes its turn.
///
/// [progress] is 0 (nothing turned) to 1 (fully turned), [peak] the
/// furthest it got during the drag, [velocityX] the finger's horizontal
/// speed at release. A flick on through the turn finishes it; one back
/// against it — or a release after the finger has come back from its
/// furthest point — cancels it; otherwise it finishes past a third.
bool shouldCommitTurn({
  required bool forward,
  required double progress,
  required double peak,
  required double velocityX,
}) {
  final along = forward ? -velocityX : velocityX;
  if (along > kTurnFlingVelocity) return true;
  if (along < -kTurnReverseVelocity) return false;
  if (peak - progress > kTurnReverseProgress) return false;
  return progress > 0.33;
}

/// How long a released turn takes to settle the [remaining] distance (px)
/// of its [span], at most [full] for the whole span. A finger let go at
/// [speed] px/s (toward where it is settling) is never slowed down: the
/// ease-out starts at about that speed.
Duration turnSettleDuration({
  required double remaining,
  required double span,
  required double speed,
  required int full,
}) {
  final share = span <= 0 ? 1.0 : (remaining / span).clamp(0.0, 1.0);
  var ms = full * share;
  if (speed > 1) {
    // easeOutCubic leaves at three times its average speed.
    ms = math.min(ms, 3 * remaining / speed * 1000);
  }
  return Duration(milliseconds: ms.clamp(120.0, full.toDouble()).round());
}

/// A pull past the first or last page: the page gives a little, with
/// growing resistance, never more than a small fraction of [extent].
double rubberBand(double overscroll, double extent) {
  if (!overscroll.isFinite || extent <= 0) return 0;
  final limit = math.min(extent * 0.12, 56.0);
  final x = overscroll.abs();
  return overscroll.sign * (1 - 1 / (x * 0.55 / limit + 1)) * limit;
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
///
/// A single page curls over the whole canvas ([sheet] null) and its back
/// is a washed mirror of its front. On a spread the sheet is the right
/// half of the canvas, [under] is the whole spread beneath it, and [back]
/// is the page printed on the leaf's other side — shown the right way
/// round as the leaf turns over, like a real book.
class PageCurlPainter extends CustomPainter {
  PageCurlPainter({
    required this.shader,
    required this.front,
    required this.under,
    this.geometry,
    this.liveGeometry,
    required this.paper,
    required this.dark,
    this.back,
    this.sheet,
  }) : super(repaint: liveGeometry);

  final ui.FragmentShader shader;

  /// The turning sheet.
  final ui.Image front;

  /// What is revealed beneath it (canvas-sized).
  final ui.Image under;

  /// The sheet's reverse side; null = a washed mirror of [front].
  final ui.Image? back;

  /// The sheet's rect on the canvas; null = the whole canvas.
  final Rect? sheet;
  final CurlGeometry? geometry;

  /// The fold as it moves: when given, the painter repaints on its own as
  /// it changes (nothing above it rebuilds) and [geometry] is ignored.
  final ValueListenable<CurlGeometry?>? liveGeometry;
  final Color paper;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final live = liveGeometry;
    var g = live == null ? geometry : live.value;
    if (g != null && !_sane(g)) g = null;
    final rect = sheet ?? Offset.zero & size;
    if (g == null) {
      // Lying flat: the page beneath, and the front sheet on top of it.
      if (sheet != null) {
        paintImage(
          canvas: canvas,
          rect: Offset.zero & size,
          image: under,
          filterQuality: FilterQuality.medium,
        );
      }
      paintImage(
        canvas: canvas,
        rect: rect,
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
      ..setFloat(i++, rect.left)
      ..setFloat(i++, rect.top)
      ..setFloat(i++, rect.width)
      ..setFloat(i++, rect.height)
      ..setFloat(i++, back == null ? 0.0 : 1.0)
      ..setImageSampler(0, front)
      ..setImageSampler(1, under)
      ..setImageSampler(2, back ?? front);
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
  }

  /// A fold the shader can draw: finite, a unit direction, a real bend.
  static bool _sane(CurlGeometry g) =>
      g.origin.dx.isFinite &&
      g.origin.dy.isFinite &&
      g.radius.isFinite &&
      g.radius > 0 &&
      (g.direction.distance - 1).abs() < 1e-3;

  @override
  bool shouldRepaint(PageCurlPainter old) =>
      old.geometry != geometry ||
      old.liveGeometry != liveGeometry ||
      old.front != front ||
      old.under != under ||
      old.back != back ||
      old.sheet != sheet ||
      old.paper != paper ||
      old.dark != dark;
}
