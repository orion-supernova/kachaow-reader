import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../player/reader_dock.dart';
import '../../core/nav/ka_book_route.dart';
import 'book_card.dart' show BookCard, librarySingleColumn;
import 'cover_art.dart';
import 'cover_tone.dart';

double _progressOf(Book b) =>
    b.tokenCount < 2 ? 0 : b.currentToken / (b.tokenCount - 1);

/// Books started and not finished, most recently opened first, without
/// [except] (the continue-reading hero's book).
List<Book> inProgressShelf(List<Book> books, {Book? except}) {
  final list = [
    for (final b in books)
      if (b.lastOpenedAt != null &&
          b.id != except?.id &&
          _progressOf(b) > 0.001 &&
          _progressOf(b) < 0.999)
        b,
  ]..sort((a, b) => b.lastOpenedAt!.compareTo(a.lastOpenedAt!));
  return list.take(12).toList();
}

/// The newest imports, newest first.
List<Book> recentlyAddedShelf(List<Book> books) {
  final list = [...books]..sort((a, b) => b.importedAt.compareTo(a.importedAt));
  return list.take(12).toList();
}

/// Whether [book] matches a library search: every word of [query] found
/// in the title, author or publisher, ignoring case and Turkish dotted /
/// dotless i.
bool bookMatches(Book book, String query) {
  final hay = _fold('${book.title} ${book.author} ${book.publisher ?? ''}');
  for (final word in _fold(query).split(RegExp(r'\s+'))) {
    if (word.isEmpty) continue;
    if (!hay.contains(word)) return false;
  }
  return true;
}

String _fold(String s) => s
    .replaceAll('İ', 'i')
    .replaceAll('I', 'i')
    .replaceAll('ı', 'i')
    .toLowerCase();

/// The library's search: the system's ruled search line ([KaSearchField])
/// with the library's hint, filtering as you type.
class LibrarySearchField extends StatelessWidget {
  const LibrarySearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaSearchField(
      controller: controller,
      hint: l10n.uxSearchLibrary,
      clearLabel: l10n.uxSearchClear,
      onChanged: onChanged,
      onClear: () {
        Haptics.tick();
        onChanged('');
        FocusManager.instance.primaryFocus?.unfocus();
      },
    );
  }
}

/// A titled shelf of books ("Jump back in", "Recently added"): the
/// section's running head, then the books standing on one long plank
/// ([KaShelf]), each labelled beneath it.
class BookShelf extends StatelessWidget {
  const BookShelf({
    super.key,
    required this.title,
    required this.books,
    required this.onOpen,
    required this.gutter,
    this.showProgress = false,
  });

  final String title;
  final List<Book> books;
  final void Function(Book book) onOpen;
  final double gutter;

  /// Show how far each book is read (the in-progress shelf).
  final bool showProgress;

  static const double coverWidth = 100;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final caption =
        (scaler.scale(14) * 1.3 * 2).ceilToDouble() +
        KaSpace.xs +
        (scaler.scale(13) * 1.4).ceilToDouble();
    final header = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(gutter, 0, gutter, KaSpace.l),
      child: KaSectionHeader(title: title),
    );
    // Large text: the shelf becomes a column of rows, so every title can
    // wrap in full instead of being cut to one line under a cover.
    if (librarySingleColumn(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          for (final (i, book) in books.indexed)
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, i == 0 ? 0 : 14, gutter, 0),
              child: _ShelfTile(
                book: book,
                showProgress: showProgress,
                onTap: () => onOpen(book),
                row: true,
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        KaShelf(
          itemCount: books.length,
          bookWidth: coverWidth,
          captionHeight: caption,
          padding: EdgeInsets.symmetric(horizontal: gutter),
          bookBuilder: (context, i) => _ShelfTile(
            book: books[i],
            showProgress: showProgress,
            onTap: () => onOpen(books[i]),
          ),
          captionBuilder: (context, i) =>
              _ShelfCaption(book: books[i], showProgress: showProgress),
        ),
      ],
    );
  }
}

/// A shelf book's label under the plank: the title in serif and, on the
/// in-progress shelf, a short progress line ending in the dot.
class _ShelfCaption extends StatelessWidget {
  const _ShelfCaption({required this.book, required this.showProgress});

  final Book book;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final percent = (_progressOf(book) * 100).floor().clamp(0, 99);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ka.serif(size: 14).copyWith(height: 1.3),
          ),
          const SizedBox(height: KaSpace.xs),
          if (showProgress)
            Row(
              children: [
                Expanded(
                  child: KaDotProgress(
                    value: _progressOf(book),
                    dot: 5,
                    thickness: 1.2,
                  ),
                ),
                const SizedBox(width: KaSpace.s),
                Text(
                  l10n.lib2Percent(percent),
                  style: ka.tabular(ka.marginNote.copyWith(fontSize: 13)),
                ),
              ],
            )
          else
            Text(
              book.author.isNotEmpty ? book.author : ' ',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.marginNote.copyWith(fontSize: 13),
            ),
        ],
      ),
    );
  }
}

