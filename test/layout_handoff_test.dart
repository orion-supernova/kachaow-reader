// Pages ⇄ Scroll: switching layouts keeps every line where it was — the
// same line at the same height, to the pixel — and coming back from a
// scroll opens the page that holds its top line, never a page early.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/book_typography.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';

import 'helpers/reader_harness.dart';

dynamic _paged(WidgetTester tester) => tester.state(find.byType(PagedBookView));

dynamic _scroll(WidgetTester tester) =>
    tester.state(find.byType(NormalBookView));

RsvpController _cursor(WidgetTester tester) =>
    tester.widget<PagedBookView>(find.byType(PagedBookView)).controller;

PageStatus _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value!;

/// Every token on the page and the top of its line on screen.
Map<int, double> _pageLines(WidgetTester tester) {
  final s = _status(tester);
  return {
    for (var t = s.startToken!; t < s.endToken!; t++)
      t: _paged(tester).debugLineTopOnScreen(t) as double,
  };
}

void main() {
  for (final spacing in [kDefaultParagraphSpacing, 0.0, 1.6]) {
    testWidgets('Pages → Scroll keeps every line of the page in place '
        '(paragraph spacing $spacing)', (tester) async {
      final c = await pumpHarnessReader(
        tester,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.slide,
          bookParagraphSpacing: spacing,
          fullscreenHintSeen: true,
        ),
      );
      // A few pages in, so the page opens mid-paragraph and spans a
      // paragraph break.
      for (var i = 0; i < 3; i++) {
        await tester.tapAt(const Offset(370, 420));
        await settleFrames(tester);
      }
      final cursor = _cursor(tester);
      final first = _status(tester).startToken!;
      final lines = _pageLines(tester);
      expect(cursor.index, first);
      // The page's first line sits at the top of its text block.
      expect(lines[first], kPhoneInsets.top + kBookHeaderBand);

      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
      await tester.pumpAndSettle();
      expect(find.byType(NormalBookView), findsOneWidget);
      expect(cursor.index, first, reason: 'the cursor stays on the page top');
      final scroll = _scroll(tester);
      for (final MapEntry(key: t, value: y) in lines.entries) {
        expect(
          scroll.debugGlobalLineTopOf(t) as double,
          moreOrLessEquals(y, epsilon: 0.5),
          reason: 'token $t keeps its line height',
        );
      }
      final (top, topY) = scroll.debugReadingLine() as (int, double);
      expect(top, first, reason: 'the page top is the scroll\'s top line');
      expect(topY, moreOrLessEquals(lines[first]!, epsilon: 0.5));

      // And straight back: the same page, the same lines.
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide));
      await tester.pumpAndSettle();
      expect(_status(tester).startToken, first);
      expect(cursor.index, first);
      expect(_pageLines(tester), lines);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Scroll → Pages lands on the page holding the top line, '
      'whatever the scroll', (tester) async {
    final c = await pumpHarnessReader(
      tester,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: PageTurnStyle.slide,
        fullscreenHintSeen: true,
      ),
    );
    c
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
    await tester.pumpAndSettle();
    final cursor = tester
        .widget<NormalBookView>(find.byType(NormalBookView))
        .controller;
    for (final drag in [-700.0, -333.0, 120.0, -911.0]) {
      await tester.dragFrom(const Offset(195, 500), Offset(0, drag));
      await tester.pumpAndSettle();
      final (line, lineY) = _scroll(tester).debugReadingLine() as (int, double);
      // The reading line is wholly below the header band.
      expect(
        lineY,
        greaterThanOrEqualTo(kPhoneInsets.top + kBookHeaderBand - 0.5),
      );
      expect(cursor.index, line, reason: 'a scroll tracks its top line');

      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide));
      await tester.pumpAndSettle();
      final status = _status(tester);
      expect(status.startToken, lessThanOrEqualTo(line));
      expect(status.endToken, greaterThan(line), reason: 'no page skipped');
      expect(cursor.index, line, reason: 'the cursor stays on that line');
      // Its line is on the page — the page's first line, or below it when
      // the page opens a little earlier.
      final pagedY = _paged(tester).debugLineTopOnScreen(line) as double;
      expect(
        pagedY,
        greaterThanOrEqualTo(kPhoneInsets.top + kBookHeaderBand - 0.5),
      );
      if (status.startToken == line) {
        expect(pagedY, kPhoneInsets.top + kBookHeaderBand);
      }

      // Pages → Scroll again opens on the page's top line, in place.
      final first = status.startToken!;
      final firstY = _paged(tester).debugLineTopOnScreen(first) as double;
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
      await tester.pumpAndSettle();
      expect(
        _scroll(tester).debugGlobalLineTopOf(first) as double,
        moreOrLessEquals(firstY, epsilon: 0.5),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a jump in the scroll opens its line at the page top', (
    tester,
  ) async {
    final tokens = harnessTokens();
    await pumpHarnessReader(
      tester,
      tokens: tokens,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: PageTurnStyle.scroll,
        fullscreenHintSeen: true,
      ),
    );
    final view = tester.widget<NormalBookView>(find.byType(NormalBookView));
    final target = tokens.length ~/ 2;
    view.normalController!.revealToken(target);
    await tester.pumpAndSettle();
    final y = _scroll(tester).debugGlobalLineTopOf(target) as double;
    expect(
      y,
      moreOrLessEquals(kPhoneInsets.top + kBookHeaderBand, epsilon: 0.5),
    );
  });
}
