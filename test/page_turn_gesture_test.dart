import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/ask/ask_sheet.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/page_turn.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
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
  for (var c = 1; c <= 2; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 6; p++)
      RawBlock([for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')),
  ],
]);

const _phone = Size(390, 844);

/// The reader in Read mode with [style] on a phone-sized surface, the curl
/// shader loaded (so the curl really curls).
Future<void> _pumpReader(
  WidgetTester tester,
  PageTurnStyle style, {
  Size size = _phone,
}) async {
  await tester.runAsync(PageCurlShader.load);
  expect(PageCurlShader.programOrNull, isNotNull);
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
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
  container
      .read(settingsProvider.notifier)
      .update(
        (s) => s.copyWith(readingMode: ReaderMode.normal, pageTurnStyle: style),
      );
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Turning Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 14,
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
}

dynamic _paged(WidgetTester tester) =>
    tester.state(find.byType(PagedBookView)) as dynamic;

({bool forward, double progress, bool settling})? _turn(WidgetTester t) =>
    _paged(t).debugTurn as ({bool forward, double progress, bool settling})?;

PageStatus _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value!;

RsvpController _controller(WidgetTester tester) =>
    tester.widget<PagedBookView>(find.byType(PagedBookView)).controller;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Moves [g] from [from] to [to] in [steps] frames.
Future<void> _moveIn(
  WidgetTester tester,
  TestGesture g,
  Offset from,
  Offset to, {
  int steps = 8,
  Duration frame = const Duration(milliseconds: 16),
}) async {
  for (var i = 1; i <= steps; i++) {
    _clock += frame;
    await g.moveTo(Offset.lerp(from, to, i / steps)!, timeStamp: _clock);
    await tester.pump(frame);
  }
}

/// Event time for moves, so the velocity trackers see real speeds.
Duration _clock = Duration.zero;

/// Moves [g] by [by] after [after], stamped in event time.
Future<void> _flickBy(
  WidgetTester tester,
  TestGesture g,
  Offset by, {
  Duration after = const Duration(milliseconds: 8),
}) async {
  _clock += after;
  await g.moveBy(by, timeStamp: _clock);
  await tester.pump(after);
}

/// The fold of a curl in flight is a fold a page could make.
void _expectSaneFold(WidgetTester tester) {
  final g = _paged(tester).debugCurlGeometry as CurlGeometry?;
  if (g == null) return;
  expect(g.origin.dx.isFinite && g.origin.dy.isFinite, isTrue);
  expect(g.radius.isFinite && g.radius > 0, isTrue);
  expect(g.direction.distance, closeTo(1, 1e-6));
  // Lifted by its outer edge: the fold leans no further than allowed,
  // and the lifted side is the right (never inverted).
  expect(g.direction.dx, greaterThan(0));
  expect(
    math.atan2(g.direction.dy.abs(), g.direction.dx),
    lessThanOrEqualTo(kMaxFoldAngle + 1e-6),
  );
}

