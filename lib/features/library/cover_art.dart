import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/nav/ka_book_route.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import 'cover_generator.dart';

/// The physical finish every cover gets, generated or real: the book
/// object of the design system ([KaBookObject]) — spine, page block,
/// lamplight and contact shadow. Kept as the library's name for it.
class BookCoverFrame extends StatelessWidget {
  const BookCoverFrame({
    super.key,
    required this.child,
    this.radius = KaRadius.cover,
    this.shadow = true,
    this.elevation = 1,
    this.tilt = 0,
  });

  /// The artwork, filling the cover face.
  final Widget child;

  /// Fore-edge corner radius (the spine side is tighter).
  final double radius;
  final bool shadow;

  /// Shadow strength multiplier (the detail hero lifts higher).
  final double elevation;

  /// Radians the book is turned on its spine.
  final double tilt;

  @override
  Widget build(BuildContext context) => KaBookObject(
    cover: child,
    radius: radius,
    shadow: shadow,
    lift: elevation,
    tilt: tilt,
  );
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
    this.tilt = 0,
    this.frame = true,
  });

  final Book book;
  final double radius;

  /// A thin progress sliver along the bottom edge (off by default: cards
  /// show progress in their caption).
  final bool showProgress;
  final bool shadow;
  final double elevation;

  /// Radians the book is turned on its spine (see [KaBookObject]).
  final double tilt;

  /// Draw the book object around the art (false: the bare jacket, for a
  /// transition that draws its own book).
  final bool frame;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  @override
  Widget build(BuildContext context) {
    final coverFile = CoverPaths.resolve(book.coverPath);
    final art = Stack(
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
            left: KaSpace.s,
            right: KaSpace.s,
            bottom: KaSpace.s,
            child: KaDotProgress(value: _progress, onArt: true, dot: 5),
          ),
      ],
    );
    if (!frame) return art;
    return BookCoverFrame(
      radius: radius,
      shadow: shadow,
      elevation: elevation,
      tilt: tilt,
      child: art,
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
    this.tilt = 0,
  });

  final Book book;
  final double radius;
  final bool showProgress;
  final double elevation;
  final double tilt;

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
      // The cover is also where the book opens from (see KaBookOrigin).
      child: KaBookOrigin(
        bookId: book.id,
        child: BookCoverArt(
          book: book,
          radius: radius,
          showProgress: showProgress,
          elevation: elevation,
          tilt: tilt,
        ),
      ),
    );
  }
}
