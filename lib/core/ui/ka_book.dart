import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';

/// A book as an object, not a picture: the cover face (any widget: real
/// art or a generated jacket) bound to a spine, a block of pages showing
/// along the fore-edge, light falling from the top, and a soft contact
/// shadow where it rests. With a [tilt] it turns a few degrees on its
/// spine, so the page block shows its thickness in perspective.
///
/// It fills its parent (give it a 2:3 box). Everything scales with the
/// width, so it reads right from a 40pt thumbnail to a hero. This is the
/// only place a book is drawn: covers in the library, shelves, the detail
/// hero, the "open the book" transition and the generated-cover previews
/// all go through it.
///
/// Elevation in the Ink & Light system belongs to book objects alone:
/// nothing else on a page casts a shadow.
class KaBookObject extends StatelessWidget {
  const KaBookObject({
    super.key,
    required this.cover,
    this.tilt = 0,
    this.lift = 1,
    this.radius = 4,
    this.shadow = true,
    this.pages = true,
  });

  /// The jacket, filling the cover face.
  final Widget cover;

  /// Radians the book is turned on its spine (0 – 0.4). 0 = face on.
  final double tilt;

  /// Shadow strength: 1 on a shelf, ~1.6 for a hero lifted off the page.
  final double lift;

  /// Fore-edge corner radius (the spine side is tighter).
  final double radius;

  final bool shadow;

  /// Show the page block along the fore-edge.
  final bool pages;

  @override
  Widget build(BuildContext context) {
    final dark = KaTheme.of(context).isDark;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : 120.0;
        final h = c.maxHeight.isFinite ? c.maxHeight : w * 1.5;
        final small = w < 56;
        // Page block depth: a few points, more with a tilt.
        final depth = !pages || small
            ? 0.0
            : (w * (0.02 + tilt * 0.1)).clamp(1.5, 9.0);
        final r = math.min(radius, w * 0.06);
        final shape = BorderRadius.only(
          topLeft: Radius.circular(r * 0.3),
          bottomLeft: Radius.circular(r * 0.3),
          topRight: Radius.circular(r),
          bottomRight: Radius.circular(r),
        );
        final faceW = w - depth;
        // Turned on its spine, the fore-edge comes toward you: the face
        // grows a little toward its right edge and the page block shows
        // beside it, narrowing as it goes back.
        const perspective = 0.0016;
        final sinT = math.sin(tilt), cosT = math.cos(tilt);
        final wRight = 1 - perspective * faceW * sinT;
        final rightX = tilt > 0 ? faceW * cosT / wRight : faceW;
        final rightH = tilt > 0 ? h / wRight : h;

        Widget face = ClipRRect(
          borderRadius: shape,
          child: Stack(
            fit: StackFit.expand,
            children: [
              cover,
              IgnorePointer(
                child: CustomPaint(painter: _FinishPainter(dark: dark)),
              ),
            ],
          ),
        );
        if (tilt > 0) {
          face = Transform(
            alignment: Alignment.centerLeft,
            transform: Matrix4.identity()
              ..setEntry(3, 2, perspective)
              ..rotateY(tilt),
            child: face,
          );
        }

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (shadow) ...[
              // Contact shadow: a tight, dark ellipse where the book
              // touches the page, so it rests rather than floats.
              Positioned(
                left: w * 0.02,
                right: depth * 0.4,
                bottom: -w * 0.012,
                height: math.max(3, w * 0.05),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.all(
                      Radius.elliptical(w, w * 0.05),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: (dark ? 0.6 : 0.32) * lift.clamp(0.4, 2.0),
                        ),
                        blurRadius: 2 + w * 0.03,
                        spreadRadius: -w * 0.004,
                      ),
                    ],
                  ),
                ),
              ),
              // Ambient: long and soft, falling away from the light.
              Positioned(
                left: w * 0.06,
                right: depth + w * 0.04,
                top: h * 0.1,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: (dark ? 0.5 : 0.2) * lift.clamp(0.0, 2.0),
                        ),
                        blurRadius: w * 0.16 * lift,
                        offset: Offset(w * 0.02, w * 0.07 * lift),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (depth > 0)
              Positioned(
                left: rightX - 1.5,
                width: depth + 1.5,
                top: -(rightH - h) / 2,
                bottom: -(rightH - h) / 2,
                child: CustomPaint(
                  painter: _PageBlockPainter(radius: r, tilt: tilt, dark: dark),
                ),
              ),
            Positioned(left: 0, top: 0, bottom: 0, width: faceW, child: face),
          ],
        );
      },
    );
  }
}

/// The page block along the fore-edge: paper with fine leaf lines,
/// narrowing toward its far end in perspective.
class _PageBlockPainter extends CustomPainter {
  _PageBlockPainter({
    required this.radius,
    required this.tilt,
    required this.dark,
  });

