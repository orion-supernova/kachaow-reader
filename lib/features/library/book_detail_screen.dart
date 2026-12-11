import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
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
import 'book_card.dart' show estimatePages;
import 'collection_chips.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'cover_tone.dart';
import 'format_label.dart';
import '../player/reader_dock.dart';

/// A book's page, set like the title page of a fine edition: the book
/// itself stands under its own lamplight (the cover flies here from the
/// library and turns a little on its spine), its facts noted in the margin
/// beside it; then the title in the largest display type, the author as a
/// note, a progress line ending in the pivot dot, one primary
/// "Continue / Start reading" action and a quiet "Add to collection";
/// your reading in this book as display numerals; the description opened
/// with a drop cap; the details as a ruled list.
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

    final media = MediaQuery.of(context);
    final top = media.padding.top;
    final screenW = media.size.width;
    final inner = KaGrid.inner(screenW), outer = KaGrid.outer(screenW);
    // At large text sizes the book steps back so the title and the main
    // action stay near the top of the screen.
    final bigText = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final coverW = bigText
        ? (screenW * 0.34).clamp(104.0, 150.0)
        : (screenW * 0.46).clamp(140.0, 220.0);
    final lightH = top + 64 + coverW * 1.5 + 200;

    return Scaffold(
      backgroundColor: ka.canvas,
      body: Stack(
        children: [
          const Positioned.fill(child: KaPaper()),
          // Lamplight in the cover's own colour, pooling behind the book
          // and gone before the details. No faint-tier text sits in it.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: lightH,
            child: CoverToneBuilder(
              book: book,
              builder: (context, tone) => KaLamplight(
                tone: tone,
                focus: const Alignment(-0.45, -0.3),
                guardFaint: false,
              ),
            ),
          ),
          ListView(
            padding: EdgeInsets.fromLTRB(
              inner,
              top + 64,
              outer,
              KaSpace.huge + media.padding.bottom,
            ),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          SizedBox(
                            width: coverW,
                            height: coverW * 1.5,
                            child: BookCoverHero(
                              book: book,
                              radius: 6,
                              elevation: 1.7,
                              tilt: 0.12,
                            ),
                          ),
                          const SizedBox(width: KaSpace.xxl),
                          // The book's facts, noted in the margin.
                          Expanded(
                            child: KaEntrance(
                              index: 1,
                              child: _Marginalia(book: book),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: KaSpace.xxxl + 4),
                      // Title, author and progress rise in after the
                      // book lands (at once under reduce motion).
                      KaEntrance(
                        index: 1,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                book.title,
                                style: ka.displayXL.copyWith(
                                  fontSize: bigText ? 34 : 40,
                                ),
                              ),
                            ),
                            if (book.author.isNotEmpty) ...[
                              const SizedBox(height: KaSpace.m),
                              KaMarginNote(book.author),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: KaSpace.xxl),
                      KaEntrance(index: 2, child: _ProgressViz(book: book)),
                      const SizedBox(height: KaSpace.xxl),
                      KaEntrance(index: 3, child: _ContinueButton(book: book)),
                      const SizedBox(height: KaSpace.xs),
                      _CollectionsRow(bookId: book.id),
                      _BookStatsStrip(bookId: book.id),
                      _MetadataGroup(book: book),
                    ],
                  ),
                ),
              ),
            ],
          ),
          // Header: bare marks floating over the page.
          Positioned(
            left: 0,
            right: 0,
            top: top,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.s,
                KaSpace.xs,
                KaSpace.s,
                0,
              ),
              child: Row(
                children: [
                  KaIconButton(
                    icon: context.icons.back,
                    tooltip: l10n.back,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Spacer(),
                  KaIconButton(
                    icon: context.icons.rename,
                    tooltip: l10n.rename,
                    onPressed: () => _rename(context, ref, book),
                  ),
                  KaIconButton(
                    icon: context.icons.delete,
                    tooltip: l10n.deleteFromLibrary,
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaDotProgress(value: progress),
        const SizedBox(height: KaSpace.s + 2),
        Text(
          finished
              ? l10n.finishedNicelyDone
              : progress > 0.001
              ? l10n.percentAboutLeft(
                  (progress * 100).round(),
                  formatMinutes(context, minutesLeft),
                )
              : l10n.notStartedAbout(formatMinutes(context, minutesLeft)),
          style: ka.tabular(ka.marginNote),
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
        padding: const EdgeInsets.symmetric(vertical: KaSpace.l),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: ka.displayNumeral(30)),
            const SizedBox(height: KaSpace.s),
            // Long (Turkish) labels wrap to two lines.
            Text(context.upper(label), style: ka.smallCaps(size: 11.5)),
          ],
        ),
      ),
    );
    Widget divider() => Container(
      width: KaRules.hairline,
      height: 56,
      margin: const EdgeInsets.symmetric(horizontal: KaSpace.m),
      color: ka.hairline,
    );

    return KaGroup(
      header: l10n.lib2YourReading,
      margin: const EdgeInsets.only(top: KaGrid.section),
      children: [
        Row(
          children: [
            cell(formatMinutes(context, totals.seconds ~/ 60), l10n.timeInBook),
            divider(),
            cell(formatCount(context, totals.words), l10n.statsWordsRead),
            divider(),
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: KaButton(
            label: l10n.addToCollection,
            style: KaButtonStyle.plain,
            onPressed: () {
              Haptics.tap();
              showCollectionPicker(context, bookId: bookId);
            },
          ),
        ),
        if (mine.isNotEmpty) ...[
          const SizedBox(height: KaSpace.s),
          Wrap(
            spacing: KaSpace.l,
            runSpacing: KaSpace.s,
            children: [
              for (final c in mine)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    KaPivotDot(
                      size: 6,
                      color: collectionColor(c.colorSeed, ka),
                    ),
                    const SizedBox(width: KaSpace.s - 1),
                    Text(
                      context.upper(c.name),
                      style: ka.smallCaps(size: 14, color: ka.ink),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// The book's facts beside it, as marginalia: format, pages, chapters,
/// language, each on its own short line under a rule.
class _Marginalia extends StatelessWidget {
  const _Marginalia({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final pages = book.pageCount ?? estimatePages(book.tokenCount);
    final facts = [
      formatLabel(book.format),
      l10n.pagesEyebrow(pages),
      if (book.chapterCount case final c?) l10n.chaptersEyebrow(c),
      if (book.language case final l? when l.isNotEmpty) l.toUpperCase(),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final f in facts) ...[
          const KaRule.hairline(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
            child: Text(context.upper(f), style: ka.smallCaps(size: 12.5)),
          ),
        ],
        const KaRule.dotted(),
        const SizedBox(height: KaSpace.xs),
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
            margin: const EdgeInsets.only(top: KaGrid.section),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: KaSpace.l),
                child: KaDropCap(
                  text: desc,
                  style: ka.serif(size: 16).copyWith(height: 1.55),
                ),
              ),
            ],
          ),
        KaGroup(
          header: l10n.lib2Details,
          margin: const EdgeInsets.only(top: KaGrid.section),
          children: [
            for (final (label, value) in rows)
              _DetailRow(label: label, value: value),
          ],
        ),
        if (Uri.tryParse(book.sourceUrl ?? '') case final source?
            when source.hasScheme && source.host.isNotEmpty)
          KaGroup(
            header: l10n.webSourceLabel,
            margin: const EdgeInsets.only(top: KaGrid.section),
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
        padding: const EdgeInsets.symmetric(vertical: KaSpace.m + 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Both sides give way under large text (the label wraps
            // rather than pushing the row off screen).
            Flexible(
              flex: 2,
              child: Text(
                context.upper(label),
                style: ka.smallCaps(size: 13.5, color: ka.inkMuted),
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
                style: ka.tabular(ka.serif(size: 16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
