import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_back_button.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import '../stats/stats_screen.dart' show formatMinutes, formatCount;
import 'book_card.dart' show estimatePages;
import 'collection_chips.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'format_label.dart';

/// A book's home: the cover hero-flies here from the library grid, above
/// progress, per-book reading stats, collections and metadata — and the
/// "Continue reading" CTA that leads into the reader.
class BookDetailScreen extends ConsumerWidget {
  const BookDetailScreen({super.key, required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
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

    return Scaffold(
      backgroundColor: ka.canvas,
      appBar: AppBar(
        leading: const KaBackButton(),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context)!.rename,
            icon: Icon(context.icons.rename, color: ka.inkMuted, size: 21),
            onPressed: () => _rename(context, ref, book),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context)!.deleteFromLibrary,
            icon: Icon(context.icons.delete, color: ka.inkMuted, size: 21),
            onPressed: () => _delete(context, ref, book),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 36),
        children: [
          Center(child: _FloatingCover(book: book)),
          const SizedBox(height: 24),
          Text(
            book.title,
            textAlign: TextAlign.center,
            style: ka.display(size: 25),
          ),
          if (book.author.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              book.author,
              textAlign: TextAlign.center,
              style: ka.ui(size: 14).copyWith(color: ka.inkMuted),
            ),
          ],
          const SizedBox(height: 7),
          Text(
            _eyebrow(context, book),
            textAlign: TextAlign.center,
            style: ka
                .mono(size: 10.5, color: ka.inkFaint)
                .copyWith(letterSpacing: 1.6),
          ),
          const SizedBox(height: 22),
          _ProgressViz(book: book),
          const SizedBox(height: 18),
          _ContinueButton(book: book),
          const SizedBox(height: 26),
          _BookStatsStrip(bookId: book.id),
          const SizedBox(height: 22),
          _CollectionsRow(bookId: book.id),
          const SizedBox(height: 22),
          _MetadataCard(book: book),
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
    return parts.join(' · ');
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Book book) async {
    Haptics.tap();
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
    Haptics.tap();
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

/// The hero landing spot: a large centered cover lifted off the canvas by
/// a deep, subtly accent-tinted shadow.
class _FloatingCover extends StatelessWidget {
  const _FloatingCover({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final coverWidth = (width * 0.52).clamp(150.0, 250.0);
    return Container(
      width: coverWidth,
      height: coverWidth * 1.5,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.38),
            blurRadius: 38,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: ka.accent.withValues(alpha: 0.10),
            blurRadius: 60,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: BookCoverHero(book: book, radius: 12),
    );
  }
}

class _ProgressViz extends ConsumerWidget {
  const _ProgressViz({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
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
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: ka.hairline.withValues(alpha: 0.7)),
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: progress.clamp(0.0, 1.0),
                  child: ColoredBox(color: ka.accent),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 9),
        Text(
          finished
              ? AppLocalizations.of(context)!.finishedNicelyDone
              : progress > 0.001
              ? AppLocalizations.of(context)!.percentAboutLeft(
                  (progress * 100).round(),
                  formatMinutes(context, minutesLeft),
                )
              : AppLocalizations.of(
                  context,
                )!.notStartedAbout(formatMinutes(context, minutesLeft)),
          style: ka.ui(size: 12.5).copyWith(color: ka.inkMuted),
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
    final ka = KaTheme.of(context);
    final started = book.currentToken > 0;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: ka.accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: () {
        Haptics.press();
        Navigator.of(
          context,
        ).push(KaPageRoute(builder: (_) => ReaderScreen(book: book)));
      },
      icon: Icon(context.icons.play, size: 20),
      label: Text(
        started
            ? AppLocalizations.of(context)!.continueReading
            : AppLocalizations.of(context)!.startReading,
        style: ka
            .ui(size: 15, weight: FontWeight.w600)
            .copyWith(color: Colors.white),
      ),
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
    final totals = ref.watch(bookStatsProvider(bookId)).value;
    if (totals == null || totals.sessions == 0) return const SizedBox.shrink();

    Widget cell(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: ka
                .display(size: 19)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            // Long (Turkish) captions wrap to two lines — center the wrap so
            // it doesn't read as a ragged accident under the centered value.
            textAlign: TextAlign.center,
            style: ka
                .ui(size: 9, weight: FontWeight.w600)
                .copyWith(color: ka.inkFaint, letterSpacing: 1.8),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      child: Row(
        children: [
          cell(
            formatMinutes(context, totals.seconds ~/ 60),
            AppLocalizations.of(context)!.timeInBook,
          ),
          cell(
            formatCount(context, totals.words),
            AppLocalizations.of(context)!.statsWordsRead,
          ),
          cell(
            formatCount(context, totals.sessions),
            AppLocalizations.of(context)!.sessionsLabel,
          ),
        ],
      ),
    );
  }
}

class _CollectionsRow extends ConsumerWidget {
  const _CollectionsRow({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final all = ref.watch(collectionsProvider).value ?? const [];
    final memberOf =
        ref.watch(bookCollectionsProvider(bookId)).value ?? const <String>{};
    final mine = all.where((c) => memberOf.contains(c.id)).toList();

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final c in mine)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: ka.hairline),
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
                Text(c.name, style: ka.ui(size: 12)),
              ],
            ),
          ),
        // The pill draws ~28pt tall like its neighbours; the tappable area
        // around it is a full 44pt.
        InkWell(
          onTap: () {
            Haptics.tap();
            showCollectionPicker(context, bookId: bookId);
          },
          borderRadius: BorderRadius.circular(30),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: ka.hairline),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(context.icons.add, size: 13, color: ka.inkMuted),
                    const SizedBox(width: 5),
                    Text(
                      mine.isEmpty
                          ? AppLocalizations.of(context)!.addToCollection
                          : AppLocalizations.of(context)!.edit,
                      style: ka.ui(size: 12).copyWith(color: ka.inkMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MetadataCard extends StatelessWidget {
  const _MetadataCard({required this.book});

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

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: ka.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              // A long publisher (or a Turkish label at large text) used to
              // push the value off the card: the value now yields, wrapping
              // to two lines and then ellipsizing, right-aligned.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.$1,
                    style: ka.ui(size: 13).copyWith(color: ka.inkMuted),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      row.$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: ka.ui(size: 13, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (book.description case final desc? when desc.isNotEmpty) ...[
            Divider(height: 1, color: ka.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.aboutHeader,
                    style: ka
                        .ui(size: 10.5, weight: FontWeight.w700)
                        .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    desc,
                    style: ka
                        .ui(size: 12.5)
                        .copyWith(color: ka.inkMuted, height: 1.5),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
