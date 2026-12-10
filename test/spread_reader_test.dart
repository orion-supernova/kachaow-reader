import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/page_turn.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/reader/reader_light.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 3; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 10; p++)
      RawBlock([for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')),
  ],
]);

/// The reader in Read mode on an iPad-landscape surface (1366×1024).
Future<(ProviderContainer, List<Token>)> _pumpReader(
  WidgetTester tester, {
  Size size = const Size(1366, 1024),
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final tokens = _tokens();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
    ],
  );
  addTearDown(container.dispose);
  container.read(settingsProvider.notifier).update((s) {
    final base = s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.slide,
      bookFontSize: 22,
    );
    return tweak == null ? base : tweak(base);
  });
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Spread Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 33,
          importedAt: DateTime(2026),
        ),
      );
  final book = (await container.read(libraryRepositoryProvider).getBook('b1'))!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: ReaderScreen(book: book),
      ),
    ),
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return (container, tokens);
}

dynamic _state(WidgetTester tester) => tester.state(find.byType(PagedBookView));

List<PageRef?> _unit(WidgetTester tester) =>
    (_state(tester).debugUnit as List).cast<PageRef?>();

PageStatus? _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// A layout of [pages] one-line pages, for the pairing math.
BookLayout _tinyLayout({required int paragraphs}) {
  final tokens = Tokenizer(
    FrequencySet(const []),
  ).tokenize([for (var i = 0; i < paragraphs; i++) RawBlock('Line $i.')]);
  final slices = ReaderContext.paragraphs(tokens);
  const body = TextStyle(fontSize: 10, height: 1.0);
  return BookLayout(
    tokens: tokens,
    paragraphs: slices,
    chapters: buildChapters(slices),
    typography: const BookTypography(
      body: body,
      heading: body,
      textAlign: TextAlign.start,
      textScaler: TextScaler.noScaling,
      paragraphGap: 0,
      headingGapAbove: 0,
      headingGapBelow: 0,
    ),
    // One line per page.
    pageSize: const Size(300, 12),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('spread pagination', () {
    test('odd folios sit on the right; page 1 opens alone', () {
      expect(spreadIndexOf(0), 0);
      expect(spreadIndexOf(1), 1);
      expect(spreadIndexOf(2), 1);
      expect(spreadIndexOf(3), 2);
      expect(spreadPages(0), (null, 0));
      expect(spreadPages(1), (1, 2));
      expect(spreadPages(4), (7, 8));
      // Folio = index + 1: every right-hand page is odd.
      for (var k = 0; k < 20; k++) {
        expect((spreadPages(k).$2 + 1).isOdd, isTrue);
      }
    });

    test('spreads walk the book in pairs, across section seams', () {
      final layout = _tinyLayout(paragraphs: 7);
      addTearDown(layout.dispose);
      final first = layout.spreadOf(const PageRef(0, 0));
      expect(first.left, isNull);
      expect(first.right, const PageRef(0, 0));
      final seen = <PageRef>[...first.pages];
      var s = first;
      while (true) {
        final n = layout.nextSpread(s);
        if (n == null) break;
        expect(n.left, isNotNull);
        seen.addAll(n.pages);
        s = n;
      }
      // 7 pages: [_,1] [2,3] [4,5] [6,7] — the last spread is full.
      expect(seen.length, 7);
      expect(s.right, isNotNull);
      // And back again to the opening spread.
      var back = s;
      var steps = 0;
      for (
        var p = layout.previousSpread(back);
        p != null;
        p = layout.previousSpread(back)
      ) {
        back = p;
        steps++;
      }
      expect(steps, 3);
      expect(back, first);
      // Any page of a spread resolves to that spread.
      expect(
        layout.spreadOf(const PageRef(0, 4)),
        layout.spreadOf(const PageRef(0, 3)),
      );
    });

    test('a book ending on a left page leaves the right one blank', () {
      final layout = _tinyLayout(paragraphs: 6);
      addTearDown(layout.dispose);
      final last = layout.spreadOf(const PageRef(0, 5));
      expect(last.left, const PageRef(0, 5));
      expect(last.right, isNull);
      expect(layout.nextSpread(last), isNull);
    });

    test('the spread curl holds the leaf at the spine and lands it flat', () {
      const size = Size(1366, 1024);
      const spine = 683.0;
      const grab = Offset(1366, 900);
      // Early in the turn: a full-radius free fold near the right edge.
      final early = curlForSpread(
        grab: grab,
        finger: const Offset(1200, 900),
        size: size,
        spineX: spine,
      )!;
      expect(early.origin.dx, greaterThan(spine));
      expect(early.radius, greaterThan(30));
      // Fully turned: the fold sits on the spine and the bend has
      // tightened, so the leaf lies flat over the left page.
      final turned = curlForSpread(
        grab: grab,
        finger: spreadTurnedFinger(grab, spine),
        size: size,
        spineX: spine,
      )!;
      expect(turned.origin.dx, closeTo(spine, 1));
      expect(turned.radius, lessThan(3));
      // The spine never ends up on the curling side.
      for (final f in [800.0, 400.0, 0.0]) {
        final g = curlForSpread(
          grab: grab,
          finger: Offset(f, 860),
          size: size,
          spineX: spine,
        )!;
        expect(g.distanceOf(const Offset(spine, 0)), lessThanOrEqualTo(0.01));
        expect(
          g.distanceOf(const Offset(spine, 1024)),
          lessThanOrEqualTo(0.01),
        );
      }
    });
  });

  group('spread reader', () {
    testWidgets('auto shows two pages on a landscape iPad', (tester) async {
      await _pumpReader(tester);
      expect(_state(tester).debugSpread, isTrue);
      final unit = _unit(tester);
      expect(unit, hasLength(2));
      expect(unit.first, isNull, reason: 'page 1 opens on the right');
      expect(unit.last, const PageRef(0, 0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('single forces one page; portrait auto is single too', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(pageSpread: PageSpread.single),
      );
      expect(_state(tester).debugSpread, isFalse);
      expect(_unit(tester), hasLength(1));
    });

    testWidgets('portrait auto shows one page', (tester) async {
      await _pumpReader(tester, size: const Size(1024, 1366));
      expect(_state(tester).debugSpread, isFalse);
    });

    testWidgets('tapping the outer thirds turns a whole spread', (
      tester,
    ) async {
      await _pumpReader(tester);
      // Forward from the opening spread [_, 1] to [2, 3].
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      var unit = _unit(tester);
      expect(unit[0], isNotNull);
      expect(unit[1], isNotNull);
      final status = _status(tester)!;
      expect(status.page, 2);
      expect(status.lastPage, 3);
      // Forward again: pages 4 and 5.
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      expect(_status(tester)!.page, 4);
      expect(_status(tester)!.lastPage, 5);
      // Back: 2 and 3.
      await tester.tapAt(const Offset(60, 500));
      await _settle(tester);
      expect(_status(tester)!.page, 2);
      // The middle toggles chrome instead of turning.
      await tester.tapAt(const Offset(683, 500));
      await _settle(tester);
      expect(_status(tester)!.page, 2);
      unit = _unit(tester);
      expect(unit, hasLength(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the bottom bar reads the spread as a page range', (
      tester,
    ) async {
      await _pumpReader(tester);
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      final total = _status(tester)!.totalPages!;
      expect(find.text('Pages 2–3 of $total'), findsOneWidget);
    });

    testWidgets('highlights and selection span both pages', (tester) async {
      final (_, tokens) = await _pumpReader(tester);
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      final unit = _unit(tester);
      final status = _status(tester)!;
      // A range from the left page's last words into the right page's
      // first ones paints on both halves of the spread.
      final layoutState = _state(tester);
      final startTok = status.startToken!;
      final endTok = status.endToken!;
      expect(unit.every((r) => r != null), isTrue);
      final rects = (layoutState.debugRangeRects(startTok, endTok) as List)
          .cast<Rect>();
      expect(rects.any((r) => r.right <= 683), isTrue);
      expect(rects.any((r) => r.left >= 683), isTrue);
      // Long-press a word on the right page: it is selected, exactly.
      final right = rects.where((r) => r.left >= 683).first;
      await tester.longPressAt(right.centerLeft + const Offset(8, 0));
      await tester.pump();
      final sel = (layoutState.debugSelection as dynamic).range as dynamic;
      expect(sel, isNotNull);
      final selected = sel.start as int;
      expect(selected, greaterThanOrEqualTo(startTok));
      expect(tokens[selected].text, startsWith('word'));
      final word = (layoutState.debugRangeRects(selected, selected + 1) as List)
          .cast<Rect>();
      expect(word.single.left, greaterThanOrEqualTo(683));
    });

    testWidgets('the Line Guide walks from the left page onto the right', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(lineGuideEnabled: true, lineGuideLines: 1),
      );
      final nc = tester
          .widget<PagedBookView>(find.byType(PagedBookView))
          .normalController!;
      // Past the opening spread so both pages carry text.
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      expect((_state(tester).debugBandRect as Rect).left, 0);
      var guard = 0;
      while ((_state(tester).debugBandRect as Rect).left < 683 &&
          guard++ < 200) {
        nc.step(1);
        await tester.pump();
      }
      final band = _state(tester).debugBandRect as Rect;
      expect(band.left, closeTo(683, 0.5), reason: 'onto the right page');
      expect(band.width, closeTo(683, 0.5), reason: 'one page wide');
      // It moved without turning: both pages still on screen.
      expect(_unit(tester).every((r) => r != null), isTrue);
      // Stepping back crosses the spine again to the left page's last line.
      nc.step(-1);
      await tester.pump();
      expect((_state(tester).debugBandRect as Rect).left, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('reader light', () {
    testWidgets('dimmer and warm light cover the reader, taps pass through', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(readerDim: 0.4, warmLight: 0.5),
      );
      final overlay = find.byType(ReaderLightOverlay);
      expect(overlay, findsOneWidget);
      final paint = tester.widget<CustomPaint>(
        find.descendant(of: overlay, matching: find.byType(CustomPaint)),
      );
      final painter = paint.painter! as ReaderLightPainter;
      expect(painter.dim, 0.4);
      expect(painter.warmth, 0.5);
      final ignore = tester.widget<IgnorePointer>(
        find.descendant(of: overlay, matching: find.byType(IgnorePointer)),
      );
      expect(ignore.ignoring, isTrue);
      // A tap on the right third still reaches the page beneath.
      await tester.tapAt(const Offset(1300, 500));
      await _settle(tester);
      expect(_status(tester)!.page, 2);
    });

    testWidgets('auto warm follows the clock', (tester) async {
      const s = AppSettings(warmLight: 0.8, autoWarm: true);
      ReaderLightPainter painterAt(DateTime t) =>
          tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!
              as ReaderLightPainter;
      for (final (time, warmth) in [
        (DateTime(2026, 1, 1, 12), 0.0),
        (DateTime(2026, 1, 1, 19, 5), 0.4),
        (DateTime(2026, 1, 1, 23), 0.8),
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: ReaderLightOverlay(
              key: ValueKey(time),
              settings: s,
              clock: () => time,
            ),
          ),
        );
        expect(painterAt(time).warmth, closeTo(warmth, 1e-9));
      }
    });

    test('night factor: on 19:00–07:00, ten-minute fades', () {
      double at(int h, int m) => nightWarmFactor(DateTime(2026, 3, 1, h, m));
      expect(at(12, 0), 0);
      expect(at(18, 59), 0);
      expect(at(19, 0), 0);
      expect(at(19, 5), 0.5);
      expect(at(19, 10), 1);
      expect(at(23, 59), 1);
      expect(at(3, 0), 1);
      expect(at(6, 59), 1);
      expect(at(7, 5), 0.5);
      expect(at(7, 10), 0);
      // Without the schedule the slider is the warmth, day or night.
      const manual = AppSettings(warmLight: 0.3);
      expect(effectiveWarmth(manual, DateTime(2026, 3, 1, 12)), 0.3);
      expect(warmMultiplyColor(0), const Color(0xFFFFFFFF));
    });
  });
}