  final double radius;
  final double tilt;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // In perspective the far edge is shorter.
    final inset = tilt > 0 ? h * tilt * 0.035 + radius * 0.4 : radius * 0.7;
    final path = Path()
      ..moveTo(0, radius * 0.2)
      ..lineTo(w - 0.5, inset)
      ..quadraticBezierTo(w, inset, w, inset + radius * 0.6)
      ..lineTo(w, h - inset - radius * 0.6)
      ..quadraticBezierTo(w, h - inset, w - 0.5, h - inset)
      ..lineTo(0, h - radius * 0.2)
      ..close();
    final rect = Offset.zero & size;
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.topRight,
          [
            const Color(0xFFD9D0BF),
            const Color(0xFFF3EDE2),
            const Color(0xFFE6DDCC),
          ],
          [0, 0.45, 1],
        ),
    );
    final leaf = Paint()
      ..color = const Color(0xFFB9AE99).withValues(alpha: 0.7)
      ..strokeWidth = 0.4;
    final n = math.max(2, (w / 1.6).floor());
    for (var i = 1; i < n; i++) {
      final x = w * i / n;
      final top = inset * x / w + 1;
      canvas.drawLine(Offset(x, top), Offset(x, h - top), leaf);
    }
    // The block sits a shade in shadow on a dark page.
    if (dark) {
      canvas.drawPath(
        path,
        Paint()..color = Colors.black.withValues(alpha: 0.18),
      );
    }
  }

  @override
  bool shouldRepaint(_PageBlockPainter old) =>
      old.radius != radius || old.tilt != tilt || old.dark != dark;
}

/// Spine shading, the hinge crease, light from the top and a fine edge
/// over the cover art: what makes a jacket read as cloth over board.
class _FinishPainter extends CustomPainter {
  const _FinishPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final spine = w * 0.065;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, spine * 1.7, h),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(spine * 1.7, 0),
          [
            Colors.black.withValues(alpha: 0.3),
            Colors.white.withValues(alpha: 0.12),
            Colors.black.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.06),
            Colors.transparent,
          ],
          [0.0, 0.3, 0.55, 0.7, 1.0],
        ),
    );
    final all = Offset.zero & size;
    // Lamplight from above and to the left, a sheen across the board.
    canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(w * 0.6, h),
          [
            Colors.white.withValues(alpha: 0.1),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.1),
          ],
          [0.0, 0.5, 1.0],
        ),
    );
    canvas.drawRect(
      all.deflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = Colors.black.withValues(alpha: dark ? 0.2 : 0.12),
    );
  }

  @override
  bool shouldRepaint(_FinishPainter old) => old.dark != dark;
}

/// The shelf a row of books stands on: a heavy ink rule with a lighter
/// lip along its top and a shadow under it. Draw it under the books'
/// feet; in a grid each tile draws its own stretch (with [overhang] into
/// the gutter) so a row's stretches join into one shelf.
class KaShelfPlank extends StatelessWidget {
  const KaShelfPlank({super.key, this.overhang = 0});

  /// How far the plank reaches past each side (half the grid gap).
  final double overhang;

  static const double height = 9;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final board = ka.isDark
        ? Color.lerp(ka.canvas, ka.ink, 0.1)!
        : Color.lerp(ka.canvas, ka.ink, 0.17)!;
    final top = ka.isDark
        ? Color.lerp(ka.canvas, ka.ink, 0.24)!
        : Color.lerp(ka.canvas, ka.ink, 0.06)!;
    return ExcludeSemantics(
      child: SizedBox(
        height: height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -overhang,
              right: -overhang,
              top: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: ka.isDark ? 0.55 : 0.16,
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The shelf's top, catching the lamp.
                    Container(height: 2.5, color: top),
                    // Its front edge, a shade deeper.
                    Expanded(child: ColoredBox(color: board)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A shelf: a titled, horizontally scrolling row of book objects standing
/// on one long [KaShelfPlank], their captions below it like shelf labels.
///
/// [itemBuilder] builds each book's whole slot (book and caption) at
/// [bookWidth]; the shelf owns spacing, the plank and the scroll.
class KaShelf extends StatelessWidget {
  const KaShelf({
    super.key,
    required this.itemCount,
    required this.bookBuilder,
    this.captionBuilder,
    this.bookWidth = 104,
    this.captionHeight = 0,
    this.padding = EdgeInsets.zero,
    this.gap = KaSpace.xl,
  });

  final int itemCount;

  /// The book itself (a [KaBookObject] in a 2:3 box of [bookWidth]).
  final Widget Function(BuildContext context, int index) bookBuilder;

  /// Its label under the plank.
  final Widget Function(BuildContext context, int index)? captionBuilder;
  final double bookWidth;
  final double captionHeight;
  final EdgeInsets padding;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final bookH = bookWidth * 1.5;
    final total =
        bookH +
        KaShelfPlank.height +
        (captionBuilder == null ? 0 : 10 + captionHeight);
    return SizedBox(
      height: total + 8,
      child: Stack(
        children: [
          // One plank under the whole row, edge to edge.
          Positioned(
            left: 0,
            right: 0,
            top: bookH,
            child: const KaShelfPlank(),
          ),
          ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: padding,
            itemCount: itemCount,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, i) => SizedBox(
              width: bookWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: bookWidth,
                    height: bookH,
                    child: bookBuilder(context, i),
                  ),
                  if (captionBuilder != null) ...[
                    const SizedBox(height: KaShelfPlank.height + 10),
                    SizedBox(
                      height: captionHeight,
                      child: captionBuilder!(context, i),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
