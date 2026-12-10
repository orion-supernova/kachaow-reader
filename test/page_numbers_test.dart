import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/page_numbers.dart';
import 'package:kachaow_reader/features/reader/page_readout.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

List<Token> _book({int chapters = 4, int paras = 14}) {
  final rnd = math.Random(11);
  final blocks = <RawBlock>[];
  for (var c = 0; c < chapters; c++) {
    blocks.add(RawBlock('Chapter ${c + 1}', kind: BlockKind.heading));
    for (var p = 0; p < paras; p++) {
      final n = 6 + rnd.nextInt(60);
      blocks.add(RawBlock('${List.generate(n, (i) => 'w$c$p$i').join(' ')}.'));
    }
  }
  return Tokenizer(FrequencySet(const ['the'])).tokenize(blocks);
}

BookLayout _layout(List<Token> tokens, {double fontSize = 14}) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  final body = TextStyle(fontSize: fontSize, height: 1.5);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: BookTypography(
      body: body,
      heading: body.copyWith(fontSize: fontSize * 1.4),
      textAlign: TextAlign.start,
      textScaler: TextScaler.noScaling,
      paragraphGap: fontSize * 0.7,
      headingGapAbove: fontSize * 1.8,
      headingGapBelow: fontSize * 1.1,
    ),
    pageSize: const Size(300, 420),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tokens = _book();
  final l10n = lookupAppLocalizations(const Locale('en'));

  group('PageCount', () {
    test('estimates read with a tilde', () {
      expect(const PageCount(212).label, '212');
      expect(const PageCount(212, exact: false).label, '~212');
    });
  });

  group('LayoutPageNumbers', () {
    test('the total is an estimate while paginating, exact after', () {
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      final numbers = LayoutPageNumbers(layout);
      expect(numbers.total, isNull, reason: 'nothing laid out yet');
      layout.ensureSection(0);
      final estimate = numbers.total!;
      expect(estimate.exact, isFalse);
      while (layout.paginateNextPending(near: 0)) {}
      final exact = numbers.total!;
      expect(exact.exact, isTrue);
      expect(exact.value, layout.totalPages);
      // A calm estimate: within a third of the real count.
      expect((estimate.value - exact.value).abs(), lessThan(exact.value / 3));
    });

    test('token pages match the layout once complete', () {
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      while (layout.paginateNextPending(near: 0)) {}
      final numbers = LayoutPageNumbers(layout);
      for (var t = 0; t < tokens.length; t += 37) {
        final ref = layout.refForToken(t);
        expect(numbers.pageIndexOfToken(t), layout.globalPageIndex(ref));
      }
      for (var c = 0; c < layout.chapters.length; c++) {
        final ref = layout.refForToken(layout.chapters[c].startToken);
        expect(numbers.chapterStartPage(c), layout.globalPageIndex(ref));
      }
    });

    test('a bigger font re-flows: more pages, the token still found', () {
      final small = _layout(tokens);
      final big = _layout(tokens, fontSize: 22);
      addTearDown(small.dispose);
      addTearDown(big.dispose);
      while (small.paginateNextPending(near: 0)) {}
      while (big.paginateNextPending(near: 0)) {}
      expect(big.totalPages!, greaterThan(small.totalPages!));
      final token = tokens.length * 2 ~/ 3;
      final page = LayoutPageNumbers(big).pageIndexOfToken(token)!;
      final shown = big.page(big.refForGlobalIndex(page)!);
      expect(token, inInclusiveRange(shown.startToken, shown.endToken - 1));
    });
  });

  group('PageFlow', () {
    test('of a complete layout agrees with it exactly', () {
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      while (layout.paginateNextPending(near: 0)) {}
      final flow = PageFlow.ofLayout(layout);
      expect(flow.total, layout.totalPages);
      expect(flow.pageIndexOf(0), 0);
      expect(flow.pageIndexOf(tokens.length - 1), layout.totalPages! - 1);
    });

    test('an estimate starts every section on a fresh page', () {
      final paragraphs = ReaderContext.paragraphs(tokens);
      final chapters = buildChapters(paragraphs);
      final sections = buildSections(chapters, paragraphs: paragraphs);
      final flow = PageFlow.estimate(
        sections: sections,
        length: tokens.length,
        tokensPerPage: 120,
      );
      expect(flow.total, greaterThanOrEqualTo(tokens.length ~/ 120));
      var last = -1;
      for (var t = 0; t < tokens.length; t += 11) {
        final p = flow.pageIndexOf(t);
        expect(p, greaterThanOrEqualTo(last), reason: 'pages never go back');
        last = p;
      }
      expect(last, lessThan(flow.total));
    });
  });

  group('CalmCount', () {
    test('holds an estimate steady through small drift', () {
      final calm = CalmCount();
      expect(calm.settle(const PageCount(200, exact: false))!.value, 200);
      expect(calm.settle(const PageCount(204, exact: false))!.value, 200);
      expect(calm.settle(const PageCount(230, exact: false))!.value, 230);
      expect(calm.settle(const PageCount(231))!.label, '231');
    });
  });

  group('ReadingPace', () {
    test('seeds from the lifetime average, clamped, and learns', () {
      final pace = ReadingPace();
      addTearDown(pace.dispose);
      pace.seed(900);
      expect(pace.wpm, 350);
      pace.observe(words: 300, dwell: const Duration(seconds: 60));
      expect(pace.wpm, closeTo(325, 0.01));
      // Glances and walk-aways are ignored.
      pace.observe(words: 300, dwell: const Duration(seconds: 1));
      pace.observe(words: 300, dwell: const Duration(minutes: 10));
      expect(pace.samples, 1);
      expect(pace.minutesFor(3250), 10);
    });

    test('reading time reads naturally', () {
      expect(formatReadingTime(l10n, 0), l10n.lg3LessThanMinute);
      expect(formatReadingTime(l10n, 12), l10n.lg3Minutes(12));
      expect(formatReadingTime(l10n, 120), l10n.lg3Hours(2));
      expect(formatReadingTime(l10n, 125), l10n.lg3HoursMinutes(2, 5));
    });
  });

  group('readout', () {
    final paragraphs = ReaderContext.paragraphs(tokens);
    final chapters = buildChapters(paragraphs);
    final pace = ReadingPace();

    test('page labels: exact, estimated, spread and scroll', () {
      expect(
        pageLabel(
          l10n,
          const PageStatus(
            chapterTitle: null,
            at: PageCount(9),
            total: PageCount(212),
          ),
        ),
        'Page 9 of 212',
      );
      expect(
        pageLabel(
          l10n,
          const PageStatus(
            chapterTitle: null,
            at: PageCount(9),
            total: PageCount(212, exact: false),
          ),
        ),
        'Page 9 of ~212',
      );
      expect(
        pageLabel(
          l10n,
          const PageStatus(
            chapterTitle: null,
            at: PageCount(12),
            atLast: PageCount(13),
            total: PageCount(300),
          ),
        ),
        'Pages 12–13 of 300',
      );
      expect(
        pageLabel(
          l10n,
          const PageStatus(
            chapterTitle: null,
            at: PageCount(37, exact: false),
            total: PageCount(212, exact: false),
            scrolling: true,
          ),
        ),
        l10n.lg3AboutPage('37', '212'),
      );
    });

    test('scroll mode reads a page estimate and a percentage', () {
      final lines = readoutLines(
        l10n: l10n,
        readout: PageReadout.pages,
        status: const PageStatus(
          chapterTitle: null,
          at: PageCount(5, exact: false),
          total: PageCount(20, exact: false),
          pagesLeftInChapter: 2,
          scrolling: true,
        ),
        index: tokens.length ~/ 2,
        length: tokens.length,
        chapters: chapters,
        pace: pace,
      );
      expect(lines.primary, l10n.lg3AboutPage('5', '20'));
      expect(lines.secondary, contains('%'));
      expect(lines.secondary, contains(l10n.readerPagesLeftInChapter(2)));
    });

    test('time and percent readouts, and the tap cycle', () {
      final time = readoutLines(
        l10n: l10n,
        readout: PageReadout.time,
        status: null,
        index: 0,
        length: tokens.length,
        chapters: chapters,
        pace: pace,
      );
      expect(
        time.primary,
        l10n.lg3LeftInChapter(
          formatReadingTime(l10n, pace.minutesFor(chapters.first.endToken)),
        ),
      );
      expect(time.secondary, isNotNull);
      final percent = readoutLines(
        l10n: l10n,
        readout: PageReadout.percent,
        status: null,
        index: tokens.length - 1,
        length: tokens.length,
        chapters: chapters,
        pace: pace,
      );
      expect(percent.primary, '100%');
      expect(nextReadout(PageReadout.pages), PageReadout.time);
      expect(nextReadout(PageReadout.percent), PageReadout.pages);
    });
  });

  group('settings', () {
    test('line guide and readout prefs round-trip and clamp', () {
      final s = const AppSettings().copyWith(
        lineGuideStyle: LineGuideStyle.window,
        lineGuideTint: LineGuideTint.rose,
        lineGuideSoftEdges: false,
        lineGuidePadding: 8,
        lineGuidePaceWpm: 320,
        lineGuideNewPage: LineGuideNewPage.samePlace,
        lineGuideTapToMove: false,
        pageReadout: PageReadout.time,
      );
      final back = AppSettings.fromJson(s.toJson());
      expect(back.lineGuideStyle, LineGuideStyle.window);
      expect(back.lineGuideTint, LineGuideTint.rose);
      expect(back.lineGuideSoftEdges, isFalse);
      expect(back.lineGuidePadding, 8);
      expect(back.lineGuidePaceWpm, 320);
      expect(back.lineGuideWpm, 320, reason: 'its own speed wins');
      expect(back.lineGuideNewPage, LineGuideNewPage.samePlace);
      expect(back.lineGuideTapToMove, isFalse);
      expect(back.pageReadout, PageReadout.time);

      final wild = AppSettings.fromJson({
        ...s.toJson(),
        'lineGuideStyle': 'nonsense',
        'lineGuidePadding': 99,
        'lineGuidePaceWpm': 5000,
      });
      expect(wild.lineGuideStyle, const AppSettings().lineGuideStyle);
      expect(wild.lineGuidePadding, kLineGuideMaxPadding);
      expect(wild.lineGuidePaceWpm, kLineGuideMaxWpm);

      final follow = const AppSettings();
      expect(follow.lineGuidePaceWpm, 0);
      expect(follow.lineGuideWpm, follow.targetWpm);
    });
  });
}
