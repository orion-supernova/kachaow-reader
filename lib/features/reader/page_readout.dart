import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import 'annotations/notes_export.dart' show chapterIndexFor;
import 'normal_book_view.dart';
import 'page_numbers.dart';
import 'paged/book_layout.dart';

/// The Read-mode bottom bar's readout: two short lines under the scrubber.
@immutable
class ReadoutLines {
  const ReadoutLines(this.primary, [this.secondary]);
  final String primary;
  final String? secondary;
}

/// "Page 9 of 212" — or "Pages 12–13 of 300" on a spread, "About p. 37
/// of 212" on the scrolling surface, "Page 9 of ~212" while the book is
/// still being counted. Null when no page is known yet.
String? pageLabel(AppLocalizations l10n, PageStatus? status) {
  final at = status?.at;
  if (status == null) return null;
  if (at == null) return l10n.lg3Counting;
  final total = status.total;
  if (status.scrolling && total != null) {
    return l10n.lg3AboutPage('${at.value}', '${total.value}');
  }
  if (total == null) return l10n.lg3PageOnly(at.label);
  final last = status.atLast;
  if (last != null && last.value != at.value) {
    return l10n.lg3PagesOf(at.label, last.label, total.label);
  }
  return l10n.lg3PageOf(at.label, total.label);
}

/// What the bar reads at [index], for [readout].
ReadoutLines readoutLines({
  required AppLocalizations l10n,
  required PageReadout readout,
  required PageStatus? status,
  required int index,
  required int length,
  required List<BookChapter> chapters,
  required ReadingPace pace,
}) {
  final fraction = length < 2 ? 0.0 : (index / (length - 1)).clamp(0.0, 1.0);
  final percent = '${(fraction * 100).round()}%';
  final c = chapterIndexFor(chapters, index);
  final chapterTitle = c == null ? null : chapters[c].title;
  final chapterEnd = c == null ? length : chapters[c].endToken;
  final page = pageLabel(l10n, status);

  int? pagesLeft = status?.pagesLeftInChapter;
  final tpp = status?.tokensPerPage;
  if (pagesLeft == null && tpp != null && c != null) {
    pagesLeft = (math.max(0, chapterEnd - 1 - index) / tpp).floor();
  }
  final pagesLeftText = pagesLeft == null || c == null
      ? null
      : pagesLeft == 0
      ? l10n.readerLastPageInChapter
      : l10n.readerPagesLeftInChapter(pagesLeft);

  String chapterTime() => l10n.lg3LeftInChapter(
    formatReadingTime(l10n, pace.minutesFor(chapterEnd - index)),
  );
  String bookTime() => l10n.lg3LeftInBook(
    formatReadingTime(l10n, pace.minutesFor(length - index)),
  );

  switch (readout) {
    case PageReadout.pages:
      if (page == null) return ReadoutLines(percent, chapterTitle);
      final rest = pagesLeftText ?? chapterTitle;
      return ReadoutLines(
        page,
        status?.scrolling ?? false
            ? (rest == null ? percent : l10n.lg3Joined(percent, rest))
            : rest,
      );
    case PageReadout.time:
      if (c == null) return ReadoutLines(bookTime(), page ?? percent);
      return ReadoutLines(chapterTime(), bookTime());
    case PageReadout.percent:
      return ReadoutLines(percent, page ?? chapterTitle);
  }
}

/// The next readout when the bar is tapped.
PageReadout nextReadout(PageReadout r) =>
    PageReadout.values[(r.index + 1) % PageReadout.values.length];

/// The two readout lines, right-aligned and tabular; a tap cycles what
/// they show.
class PageReadoutText extends StatelessWidget {
  const PageReadoutText({
    super.key,
    required this.lines,
    this.onTap,
    this.align = CrossAxisAlignment.end,
  });

