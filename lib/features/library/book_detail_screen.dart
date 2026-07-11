import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_back_button.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import '../stats/stats_screen.dart' show formatMinutes, formatCount;
import 'book_card.dart' show estimatePages;
import 'collection_chips.dart';
import 'collection_picker.dart';
import 'cover_art.dart';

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
            tooltip: 'Rename',
            icon: Icon(context.icons.rename, color: ka.inkMuted, size: 21),
            onPressed: () => _rename(context, ref, book),
          ),
          IconButton(
            tooltip: 'Delete from library',
            icon: Icon(context.icons.delete, color: ka.inkMuted, size: 21),
            onPressed: () => _delete(context, ref, book),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 36),
        children: [
          Center(
            child: _FloatingCover(book: book),
          ),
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
            _eyebrow(book),
            textAlign: TextAlign.center,
            style: ka.mono(size: 10.5, color: ka.inkFaint).copyWith(
              letterSpacing: 1.6,
            ),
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

  String _eyebrow(Book book) {
    final pages = book.pageCount ?? estimatePages(book.tokenCount);
    final parts = [
      book.format.toUpperCase(),
      '$pages PAGES',
      if (book.chapterCount != null) '${book.chapterCount} CHAPTERS',
    ];
    return parts.join(' · ');
  }

  Future<void> _rename(BuildContext context, WidgetRef ref, Book book) async {
    Haptics.tap();
    final name = await showKaInputDialog(
      context,
      title: 'Rename book',
      initial: book.title,
      hint: 'Title',
      confirmLabel: 'Rename',
    );
    if (name != null && name != book.title) {
      await ref.read(libraryRepositoryProvider).renameBook(book.id, name);
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Book book) async {
    Haptics.tap();
    final confirmed = await showKaDialog(
      context,
      title: 'Delete book?',
      message:
          '“${book.title}” and its reading progress will be removed. '
          'Your reading history and streaks stay.',
      confirmLabel: 'Delete',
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
              ? 'Finished — nicely done'
              : progress > 0.001
              ? '${(progress * 100).round()}% · about ${formatMinutes(minutesLeft)} left at your pace'
              : 'Not started · about ${formatMinutes(minutesLeft)} at your pace',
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      onPressed: () {
        Haptics.press();
        Navigator.of(context).push(
          KaPageRoute(builder: (_) => ReaderScreen(book: book)),
        );
      },
      icon: Icon(context.icons.play, size: 20),
      label: Text(
        started ? 'Continue reading' : 'Start reading',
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
          cell(formatMinutes(totals.seconds ~/ 60), 'TIME IN BOOK'),
          cell(formatCount(totals.words), 'WORDS READ'),
          cell('${totals.sessions}', 'SESSIONS'),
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
        InkWell(
          onTap: () {
            Haptics.tap();
            showCollectionPicker(context, bookId: bookId);
          },
          borderRadius: BorderRadius.circular(30),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                  mine.isEmpty ? 'Add to collection' : 'Edit',
                  style: ka.ui(size: 12).copyWith(color: ka.inkMuted),
                ),
              ],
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

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static String _date(DateTime d) =>
      '${d.day} ${_months[d.month - 1]} ${d.year}';

  static String _grouped(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final lastRead = book.lastOpenedAt;
    final rows = <(String, String)>[
      ('Added', _date(book.importedAt)),
      ('Last read', lastRead != null ? _date(lastRead) : 'Not yet'),
      ('Words', _grouped(book.tokenCount)),
      ('Sentences', _grouped(book.sentenceCount)),
      ('Paragraphs', _grouped(book.paragraphCount)),
      if (book.language case final l? when l.isNotEmpty)
        ('Language', l.toUpperCase()),
      if (book.publisher case final p? when p.isNotEmpty) ('Publisher', p),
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
              child: Row(
                children: [
                  Text(
                    row.$1,
                    style: ka.ui(size: 13).copyWith(color: ka.inkMuted),
                  ),
                  const Spacer(),
                  Text(row.$2, style: ka.ui(size: 13, weight: FontWeight.w600)),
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
                    'ABOUT',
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