void main() {
  group('turn geometry', () {
    const size = Size(390, 844);
    const grab = Offset(390, 422);
    final turned = fullyTurnedFinger(grab, size);

    test('extreme fingers are clamped into a sane fold', () {
      for (final f in [
        const Offset(390, -2000), // straight up, off-screen
        const Offset(380, 5000), // straight down
        const Offset(-3000, -3000), // far off the top left
        const Offset(5000, 422), // right, past the grab
        const Offset(200, double.infinity),
        const Offset(double.nan, 10),
      ]) {
        final c = clampTurnFinger(
          finger: f,
          grab: grab,
          turned: turned,
          size: size,
        );
        expect(c.dx, inInclusiveRange(turned.dx, grab.dx));
        expect(c.dy, inInclusiveRange(0, size.height));
        final g = curlFor(grab: grab, finger: c, size: size);
        if (g == null) continue; // lying flat
        expect(g.origin.dx.isFinite && g.origin.dy.isFinite, isTrue);
        expect(g.direction.dx, greaterThanOrEqualTo(0));
        expect(
          math.atan2(g.direction.dy.abs(), g.direction.dx),
          lessThanOrEqualTo(kMaxFoldAngle + 1e-6),
        );
      }
    });

    test('a corner held at the top cannot be pulled up off the page', () {
      const top = Offset(390, 0);
      final c = clampTurnFinger(
        finger: const Offset(250, -120),
        grab: top,
        turned: fullyTurnedFinger(top, size),
        size: size,
      );
      expect(c, const Offset(250, 0));
    });

    test('release: flicks finish, reversals and short drags cancel', () {
      bool commit(double p, double peak, double vx) => shouldCommitTurn(
        forward: true,
        progress: p,
        peak: peak,
        velocityX: vx,
      );
      expect(commit(0.05, 0.05, -1500), isTrue, reason: 'a fast flick');
      expect(commit(0.2, 0.2, 0), isFalse, reason: 'a nudge');
      expect(commit(0.6, 0.6, 0), isTrue, reason: 'past a third');
      expect(commit(0.6, 0.6, 400), isFalse, reason: 'flicked back');
      expect(commit(0.5, 0.75, 0), isFalse, reason: 'came back first');
      expect(
        shouldCommitTurn(
          forward: false,
          progress: 0.1,
          peak: 0.1,
          velocityX: 1500,
        ),
        isTrue,
      );
    });

    test('the end-of-book pull gives a little, never much', () {
      expect(rubberBand(0, 390), 0);
      expect(rubberBand(40, 390), greaterThan(0));
      expect(rubberBand(-40, 390), lessThan(0));
      expect(rubberBand(10000, 390), lessThan(390 * 0.12));
      expect(rubberBand(double.nan, 390), 0);
    });

    test('a degenerate spread folds to nothing, not NaN', () {
      expect(
        curlForSpread(
          grab: const Offset(0, 10),
          finger: const Offset(-10, 10),
          size: const Size(0, 100),
          spineX: 0,
        ),
        isNull,
      );
    });
  });

  group('curl', () {
    testWidgets('a second finger mid-curl settles it back cleanly', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final a = await tester.startGesture(const Offset(330, 420));
      await _moveIn(tester, a, const Offset(330, 420), const Offset(160, 430));
      expect(_turn(tester)!.forward, isTrue);
      expect(_turn(tester)!.progress, greaterThan(0.1));
      _expectSaneFold(tester);

      // Pinch: a second finger lands and both spread apart.
      final b = await tester.startGesture(const Offset(120, 300));
      await tester.pump();
      expect(_turn(tester)!.settling, isTrue);
      for (var i = 1; i <= 6; i++) {
        await a.moveTo(Offset(160.0 + 20 * i, 430));
        await b.moveTo(Offset(120.0 - 15 * i, 300));
        await tester.pump(const Duration(milliseconds: 16));
        _expectSaneFold(tester);
      }
      await _settle(tester);
      expect(_turn(tester), isNull, reason: 'no stuck half-curl');
      expect(_status(tester).page, 1);

      // The rest of the touch does nothing, whichever finger lifts first.
      await a.moveTo(const Offset(40, 430));
      await tester.pump();
      expect(_turn(tester), isNull);
      await b.up();
      await a.moveTo(const Offset(300, 430));
      await tester.pump();
      expect(_turn(tester), isNull);
      await a.up();
      await _settle(tester);
      expect(_status(tester).page, 1);

      // A fresh single-finger swipe turns as usual.
      await tester.flingFrom(
        const Offset(330, 420),
        const Offset(-200, 0),
        1500,
      );
      await _settle(tester);
      expect(_status(tester).page, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pinch never starts a curl, a two-finger tap never turns', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final a = await tester.startGesture(const Offset(250, 420));
      final b = await tester.startGesture(const Offset(150, 420));
      for (var i = 1; i <= 8; i++) {
        await a.moveTo(Offset(250.0 + 15 * i, 420));
        await b.moveTo(Offset(150.0 - 15 * i, 420));
        await tester.pump(const Duration(milliseconds: 16));
        expect(_turn(tester), isNull);
      }
      await a.up();
      await b.up();
      await _settle(tester);
      expect(_status(tester).page, 1);

      // Two fingers tapping the next-page zone.
      final c = await tester.startGesture(const Offset(360, 400));
      final d = await tester.startGesture(const Offset(350, 500));
      await tester.pump(const Duration(milliseconds: 40));
      await c.up();
      await d.up();
      await _settle(tester);
      expect(_status(tester).page, 1);

      // ...while a single tap still turns.
      await tester.tapAt(const Offset(360, 420));
      await _settle(tester);
      expect(_status(tester).page, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a drag from the top edge folds by the corner, never inverted',
      (tester) async {
        await _pumpReader(tester, PageTurnStyle.curl);
        final g = await tester.startGesture(const Offset(340, 2));
        // Left and up off the screen, then down past the bottom, then far
        // off the left: every fold stays a page fold.
        await _moveIn(tester, g, const Offset(340, 2), const Offset(200, -80));
        expect(_turn(tester)!.forward, isTrue);
        final f = _paged(tester).debugTurnFinger as Offset;
        expect(f.dy, 0, reason: 'the top corner stays on the page');
        _expectSaneFold(tester);
        await _moveIn(
          tester,
          g,
          const Offset(200, -80),
          const Offset(150, 1200),
        );
        _expectSaneFold(tester);
        await _moveIn(
          tester,
          g,
          const Offset(150, 1200),
          const Offset(-900, 400),
        );
        _expectSaneFold(tester);
        await g.up();
        await _settle(tester);
        expect(_turn(tester), isNull);
        expect(_status(tester).page, 2);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a tap on Ask opens it and leaves the page alone', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final ask = find.byTooltip('Ask about this book');
      expect(ask, findsOneWidget);
      final before = _status(tester).page;
      await tester.tap(ask);
      await _settle(tester);
      expect(find.byType(AskSheet), findsOneWidget);
      expect(_turn(tester), isNull);
      expect(_status(tester).page, before);
    });

    testWidgets('a vertical swipe never starts a curl', (tester) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      for (final d in [const Offset(0, -320), const Offset(40, 300)]) {
        final g = await tester.startGesture(const Offset(200, 450));
        await _moveIn(
          tester,
          g,
          const Offset(200, 450),
          const Offset(200, 450) + d,
        );
        expect(_turn(tester), isNull);
        // Turning sideways afterwards doesn't start one either.
        await _moveIn(
          tester,
          g,
          const Offset(200, 450) + d,
          const Offset(20, 450),
        );
        expect(_turn(tester), isNull);
        await g.up();
        await _settle(tester);
        expect(_status(tester).page, 1);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fast flick turns, however short', (tester) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final g = await tester.startGesture(const Offset(300, 420));
      for (var i = 1; i <= 3; i++) {
        await _flickBy(tester, g, const Offset(-25, -6));
        _expectSaneFold(tester);
      }
      await g.up();
      await tester.pump();
      expect(_turn(tester)!.settling, isTrue);
      await _settle(tester);
      expect(_status(tester).page, 2);

      // And a hard flick back returns, with a wild overshoot clamped.
      await tester.flingFrom(
        const Offset(80, 420),
        const Offset(600, 40),
        4000,
      );
      await _settle(tester);
      expect(_status(tester).page, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reversing mid-drag cancels the turn', (tester) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final g = await tester.startGesture(const Offset(340, 420));
      await _moveIn(tester, g, const Offset(340, 420), const Offset(-150, 420));
      final peak = _turn(tester)!.progress;
      expect(peak, greaterThan(0.5));
      // Back toward the edge, slowly, and let go while still past a third.
      await _moveIn(
        tester,
        g,
        const Offset(-150, 420),
        const Offset(-40, 420),
        steps: 12,
        frame: const Duration(milliseconds: 40),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(_turn(tester)!.progress, greaterThan(0.33));
      await g.up();
      await _settle(tester);
      expect(_turn(tester), isNull);
      expect(_status(tester).page, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a touch while a cancelled turn settles never commits it', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final g = await tester.startGesture(const Offset(340, 420));
      await _moveIn(tester, g, const Offset(340, 420), const Offset(-160, 420));
      // Flick back: the turn (well past half) settles back.
      for (var i = 0; i < 3; i++) {
        await _flickBy(tester, g, const Offset(30, 0));
      }
      await g.up();
      await tester.pump(const Duration(milliseconds: 16));
      expect(_turn(tester)!.settling, isTrue);
      expect(_turn(tester)!.progress, greaterThan(0.5));
      // A new drag takes over before it lands.
      final h = await tester.startGesture(const Offset(300, 500));
      await _moveIn(tester, h, const Offset(300, 500), const Offset(260, 500));
      expect(_status(tester).page, 1, reason: 'the settle-back stays put');
      expect(_turn(tester)!.forward, isTrue);
      await h.up();
      await _settle(tester);
      expect(_status(tester).page, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the first page resists a backward pull, the last a forward', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final g = await tester.startGesture(const Offset(100, 420));
      await _moveIn(tester, g, const Offset(100, 420), const Offset(380, 420));
      expect(_turn(tester), isNull, reason: 'nothing before the first page');
      final pull = _paged(tester).debugEdgePull as double;
      expect(pull, greaterThan(4));
      expect(pull, lessThan(60));
      await g.up();
      await _settle(tester);
      expect(_paged(tester).debugEdgePull, 0);
      expect(_status(tester).page, 1);

      // To the end of the book.
      final c = _controller(tester);
      c.seekTo(c.tokens.length - 1);
      await _settle(tester);
      final last = _status(tester).page;
      expect(last, _status(tester).totalPages);
      final h = await tester.startGesture(const Offset(340, 420));
      await _moveIn(tester, h, const Offset(340, 420), const Offset(30, 420));
      expect(_turn(tester), isNull);
      final back = _paged(tester).debugEdgePull as double;
      expect(back, lessThan(-4));
      expect(back, greaterThan(-60));
      // A second finger mid-pull lets it go too.
      final k = await tester.startGesture(const Offset(200, 200));
      await _settle(tester);
      expect(_paged(tester).debugEdgePull, 0);
      await h.up();
      await k.up();
      await _settle(tester);
      expect(_status(tester).page, last);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a resize mid-curl lands it and drops the drag', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      final g = await tester.startGesture(const Offset(340, 420));
      await _moveIn(tester, g, const Offset(340, 420), const Offset(240, 420));
      expect(_turn(tester), isNotNull);
      // Rotate.
      tester.view.physicalSize = const Size(844, 390) * 3;
      await tester.pump();
      await tester.pump(kPagedResizeSettle);
      await tester.pump();
      expect(_turn(tester), isNull, reason: 'no half-curl left behind');
      // The finger carries on: nothing restarts from a stale start point.
      await _moveIn(tester, g, const Offset(240, 420), const Offset(60, 380));
      expect(_turn(tester), isNull);
      await g.up();
      await _settle(tester);
      expect(_turn(tester), isNull);
      expect(_status(tester).page, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('taps and long-press still work and never curl', (
      tester,
    ) async {
      await _pumpReader(tester, PageTurnStyle.curl);
      await tester.tapAt(const Offset(360, 420));
      await tester.pump(const Duration(milliseconds: 30));
      expect(_turn(tester)!.forward, isTrue);
      await _settle(tester);
      expect(_status(tester).page, 2);
      await tester.tapAt(const Offset(40, 420));
      await _settle(tester);
      expect(_status(tester).page, 1);

      // Long-press a word: it is selected, and nothing turns.
      final g = await tester.startGesture(const Offset(120, 300));
      await tester.pump(const Duration(milliseconds: 700));
      expect(_turn(tester), isNull);
      await g.up();
      await tester.pump();
      expect(_paged(tester).debugSelection.isActive, isTrue);
      expect(_status(tester).page, 1);
      expect(tester.takeException(), isNull);
    });
  });

  for (final style in [PageTurnStyle.slide, PageTurnStyle.fade]) {
    group(style.name, () {
      testWidgets('a second finger settles the turn back', (tester) async {
        await _pumpReader(tester, style);
        final a = await tester.startGesture(const Offset(330, 420));
        await _moveIn(
          tester,
          a,
          const Offset(330, 420),
          const Offset(-20, 420),
        );
        expect(_turn(tester)!.progress, greaterThan(0.4));
        final b = await tester.startGesture(const Offset(60, 300));
        await _moveIn(tester, b, const Offset(60, 300), const Offset(10, 300));
        await _moveIn(
          tester,
          a,
          const Offset(-20, 420),
          const Offset(-90, 420),
        );
        await _settle(tester);
        expect(_turn(tester), isNull);
        await a.up();
        await b.up();
        await _settle(tester);
        expect(_status(tester).page, 1);
        expect(tester.takeException(), isNull);
      });

      testWidgets('vertical swipes, flicks, reversals and the ends', (
        tester,
      ) async {
        await _pumpReader(tester, style);
        await tester.dragFrom(const Offset(200, 600), const Offset(10, -300));
        await _settle(tester);
        expect(_status(tester).page, 1);

        await tester.flingFrom(
          const Offset(300, 420),
          const Offset(-70, 0),
          2000,
        );
        await _settle(tester);
        expect(_status(tester).page, 2);

        final g = await tester.startGesture(const Offset(340, 420));
        await _moveIn(
          tester,
          g,
          const Offset(340, 420),
          const Offset(-150, 420),
        );
        await _moveIn(
          tester,
          g,
          const Offset(-150, 420),
          const Offset(-40, 420),
          steps: 12,
          frame: const Duration(milliseconds: 40),
        );
        await tester.pump(const Duration(milliseconds: 200));
        await g.up();
        await _settle(tester);
        expect(_status(tester).page, 2, reason: 'reversed: stays');

        await tester.flingFrom(
          const Offset(80, 420),
          const Offset(150, 0),
          2000,
        );
        await _settle(tester);
        expect(_status(tester).page, 1);
        final h = await tester.startGesture(const Offset(100, 420));
        await _moveIn(
          tester,
          h,
          const Offset(100, 420),
          const Offset(380, 420),
        );
        expect(_turn(tester), isNull);
        expect(_paged(tester).debugEdgePull as double, greaterThan(0));
        await h.up();
        await _settle(tester);
        expect(_paged(tester).debugEdgePull, 0);
        expect(_status(tester).page, 1);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('a spread leaf dragged past the spine stays bound to it', (
    tester,
  ) async {
    await _pumpReader(tester, PageTurnStyle.curl, size: const Size(1366, 1024));
    expect(_paged(tester).debugSpread, isTrue);
    const spine = 683.0;
    var at = const Offset(1300, 500);
    final g = await tester.startGesture(at);
    for (final to in [
      const Offset(900, 700),
      const Offset(300, -200), // past the spine, off the top
      const Offset(-600, 1400), // off the bottom left
    ]) {
      await _moveIn(tester, g, at, to);
      at = to;
      final c = _paged(tester).debugCurlGeometry as CurlGeometry?;
      expect(c, isNotNull);
      expect(c!.origin.dx.isFinite && c.radius.isFinite, isTrue);
      expect(c.direction.dx, greaterThan(0));
      expect(c.distanceOf(const Offset(spine, 0)), lessThanOrEqualTo(0.01));
      expect(c.distanceOf(const Offset(spine, 1024)), lessThanOrEqualTo(0.01));
    }
    await g.up();
    await _settle(tester);
    expect(_turn(tester), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scroll mode keeps scrolling with two fingers down', (
    tester,
  ) async {
    await _pumpReader(tester, PageTurnStyle.scroll);
    expect(find.byType(NormalBookView), findsOneWidget);
    final a = await tester.startGesture(const Offset(200, 600));
    final b = await tester.startGesture(const Offset(120, 650));
    for (var i = 0; i < 10; i++) {
      await a.moveBy(const Offset(0, -30));
      await b.moveBy(const Offset(0, -45));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await a.up();
    await b.up();
    await _settle(tester);
    expect(
      tester
          .widget<NormalBookView>(find.byType(NormalBookView))
          .controller
          .index,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
  });
}
