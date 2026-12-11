import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/links/open_link.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../stats/stats_screen.dart' show formatMinutes, formatCount;
import 'book_card.dart' show estimatePages, LibraryProgressBar;
import 'collection_chips.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'cover_tone.dart';
import 'format_label.dart';
import '../player/reader_dock.dart';

/// A book's page: the cover hero-flies here from the library grid and sits
/// on its own stage, lit by its own colour ([KaAmbientGlow], the same
/// light as the library hero); then the title in the hero type, one
/// primary "Continue / Start reading" action, a tonal "Add to collection",
/// your reading in this book, and the details in grouped cards.
class BookDetailScreen extends ConsumerWidget {
  const BookDetailScreen({super.key, required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // Watch the live row so rename/progress refresh on return from the
    // reader; if the book vanishes (deleted elsewhere), leave gracefully.
    final books = ref.watch(booksProvider).value;
    final book = books?.where((b) => b.id == bookId).firstOrNull;
    if (books != null && book == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
    }
    if (book == null) {
      return Scaffold(backgroundColor: ka.canvas, body: const SizedBox());
    }

    final dark = ka.brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final top = media.padding.top;
    final screenW = media.size.width;
    // At large text sizes the cover steps back so the title and the main
    // action stay near the top of the screen.
    final bigText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final coverW = bigText
        ? (screenW * 0.36).clamp(110.0, 160.0)
        : (screenW * 0.5).clamp(150.0, 230.0);
    final washH = top + 64 + coverW * 1.5 + 160;
    final buttonBg = ka.surfaceRaised.withValues(alpha: dark ? 0.55 : 0.7);

    return Scaffold(
      backgroundColor: ka.canvas,
      body: Stack(
        children: [
          // Stage light in the cover's own colour, pooling behind the cover
          // and fading out before the details. No faint-tier text sits in
          // the light (the facts line is muted), so it may glow as far as
          // muted text allows, like the library hero.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: washH,
            child: CoverToneBuilder(
              book: book,
              builder: (context, tone) => KaAmbientGlow(
                color: KaAmbientGlow.lightFor(tone, ka),
                focus: const Alignment(0, -0.35),
                guardFaint: false,
              ),
            ),
          ),
          ListView(
            padding: EdgeInsets.fromLTRB(
              20,
              top + 60,
              20,
              40 + media.padding.bottom,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: SizedBox(
                          width: coverW,
                          height: coverW * 1.5,
                          child: BookCoverHero(
                            book: book,
                            radius: 10,
                            elevation: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      // Title, author and facts rise in after the cover
                      // lands (at once under reduce motion).
                      KaEntrance(
                        index: 1,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                book.title,
                                textAlign: TextAlign.center,
                                style: ka.displayHero,
                              ),
                            ),
                            if (book.author.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                book.author,
                                textAlign: TextAlign.center,
                                style: ka.ui(size: 16, color: ka.inkMuted),
                              ),
                            ],
                            const SizedBox(height: 8),
                            Text(
                              _eyebrow(context, book),
                              textAlign: TextAlign.center,
                              style: ka.ui(
                                size: 13,
                                weight: FontWeight.w500,
                                color: ka.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      KaEntrance(index: 2, child: _ProgressViz(book: book)),
                      const SizedBox(height: 20),
                      KaEntrance(index: 3, child: _ContinueButton(book: book)),
                      const SizedBox(height: 10),
                      _CollectionsRow(bookId: book.id),
                      _BookStatsStrip(bookId: book.id),
                      _MetadataGroup(book: book),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // Header: round actions floating over the wash.
          Positioned(
            left: 0,
            right: 0,
            top: top,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
              child: Row(
                children: [
                  KaIconButton(
                    icon: context.icons.back,
                    tooltip: l10n.back,
                    background: buttonBg,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  KaIconButton(
                    icon: context.icons.rename,
                    tooltip: l10n.rename,
                    background: buttonBg,
                    onPressed: () => _rename(context, ref, book),
                  ),
                  KaIconButton(
                    icon: context.icons.delete,
                    tooltip: l10n.deleteFromLibrary,
                    background: buttonBg,
                    onPressed: () => _delete(context, ref, book),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _eyebrow(BuildContext context, Book book) {
    final l10n = AppLocalizations.of(context)!;
    final pages = book.pageCount ?? estimatePages(book.tokenCount);
    final parts = [
      formatLabel(book.format),
      l10n.pagesEyebrow(pages),
      if (book.chapterCount case final c?) l10n.chaptersEyebrow(c),
    ];
    return parts.join('  ·  ');
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Book book) async {
    final l10n = AppLocalizations.of(context)!;
    final name = await showKaInputDialog(
      context,
      title: l10n.renameBook,
      initial: book.title,
      hint: l10n.title,
      confirmLabel: l10n.rename,
    );
    if (name != null && name != book.title) {
      await ref.read(libraryRepositoryProvider).renameBook(book.id, name);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Book book) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showKaDialog(
      context,
      title: l10n.deleteBookTitle,
      message: l10n.deleteBookMessage(book.title),
      confirmLabel: l10n.delete,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(libraryRepositoryProvider).deleteBook(book);
    if (context.mounted) Navigator.of(context).maybePop();
  }
}

class _ProgressViz extends ConsumerWidget {
  const _ProgressViz({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final progress = book.tokenCount < 2
        ? 0.0
        : book.currentToken / (book.tokenCount - 1);
    final finished = progress >= 0.999;

    // Time left at *your* pace: lifetime WPM in this book when known,
    // otherwise the target speed setting.
    final totals = ref.watch(bookStatsProvider(book.id)).value;
    final targetWpm = ref.watch(settingsProvider.select((s) => s.targetWpm));
    double pace = targetWpm.toDouble();
    if (totals != null && totals.seconds >= 120 && totals.words > 0) {
      pace = totals.words / (totals.seconds / 60);
    }
    final wordsLeft = (book.tokenCount - book.currentToken).clamp(
      0,
      book.tokenCount,
    );
    final minutesLeft = pace > 0 ? (wordsLeft / pace).ceil() : 0;

    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: LibraryProgressBar(value: progress, height: 5),
        ),
        const SizedBox(height: 9),
        Text(
          finished
              ? l10n.finishedNicelyDone
              : progress > 0.001
              ? l10n.percentAboutLeft(
                  (progress * 100).round(),
                  formatMinutes(context, minutesLeft),
                )
              : l10n.notStartedAbout(formatMinutes(context, minutesLeft)),
          textAlign: TextAlign.center,
          style: ka
              .ui(size: 13, color: ka.inkMuted)
              .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
        ),
      ],
    );
  }
}

class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final started = book.currentToken > 0;
    return KaButton(
      label: started ? l10n.continueReading : l10n.startReading,
      icon: context.icons.play,
      large: true,
      expand: true,
      onPressed: () {
        Haptics.press();
        unawaited(openReader(context, book));
      },
    );
  }
}

/// Time in book · words read · sessions, from recorded reading sessions.
class _BookStatsStrip extends ConsumerWidget {
  const _BookStatsStrip({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final totals = ref.watch(bookStatsProvider(bookId)).value;
    if (totals == null || totals.sessions == 0) return const SizedBox.shrink();

    Widget cell(String value, String label) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
        child: Column(
          children: [
            Text(
              value,
              style: ka
                  .ui(size: 20, weight: FontWeight.w700)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              // Long (Turkish) captions wrap to two lines — center the wrap.
              textAlign: TextAlign.center,
              style: ka.ui(size: 12, color: ka.inkMuted),
            ),
          ],
        ),
      ),
    );

    return KaGroup(
      header: l10n.lib2YourReading,
      margin: const EdgeInsets.only(top: 28),
      children: [
        Row(
          children: [
            cell(formatMinutes(context, totals.seconds ~/ 60), l10n.timeInBook),
            cell(formatCount(context, totals.words), l10n.statsWordsRead),
            cell(formatCount(context, totals.sessions), l10n.sessionsLabel),
          ],
        ),
      ],
    );
  }
}

/// The tonal "Add to collection" action, with the book's collections as
/// small pills above it.
class _CollectionsRow extends ConsumerWidget {
  const _CollectionsRow({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final all = ref.watch(collectionsProvider).value ?? const [];
    final memberOf =
        ref.watch(bookCollectionsProvider(bookId)).value ?? const <String>{};
    final mine = all.where((c) => memberOf.contains(c.id)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaButton(
          label: l10n.addToCollection,
          icon: context.icons.add,
          style: KaButtonStyle.tonal,
          large: true,
          expand: true,
          onPressed: () {
            Haptics.tap();
            showCollectionPicker(context, bookId: bookId);
          },
        ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (final c in mine)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: ka.fill,
                    borderRadius: BorderRadius.circular(KaTheme.radiusPill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: collectionColor(c.colorSeed, ka),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        c.name,
                        style: ka.ui(size: 13, weight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _MetadataGroup extends StatelessWidget {
  const _MetadataGroup({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    // Grouped in the app's locale: 12,345 in English, 12.345 in Turkish.
    final grouping = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toString(),
    );
    String grouped(int n) => grouping.format(n);
    final lastRead = book.lastOpenedAt;
    final rows = <(String, String)>[
      (l10n.metaAdded, formatShortDate(context, book.importedAt)),
      (
        l10n.lastRead,
        lastRead != null ? formatShortDate(context, lastRead) : l10n.metaNotYet,
      ),
      (l10n.metaWords, grouped(book.tokenCount)),
      (l10n.metaSentences, grouped(book.sentenceCount)),
      (l10n.metaParagraphs, grouped(book.paragraphCount)),
      if (book.language case final l? when l.isNotEmpty)
        (l10n.language, l.toUpperCase()),
      if (book.publisher case final p? when p.isNotEmpty)
        (l10n.metaPublisher, p),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (book.description case final desc? when desc.isNotEmpty)
          KaGroup(
            header: l10n.lib2About,
            margin: const EdgeInsets.only(top: 28),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Text(
                  desc,
                  style: ka.ui(size: 14.5).copyWith(height: 1.5),
                ),
              ),
            ],
          ),
        KaGroup(
          header: l10n.lib2Details,
          margin: const EdgeInsets.only(top: 28),
          children: [
            for (final (label, value) in rows)
              _DetailRow(label: label, value: value),
          ],
        ),
        if (Uri.tryParse(book.sourceUrl ?? '') case final source?
            when source.hasScheme && source.host.isNotEmpty)
          KaGroup(
            header: l10n.webSourceLabel,
            margin: const EdgeInsets.only(top: 28),
            children: [
              KaListRow(
                title: l10n.webOpenOriginal,
                subtitle: source.host.replaceFirst(RegExp(r'^www\.'), ''),
                onTap: () => unawaited(openLink(source)),
              ),
            ],
          ),
      ],
    );
  }
}

/// A label/value row in the details group. A long value (a publisher, or a
/// Turkish label at large text) yields: it wraps to two lines and then
/// ellipsizes, right-aligned, instead of pushing off the card.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Both sides give way under large text (the label wraps
            // rather than pushing the row off screen).
            Flexible(
              flex: 2,
              child: Text(
                label,
                style: ka.ui(size: 15, weight: FontWeight.w500),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Text(
                value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: ka
                    .ui(size: 15, color: ka.inkMuted)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