  final ReadoutLines lines;
  final VoidCallback? onTap;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    const tabular = [FontFeature.tabularFigures()];
    final end = align == CrossAxisAlignment.end;
    final text = Column(
      crossAxisAlignment: align,
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          layoutBuilder: (current, previous) => Stack(
            alignment: end ? Alignment.centerRight : Alignment.centerLeft,
            children: [...previous, ?current],
          ),
          child: Text(
            lines.primary,
            key: ValueKey(lines.primary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka
                .ui(size: 13.5, weight: FontWeight.w600, color: ka.ink)
                .copyWith(fontFeatures: tabular),
          ),
        ),
        if (lines.secondary case final secondary?)
          Text(
            secondary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: end ? TextAlign.right : TextAlign.left,
            style: ka
                .ui(size: 11.5, color: ka.inkMuted)
                .copyWith(fontFeatures: tabular),
          ),
      ],
    );
    final tap = onTap;
    if (tap == null) return text;
    return KaPressable(
      onTap: tap,
      tooltip: AppLocalizations.of(context)!.lg3ReadoutTap,
      pressedScale: 0.97,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: text,
      ),
    );
  }
}

/// The scrubber's preview while dragging: where the drag would land — the
/// page and the chapter — in a small floating card over the knob.
class ScrubPreviewBubble extends StatelessWidget {
  const ScrubPreviewBubble({
    super.key,
    required this.title,
    required this.detail,
  });

  final String? title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: ka.surfaceRaised,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.08)
                : Colors.black.withValues(alpha: 0.06),
            width: 0.6,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.4 : 0.14),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title case final t?)
                Text(
                  t,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: ka.ink,
                  ),
                ),
              Text(
                detail,
                maxLines: 1,
                style: ka
                    .ui(size: 11.5, weight: FontWeight.w500, color: ka.inkMuted)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small, faithful picture of the Read-mode bottom bar for the settings
/// preview: the scrubber, the Pages / Scroll pill and the readout as
/// [readout] would show it, with sample numbers.
class BottomBarPreview extends StatelessWidget {
  const BottomBarPreview({super.key, required this.readout, this.onTap});

  final PageReadout readout;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    final lines = switch (readout) {
      PageReadout.pages => ReadoutLines(
        l10n.lg3PageOf('86', '212'),
        l10n.readerPagesLeftInChapter(3),
      ),
      PageReadout.time => ReadoutLines(
        l10n.lg3LeftInChapter(formatReadingTime(l10n, 6)),
        l10n.lg3LeftInBook(formatReadingTime(l10n, 190)),
      ),
      PageReadout.percent => ReadoutLines('41%', l10n.lg3PageOf('86', '212')),
    };
    const fraction = 0.41;
    return ExcludeSemantics(
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: ka.readerCanvas,
          borderRadius: BorderRadius.circular(KaTheme.radiusGroup + 4),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.06)
                : Colors.black.withValues(alpha: 0.05),
            width: 0.6,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // A sliver of page above the bar.
            SizedBox(
              height: 46,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final w in const [1.0, 0.92, 0.97])
                      FractionallySizedBox(
                        widthFactor: w,
                        child: Container(
                          height: 5,
                          margin: const EdgeInsets.only(bottom: 6),
                          decoration: BoxDecoration(
                            color: ka.readerInk.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Container(
              decoration: BoxDecoration(
                color: ka.surface.withValues(alpha: 0.9),
                border: Border(top: BorderSide(color: ka.hairline, width: 0.6)),
              ),
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 9),
              child: Column(
                children: [
                  LayoutBuilder(
                    builder: (context, c) => SizedBox(
                      height: 10,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: 3,
                            decoration: BoxDecoration(
                              color: ka.ink.withValues(
                                alpha: dark ? 0.16 : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Container(
                            width: c.maxWidth * fraction,
                            height: 3,
                            decoration: BoxDecoration(
                              color: ka.accent,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          Positioned(
                            left: c.maxWidth * fraction - 5,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: ka.accent,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        width: 92,
                        height: 26,
                        decoration: BoxDecoration(
                          color: ka.fill,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        padding: const EdgeInsets.all(2.5),
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: 44,
                          decoration: BoxDecoration(
                            color: ka.surfaceRaised,
                            borderRadius: BorderRadius.circular(11),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Flexible(
                        flex: 6,
                        child: PageReadoutText(lines: lines, onTap: onTap),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
