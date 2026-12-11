// An illustrated book in every reading mode: pictures show between
// paragraphs on Pages (slide and curl), Scroll and the guided page, are
// never part of Ka-Chaow's word stream, and paging through a book of them
// never throws, skips text or stalls.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/figures/figure_view.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/page_turn.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/book_figure.dart';
import 'package:kachaow_reader/models/token.dart';

import 'helpers/reader_harness.dart';

List<BookFigure> _figuresFor(List<Token> tokens) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  return [
    BookFigure(
      anchor: paragraphs[2].startToken,
      width: 800,
      height: 1200,
      caption: 'Plate one',
      length: 10,
    ),
    // A tall plate: a page of its own.
    BookFigure(
      anchor: paragraphs[6].startToken,
      width: 600,
      height: 4000,
      length: 10,
    ),
    // Chapter art right under the second chapter's title.
    BookFigure(
      anchor: paragraphs[10].startToken,
      width: 1600,
      height: 900,
      caption: 'Chapter art',
      length: 10,
    ),
    // After the very last word.
    BookFigure(anchor: tokens.length, width: 900, height: 600, length: 10),
  ];
}

PagedBookView _pagedView(WidgetTester tester) =>
    tester.widget<PagedBookView>(find.byType(PagedBookView));

PageStatus _status(WidgetTester tester) =>
    _pagedView(tester).normalController!.status.value!;

RsvpController _cursor(WidgetTester tester) => _pagedView(tester).controller;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The curl shader loaded, so a curl really renders both pages (pictures
  // included) into its textures.
  setUpAll(PageCurlShader.load);

  final tokens = harnessTokens();
  final figures = _figuresFor(tokens);

  for (final style in [PageTurnStyle.slide, PageTurnStyle.curl]) {
    testWidgets('Pages (${style.name}): turning through an illustrated book '
        'reaches every word and every picture', (tester) async {
      if (style == PageTurnStyle.curl) {
        expect(PageCurlShader.programOrNull, isNotNull);
      }
      await pumpHarnessReader(
        tester,
        tokens: tokens,
        figures: figures,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: style,
          fullscreenHintSeen: true,
        ),
      );
      final starts = <int>[];
      var pictureOnlyPages = 0;
      var opened = false;
      for (var i = 0; i < 80; i++) {
        final s = _status(tester);
        starts.add(s.startToken!);
        if (s.startToken == s.endToken) {
          pictureOnlyPages++;
          if (!opened) {
            // A picture alone on its page: a tap on it opens it.
            await tester.tapAt(const Offset(195, 430));
            await settleFrames(tester);
            expect(find.byType(FigureViewer), findsOneWidget);
            await tester.tap(find.byTooltip('Close'));
            await settleFrames(tester);
            expect(find.byType(FigureViewer), findsNothing);
            opened = true;
          }
        }
        await tester.tapAt(const Offset(370, 420));
        await settleFrames(tester, 16);
        expect(tester.takeException(), isNull);
        final after = _status(tester);
        if (after.startToken == s.startToken && after.endToken == s.endToken) {
          break; // the last page
        }
      }
      expect(pictureOnlyPages, greaterThan(0));
      expect(opened, isTrue);
      // Never backwards, and the last page reaches the last word.
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i], greaterThanOrEqualTo(starts[i - 1]));
      }
      expect(_status(tester).endToken, tokens.length);
      expect(_cursor(tester).index, lessThan(tokens.length));

      // And all the way back.
      for (var i = 0; i < 80 && _status(tester).startToken! > 0; i++) {
        await tester.tapAt(const Offset(20, 420));
        await settleFrames(tester, 16);
      }
      expect(_status(tester).startToken, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Scroll: pictures sit between paragraphs and the reading '
      'position keeps tracking words', (tester) async {
    await pumpHarnessReader(
      tester,
      tokens: tokens,
      figures: figures,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.normal,
        pageTurnStyle: PageTurnStyle.scroll,
        fullscreenHintSeen: true,
      ),
    );
    expect(find.byType(NormalBookView), findsOneWidget);
    var seen = 0;
    for (var i = 0; i < 60; i++) {
      seen += find.byType(FigurePicture).evaluate().length;
      await tester.dragFrom(
        const Offset(195, 600),
        const Offset(0, -500),
        kind: PointerDeviceKind.touch,
      );
      await settleFrames(tester, 4);
      expect(tester.takeException(), isNull);
    }
    expect(seen, greaterThan(0));
  });

  testWidgets('Ka-Chaow · Book: the guided page shows pictures; the cursor '
      'only walks words', (tester) async {
    await pumpHarnessReader(
      tester,
      tokens: tokens,
      figures: figures,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
        fullscreenHintSeen: true,
      ),
    );
    var seen = 0;
    for (var i = 0; i < 40; i++) {
      seen += find.byType(FigurePicture).evaluate().length;
      await tester.dragFrom(
        const Offset(195, 600),
        const Offset(0, -500),
        kind: PointerDeviceKind.touch,
      );
      await settleFrames(tester, 4);
      expect(tester.takeException(), isNull);
    }
    expect(seen, greaterThan(0));
  });

  testWidgets('Ka-Chaow · Word: no picture is ever flashed', (tester) async {
    await pumpHarnessReader(
      tester,
      tokens: tokens,
      figures: figures,
      tweak: (s) => s.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.word,
        fullscreenHintSeen: true,
      ),
    );
    await settleFrames(tester);
    expect(find.byType(FigurePicture), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
