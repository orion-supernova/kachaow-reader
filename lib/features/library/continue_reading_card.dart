import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../../core/nav/ka_book_route.dart';
import '../player/reader_dock.dart';
import 'cover_art.dart';
import 'left_off_passage.dart';

/// "You left off here": the library's opening spread. The book you are
/// reading stands as an object beside the last lines you read, set large
/// in your reading typeface — the words you have read in ink, the pivot
/// dot exactly where you stopped, the sentence waiting for you fading on
/// after it. Under them, the title, a progress line ending in the dot, and
/// two ways back in: Continue (where you left off, in the mode you left
/// it) and Listen.
///
/// Tapping anywhere on the spread opens the book from its cover (the
/// "open the book" transition), skipping the detail page: resuming is the
/// single most common thing a returning reader does. When the passage
/// can't be read (a book still being prepared) the title takes its place.
///
/// With large text the spread stacks — the book above, the passage below
/// at full width — so nothing is cut short.
class ContinueReadingCard extends ConsumerWidget {
  const ContinueReadingCard({super.key, required this.book});

  final Book book;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  void _open(BuildContext context) {
    Haptics.press();
    openReader(context, book);
  }

  void _listen(BuildContext context, WidgetRef ref) {
    Haptics.press();
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(readingMode: ReaderMode.audio));
    openReader(context, book);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final percent = (_progress * 100).floor().clamp(0, 99);
    final listening = ref.watch(
      settingsProvider.select((s) => s.readingMode == ReaderMode.audio),
    );
    final font = ref.watch(settingsProvider.select((s) => s.readingFont));
    final passage = ref
        .watch(leftOffPassageProvider((book.id, book.currentToken)))
        .value;
    final scaler = MediaQuery.textScalerOf(context);
    final largeText = scaler.scale(10) > 13;

    return LayoutBuilder(
      builder: (context, c) {
        // Large text stacks the spread; a narrow phone keeps it side by
        // side with a smaller book.
        final stacked = largeText;
        final bookW = stacked
            ? 104.0
            : (c.maxWidth * 0.34).clamp(84.0, 150.0).toDouble();

        final object = ExcludeSemantics(
          child: KaBookOrigin(
            bookId: book.id,
            child: SizedBox(
              width: bookW,
              height: bookW * 1.5,
              child: BookCoverArt(book: book, elevation: 1.5, tilt: 0.14),
            ),
          ),
        );

        // The passage is a picture of the page (the card's label says
        // what it is), so it grows only a little with large text and
        // keeps to a few lines: the title and the actions stay near.
        final words = ExcludeSemantics(
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: _Passage(
              book: book,
              passage: passage,
              maxLines: stacked ? 4 : 9,
              style: readingTextStyle(
                font,
                size: stacked
                    ? 20
                    : (bookW > 130 ? 22 : (bookW < 100 ? 17.5 : 19.5)),
                color: ka.ink,
                height: 1.42,
              ),
            ),
          ),
        );

        final title = ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                book.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: ka.display(size: 25, weight: FontWeight.w500),
              ),
              if (book.author.isNotEmpty) ...[
                const SizedBox(height: KaSpace.xs),
                KaMarginNote(book.author, maxLines: 2),
              ],
            ],
          ),
        );

        final progress = ExcludeSemantics(
          child: Row(
            children: [
              Expanded(child: KaDotProgress(value: _progress)),
              const SizedBox(width: KaSpace.m),
              Text(
                context.upper(l10n.uiPercentRead(percent)),
                style: ka.tabular(ka.smallCaps(size: 13, color: ka.inkMuted)),
              ),
            ],
          ),
        );

        final continueButton = KaButton(
          label: l10n.lib2Continue,
          large: true,
          expand: stacked,
          onPressed: () => _open(context),
        );
        final listenButton = Semantics(
          label: l10n.uxListenToBook(book.title),
          excludeSemantics: true,
          button: true,
          onTap: () => _listen(context, ref),
          child: KaButton(
            label: l10n.uxListen,
            icon: context.icons.catSound,
            style: KaButtonStyle.plain,
            onPressed: () => _listen(context, ref),
          ),
        );
        final actions = listening
            // Already in Listen: Continue *is* listening.
            ? Align(
                alignment: AlignmentDirectional.centerStart,
                child: continueButton,
              )
            : stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  continueButton,
                  const SizedBox(height: KaSpace.xs),
                  Center(child: listenButton),
                ],
              )
            : Row(
                children: [
                  continueButton,
                  const SizedBox(width: KaSpace.l),
                  Flexible(child: listenButton),
                ],
              );

        return Semantics(
          container: true,
          label: l10n.uiContinueReadingSemantics(book.title, percent),
          child: KaPressable(
            onTap: () => _open(context),
            pressedScale: 0.99,
            pressedOpacity: 0.9,
            hoverColor: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExcludeSemantics(
                  child: KaSmallCaps(
                    l10n.homeLeftOffEyebrow,
                    dot: true,
                    color: ka.ink,
                  ),
                ),
                const SizedBox(height: KaSpace.m),
                const KaRule.section(),
                const SizedBox(height: KaSpace.xl + 2),
                if (stacked) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: object,
                  ),
                  const SizedBox(height: KaSpace.xxl),
                  words,
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      object,
                      const SizedBox(width: KaSpace.xl + 2),
                      Expanded(child: words),
                    ],
                  ),
                const SizedBox(height: KaSpace.xxl + 4),
                title,
                const SizedBox(height: KaSpace.l),
                progress,
                const SizedBox(height: KaSpace.xl),
                actions,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The last lines read: the read words in ink, the pivot dot where the
/// reader stopped, the waiting words fading on after it. Without a
/// passage, the opening words of the book's title stand in, quietly.
class _Passage extends StatelessWidget {
  const _Passage({
    required this.book,
    required this.passage,
    required this.style,
    required this.maxLines,
  });

  final Book book;
  final LeftOffPassage? passage;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final p = passage;
    if (p == null) {
      return Text(
        book.title,
        maxLines: 5,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(fontStyle: FontStyle.italic, color: ka.inkMuted),
      );
    }
    final size = style.fontSize ?? 20;
    return Text.rich(
      TextSpan(
        children: [
          // A hanging open-quote in the display face, in the margin.
          TextSpan(
            text: p.truncatedStart ? '“…' : '“',
            style: style.copyWith(color: ka.inkMuted),
          ),
          TextSpan(text: p.before, style: style),
          const TextSpan(text: ' '),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: size * 0.08),
              child: KaPivotDot(size: size * 0.42),
            ),
          ),
          TextSpan(
            text: ' ${p.after}',
            style: style.copyWith(color: ka.inkMuted),
          ),
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.fade,
    );
  }
}
