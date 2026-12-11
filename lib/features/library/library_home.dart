import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../player/reader_dock.dart';
import 'book_card.dart' show BookCard, LibraryProgressBar, librarySingleColumn;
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

/// The library's search field: a soft pill with a magnifier, filtering as
/// you type, with a clear button once there's something to clear.
class LibrarySearchField extends StatefulWidget {
  const LibrarySearchField({
    super.key,
    required this.controller,
    required this.onChanged,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  State<LibrarySearchField> createState() => _LibrarySearchFieldState();
}

class _LibrarySearchFieldState extends State<LibrarySearchField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) {
        final hasText = value.text.isNotEmpty;
        return AnimatedContainer(
          duration: KaMotion.duration(context, KaMotion.quick),
          constraints: BoxConstraints(minHeight: KaA11y.minTarget(context)),
          decoration: BoxDecoration(
            color: ka.fill,
            borderRadius: BorderRadius.circular(KaRadius.md),
          ),
          child: Row(
            children: [
              const SizedBox(width: 12),
              Icon(context.icons.search, size: 18, color: ka.inkMuted),
              const SizedBox(width: 8),
              Expanded(
                // The field itself is the whole pill's height, so its tap
                // target meets the platform minimum.
                child: SizedBox(
                  height: math.max(
                    KaA11y.minTarget(context),
                    MediaQuery.textScalerOf(context).scale(16) * 1.35 + 14,
                  ),
                  child: TextField(
                    expands: true,
                    maxLines: null,
                    textAlignVertical: TextAlignVertical.center,
                    controller: widget.controller,
                    focusNode: _focus,
                    onChanged: widget.onChanged,
                    textInputAction: TextInputAction.search,
                    style: ka.ui(size: 16),
                    cursorColor: ka.accent,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: l10n.uxSearchLibrary,
                      hintStyle: ka.ui(size: 16, color: ka.inkMuted),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
              ),
              AnimatedSwitcher(
                duration: KaMotion.duration(context, KaMotion.quick),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(scale: a, child: c),
                ),
                child: hasText
                    ? KaIconButton(
                        key: const ValueKey('clear'),
                        icon: context.icons.close,
                        tooltip: l10n.uxSearchClear,
                        size: 24,
                        iconSize: 13,
                        onPressed: () {
                          Haptics.tick();
                          widget.controller.clear();
                          widget.onChanged('');
                          _focus.unfocus();
                        },
                      )
                    : const SizedBox(width: 12, key: ValueKey('none')),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A titled horizontal row of covers ("Jump back in", "Recently added").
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

  static const double coverWidth = 108;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    // Cover + gap + two caption lines, grown with the text size.
    final height =
        coverWidth * 1.5 +
        10 +
        (scaler.scale(13.5) * 1.3).ceilToDouble() +
        (scaler.scale(12) * 1.3).ceilToDouble() +
        10;
    // Large text: the shelf becomes a column of rows, so every title can
    // wrap in full instead of being cut to one line under a cover.
    if (librarySingleColumn(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
            child: KaSectionHeader(title: title),
          ),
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
        Padding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
          child: KaSectionHeader(title: title),
        ),
        SizedBox(
          height: height,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: gutter),
            itemCount: books.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (context, i) => _ShelfTile(
              book: books[i],
              showProgress: showProgress,
              onTap: () => onOpen(books[i]),
            ),
          ),
        ),
      ],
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

  /// A small cover beside a wrapping caption (large text).
  final bool row;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final percent = (_progressOf(book) * 100).floor().clamp(0, 99);
    final sub = showProgress
        ? l10n.uiPercentRead(percent)
        : (book.author.isNotEmpty ? book.author : ' ');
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
      child: row
          ? ExcludeSemantics(child: _row(ka, sub))
          : SizedBox(
              width: BookShelf.coverWidth,
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: BookShelf.coverWidth,
                      height: BookShelf.coverWidth * 1.5,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: BookCoverArt(
                              book: book,
                              radius: KaRadius.cover,
                            ),
                          ),
                          if (showProgress)
                            Positioned(
                              left: 8,
                              right: 8,
                              bottom: 8,
                              child: LibraryProgressBar(
                                value: _progressOf(book),
                                height: 3,
                                track: Colors.black.withValues(alpha: 0.35),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 13.5, weight: FontWeight.w600),
                    ),
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.tabular(ka.ui(size: 12, color: ka.inkMuted)),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

extension on _ShelfTile {
  Widget _row(KaTheme ka, String sub) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: BookCard.rowCoverWidth,
        height: BookCard.rowCoverWidth * 1.5,
        child: Stack(
          children: [
            Positioned.fill(
              child: BookCoverArt(book: book, radius: KaRadius.cover),
            ),
            if (showProgress)
              Positioned(
                left: 6,
                right: 6,
                bottom: 6,
                child: LibraryProgressBar(
                  value: _progressOf(book),
                  height: 3,
                  track: Colors.black.withValues(alpha: 0.35),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(book.title, style: ka.ui(size: 13.5, weight: FontWeight.w600)),
            if (sub.trim().isNotEmpty)
              Text(sub, style: ka.tabular(ka.ui(size: 12, color: ka.inkMuted))),
          ],
        ),
      ),
    ],
  );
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

/// The library while its books are being read: the hero card and a shelf
/// of covers as soft shimmering shapes.
class LibrarySkeleton extends StatelessWidget {
  const LibrarySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const KaSkeleton(height: 236, radius: KaRadius.xl),
          const SizedBox(height: KaSpace.section),
          const KaSkeleton(width: 150, height: 22),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Row(
              children: [
                for (var i = 0; i < 4; i++) ...[
                  if (i > 0) const SizedBox(width: 14),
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
              focus: const Alignment(-0.7, -0.15),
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
      builder: (context, tone) =>
          glow(KaAmbientGlow.lightFor(tone, ka), 1, guardFaint: false),
    );
  }
}
