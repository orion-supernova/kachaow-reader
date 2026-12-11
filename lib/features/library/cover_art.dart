import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import 'cover_generator.dart';

/// The physical finish every cover gets, generated or real: a slightly
/// squarer spine side, a hinge crease and spine shading, a sliver of page
/// block on the fore-edge, and a soft two-layer shadow. Everything scales
/// with the width, so it reads right from a 40pt thumbnail to the hero.
class BookCoverFrame extends StatelessWidget {
  const BookCoverFrame({
    super.key,
    required this.child,
    this.radius = 6,
    this.shadow = true,
    this.elevation = 1,
  });

  /// The artwork, filling the cover face.
  final Widget child;

  /// Fore-edge corner radius (the spine side is tighter).
  final double radius;
  final bool shadow;

  /// Shadow strength multiplier (the detail hero lifts higher).
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final dark = KaTheme.of(context).brightness == Brightness.dark;
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth.isFinite ? c.maxWidth : 120.0;
        final edge = w < 56 ? 0.0 : (w * 0.018).clamp(1.5, 4.0);
        final r = math.min(radius, w * 0.08);
        final shape = BorderRadius.only(
          topLeft: Radius.circular(r * 0.35),
          bottomLeft: Radius.circular(r * 0.35),
          topRight: Radius.circular(r),
          bottomRight: Radius.circular(r),
        );
        final shadows = shadow
            ? [
                // Contact shadow: grounds the book.
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.45 : 0.20),
                  blurRadius: 1.5 + w * 0.012,
                  offset: Offset(0, 0.5 + w * 0.006),
                ),
                // Ambient: soft, wide, falling down.
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (dark ? 0.42 : 0.16) * elevation.clamp(0.0, 2.0),
                  ),
                  blurRadius: w * 0.12 * elevation,
                  spreadRadius: -w * 0.01,
                  offset: Offset(0, w * 0.06 * elevation),
                ),
              ]
            : null;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (edge > 0)
              // The page block, peeking past the fore-edge.
              Positioned(
                left: w * 0.3,
                right: 0,
                top: edge * 0.9,
                bottom: edge * 0.9,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.horizontal(
                      right: Radius.circular(r * 0.8),
                    ),
                    boxShadow: shadows,
                  ),
                  child: CustomPaint(painter: _PagesPainter(r * 0.8)),
                ),
              ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              right: edge,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  boxShadow: shadows,
                ),
                child: ClipRRect(
                  borderRadius: shape,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      child,
                      const IgnorePointer(
                        child: CustomPaint(painter: _FinishPainter()),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Paper edge with a few fine leaf lines.
class _PagesPainter extends CustomPainter {
  _PagesPainter(this.radius);

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndCorners(
      Offset.zero & size,
      topRight: Radius.circular(radius),
      bottomRight: Radius.circular(radius),
    );
    canvas.drawRRect(rrect, Paint()..color = const Color(0xFFF1ECE2));
    final line = Paint()
      ..color = const Color(0xFFCFC6B6)
      ..strokeWidth = 0.5;
    for (var i = 1; i <= 3; i++) {
      final x = size.width - size.width * 0.0 - i * 0.9;
      canvas.drawLine(
        Offset(x, radius * 0.6),
        Offset(x, size.height - radius * 0.6),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_PagesPainter old) => old.radius != radius;
}

/// Spine shading, hinge crease and a faint top light over the artwork.
class _FinishPainter extends CustomPainter {
  const _FinishPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final spine = w * 0.06;
    final spineRect = Rect.fromLTWH(0, 0, spine * 1.6, h);
    canvas.drawRect(
      spineRect,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(spine * 1.6, 0),
          [
            Colors.black.withValues(alpha: 0.26),
            Colors.white.withValues(alpha: 0.10),
            Colors.black.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.05),
            Colors.transparent,
          ],
          [0.0, 0.34, 0.58, 0.72, 1.0],
        ),
    );
    // Light falling from the top.
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          [
            Colors.white.withValues(alpha: 0.07),
            Colors.transparent,
            Colors.black.withValues(alpha: 0.07),
          ],
          [0.0, 0.45, 1.0],
        ),
    );
    // A hairline edge so pale jackets don't melt into a pale canvas.
    canvas.drawRect(
      all.deflate(0.25),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5
        ..color = Colors.black.withValues(alpha: 0.10),
    );
  }

  @override
  bool shouldRepaint(_FinishPainter old) => false;
}

/// The one way a book cover is drawn — shared by the grid card, the detail
/// screen and the hero flight between them, so the transition is seamless.
/// Generated jacket underneath, real cover art on top when present, all in
/// a [BookCoverFrame].
class BookCoverArt extends StatelessWidget {
  const BookCoverArt({
    super.key,
    required this.book,
    this.radius = 6,
    this.showProgress = false,
    this.shadow = true,
    this.elevation = 1,
  });

  final Book book;
  final double radius;

  /// A thin progress sliver along the bottom edge (off by default: cards
  /// show progress in their caption).
  final bool showProgress;
  final bool shadow;
  final double elevation;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final coverFile = CoverPaths.resolve(book.coverPath);
    return BookCoverFrame(
      radius: radius,
      shadow: shadow,
      elevation: elevation,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The generated jacket always paints so covers never leak white —
          // it doubles as the cover for books with no art and the backdrop
          // during image load. No existsSync: that's sync I/O per frame;
          // a missing file just falls through via errorBuilder.
          GeneratedCover(
            title: book.title,
            // A saved web article wears its site's name, like a magazine.
            author: book.format == 'web' && (book.publisher ?? '').isNotEmpty
                ? book.publisher!
                : book.author,
            seed: book.coverSeed,
            format: book.format,
          ),
          if (coverFile != null)
            Image.file(
              File(coverFile),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          if (showProgress && _progress > 0.001)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                height: 3,
                color: Colors.black.withValues(alpha: 0.25),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: _progress.clamp(0, 1),
                  child: Container(color: ka.accent),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A soft colour wash taken from a book's cover: the cover itself, blown
/// up and heavily blurred. Works the same for generated and real art.
class BookCoverWash extends StatelessWidget {
  const BookCoverWash({super.key, required this.book, this.sigma = 48});

  final Book book;
  final double sigma;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: TileMode.mirror,
          ),
          child: Transform.scale(
            scale: 1.3,
            child: BookCoverArt(book: book, radius: 0, shadow: false),
          ),
        ),
      ),
    );
  }
}

/// Hero wrapper for a book's cover. Same tag everywhere = the cover art
/// itself flies between the library grid and the detail screen.
class BookCoverHero extends StatelessWidget {
  const BookCoverHero({
    super.key,
    required this.book,
    this.radius = 6,
    this.showProgress = false,
    this.elevation = 1,
  });

  final Book book;
  final double radius;
  final bool showProgress;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'cover-${book.id}',
      // Fly the destination's framed cover, so corners, spine and shadow
      // stay put for the whole transition.
      flightShuttleBuilder: (_, animation, _, _, toContext) {
        final target = toContext.widget as Hero;
        return target.child;
      },
      child: BookCoverArt(
        book: book,
        radius: radius,
        showProgress: showProgress,
        elevation: elevation,
      ),
    );
  }
}