class _ShelfTile extends StatelessWidget {
  const _ShelfTile({
    required this.book,
    required this.showProgress,
    required this.onTap,
    this.row = false,
  });

  final Book book;
  final bool showProgress;
  final VoidCallback onTap;

  /// A small book beside a wrapping caption (large text).
  final bool row;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final percent = (_progressOf(book) * 100).floor().clamp(0, 99);
    final sub = showProgress
        ? l10n.uiPercentRead(percent)
        : (book.author.isNotEmpty ? book.author : ' ');
    final object = KaBookOrigin(
      bookId: book.id,
      child: BookCoverArt(book: book, radius: KaRadius.cover),
    );
    return KaPressable(
      onTap: () {
        Haptics.tap();
        onTap();
      },
      pressedScale: 0.96,
      semanticLabel: showProgress
          ? '${book.title}, ${l10n.uiPercentRead(percent)}'
          : (book.author.isEmpty
                ? book.title
                : '${book.title}, ${book.author}'),
      child: ExcludeSemantics(
        child: row
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: BookCard.rowCoverWidth,
                    height: BookCard.rowCoverWidth * 1.5,
                    child: object,
                  ),
                  const SizedBox(width: KaSpace.l),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(book.title, style: ka.serif(size: 16)),
                        if (sub.trim().isNotEmpty)
                          Text(sub, style: ka.tabular(ka.marginNote)),
                        if (showProgress) ...[
                          const SizedBox(height: KaSpace.s),
                          KaDotProgress(value: _progressOf(book), dot: 5),
                        ],
                      ],
                    ),
                  ),
                ],
              )
            : object,
      ),
    );
  }
}

/// No book matches the search.
class LibraryNoResults extends StatelessWidget {
  const LibraryNoResults({super.key, required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaEmptyState(
      compact: true,
      icon: context.icons.search,
      title: l10n.uxNoSearchResults(query.trim()),
      message: l10n.uxNoSearchResultsHint,
    );
  }
}

/// Opens [book] in the reader (the in-progress shelf skips the detail page,
/// as the continue-reading hero does).
void openShelfBook(BuildContext context, Book book) =>
    openReader(context, book);

/// The library while its books are being read: the spread's outline and
/// a shelf of books as soft shimmering shapes.
class LibrarySkeleton extends StatelessWidget {
  const LibrarySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KaSkeleton(width: 140, height: 14),
          const SizedBox(height: KaSpace.m),
          const KaRule.section(),
          const SizedBox(height: KaSpace.xl),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const KaSkeleton(width: 120, height: 180, radius: KaRadius.cover),
              const SizedBox(width: KaSpace.xl),
              Expanded(
                child: Column(
                  children: [
                    for (var i = 0; i < 6; i++) ...[
                      const KaSkeleton(height: 16),
                      const SizedBox(height: KaSpace.m),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: KaSpace.section),
          const KaSkeleton(width: 150, height: 22),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: KaSpace.xl),
                  const KaSkeleton(
                    width: BookShelf.coverWidth,
                    height: BookShelf.coverWidth * 1.5,
                    radius: KaRadius.cover,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The library's stage light: the top of the screen glows in the colour of
/// the book you're reading (its cover's tone), pooling behind the
/// continue-reading hero and dissolving into the canvas further down —
/// so opening the app feels like walking back into that book's room.
///
/// The light drifts up and fades a little faster than the page scrolls
/// (a gentle parallax), and is gone by the time the shelves arrive. With
/// no book under way it falls back to a faint wash of the accent.
class LibraryAmbience extends StatelessWidget {
  const LibraryAmbience({
    super.key,
    required this.book,
    required this.scroll,
    required this.height,
  });

  final Book? book;
  final ScrollController scroll;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    Widget glow(Color light, double intensity, {bool guardFaint = true}) =>
        ListenableBuilder(
          listenable: scroll,
          builder: (context, child) {
            final o = scroll.hasClients
                ? scroll.offset.clamp(0.0, height).toDouble()
                : 0.0;
            if (o >= height) return const SizedBox.shrink();
            return Transform.translate(
              offset: Offset(0, -o * 0.35),
              child: Opacity(opacity: 1 - o / height, child: child),
            );
          },
          child: SizedBox(
            height: height,
            // Behind the hero no faint-tier text lives in the light (title,
            // search, hero and shelf titles are ink, muted or accent), so it
            // may glow as far as muted text allows. The empty library's
            // "Works with" caption is faint: that light stays guarded.
            child: KaAmbientGlow(
              color: light,
              intensity: intensity,
              focus: const Alignment(-0.75, 0.05),
              guardFaint: guardFaint,
            ),
          ),
        );
    final b = book;
    if (b == null) {
      return glow(KaAmbientGlow.lightFor(ka.accent, ka), 0.35);
    }
    return CoverToneBuilder(
      book: b,
      // Lamplight: the cover's colour warmed toward a bulb's.
      builder: (context, tone) => glow(
        KaAmbientGlow.lightFor(KaLamplight.warm(tone), ka),
        1,
        guardFaint: false,
      ),
    );
  }
}
