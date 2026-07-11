import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import 'cover_generator.dart';

/// The one way a book cover is drawn — shared by the grid card, the detail
/// screen and the hero flight between them, so the transition is seamless.
/// Generated gradient underneath, real cover art on top when present, and
/// an optional progress sliver pinned to the bottom edge.
class BookCoverArt extends StatelessWidget {
  const BookCoverArt({
    super.key,
    required this.book,
    this.radius = 8,
    this.showProgress = true,
  });

  final Book book;
  final double radius;
  final bool showProgress;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final coverFile = CoverPaths.resolve(book.coverPath);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The generated bed always paints so covers never leak white —
          // it doubles as the cover for books with no art and the backdrop
          // during image load. No existsSync: that's sync I/O per frame;
          // a missing file just falls through via errorBuilder.
          GeneratedCover(
            title: book.title,
            author: book.author,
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

/// Hero wrapper for a book's cover. Same tag everywhere = the cover art
/// itself flies between the library grid and the detail screen.
class BookCoverHero extends StatelessWidget {
  const BookCoverHero({
    super.key,
    required this.book,
    this.radius = 8,
    this.showProgress = true,
  });

  final Book book;
  final double radius;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'cover-${book.id}',
      // Round the corners during flight too, or the art pops square for
      // exactly the duration of the transition.
      flightShuttleBuilder: (_, animation, _, _, toContext) {
        final target = toContext.widget as Hero;
        return target.child;
      },
      child: BookCoverArt(
        book: book,
        radius: radius,
        showProgress: showProgress,
      ),
    );
  }
}
