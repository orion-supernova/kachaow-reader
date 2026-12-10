import 'dart:ui' show lerpDouble;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/window/live_resize.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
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

/// Simulates live window resizes — a drag, the macOS full-screen
/// animation, an iPad rotation — by stepping the surface size frame by
/// frame, and checks the readers hold still through them.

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
    for (var p = 0; p < 14; p++)
      RawBlock([for (var w = 0; w < 60; w++) 'word$c$p$w'].join(' ')),
  ],
]);

/// A Mac window: 1120×732 points of content, at 2×.
const _windowed = Size(1120, 732);

/// The same Mac in full screen.
const _fullScreen = Size(1512, 982);

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 2;
}

Future<ProviderContainer> _pumpReader(
  WidgetTester tester, {
  required AppSettings Function(AppSettings) tweak,
  Size size = _windowed,
}) async {
  _setSize(tester, size);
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
  container
      .read(settingsProvider.notifier)
      .update(
        (s) => tweak(
          s.copyWith(readingMode: ReaderMode.normal, bookFontSize: 20),
        ),
      );
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Resize Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 45,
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
  return container;
}

/// Steps the surface from [from] to [to] over [frames] 16 ms frames, the
/// way a resize animation delivers it, calling [onFrame] after each.
Future<void> _liveResize(
  WidgetTester tester, {
  required Size from,
  required Size to,
  int frames = 30,
  void Function(int frame)? onFrame,
}) async {
  for (var i = 1; i <= frames; i++) {
    final t = Curves.easeInOut.transform(i / frames);
    _setSize(
      tester,
      Size(
        lerpDouble(from.width, to.width, t)!,
        lerpDouble(from.height, to.height, t)!,
      ),
    );
    await tester.pump(const Duration(milliseconds: 16));
    onFrame?.call(i);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

dynamic _paged(WidgetTester tester) =>
    tester.state(find.byType(PagedBookView));

PageStatus _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value!;

Future<void> _turnForward(WidgetTester tester, int pages) async {
  for (var i = 0; i < pages; i++) {
    tester
        .widget<PagedBookView>(find.byType(PagedBookView))
        .normalController!
        .step(1);
    await _settle(tester);
  }
}

void main() {
  for (final style in [PageTurnStyle.curl, PageTurnStyle.slide]) {
    group('paged reader (${style.name})', () {
      testWidgets('a full-screen resize lays out once, after it settles', (
        tester,
      ) async {
        await _pumpReader(
          tester,
          tweak: (s) => s.copyWith(pageTurnStyle: style),
        );
        await _turnForward(tester, 3);
        final anchor = _paged(tester).debugFirstToken as int;
        expect(anchor, greaterThan(0));
        final layouts = _paged(tester).debugLayoutCount as int;
        final spread = _paged(tester).debugSpread as bool;
        final cursor = anchor;

        await _liveResize(
          tester,
          from: _windowed,
          to: _fullScreen,
          onFrame: (_) {
            // No re-pagination per frame; the same pages stay up.
            expect(_paged(tester).debugLayoutCount, layouts);
            expect(_paged(tester).debugResizePending, isTrue);
            expect(_paged(tester).debugFirstToken, anchor);
            expect(_paged(tester).debugSpread, spread);
            expect(_paged(tester).debugLayoutSize, _windowed);
          },
        );

        // Settled: one re-layout for the new size, re-anchored on the
        // same token, crossfading from the old pages.
        await tester.pump(kPagedResizeSettle);
        await tester.pump();
        expect(_paged(tester).debugLayoutCount, layouts + 1);
        expect(_paged(tester).debugLayoutSize, _fullScreen);
        expect(_paged(tester).debugResizePending, isFalse);
        expect(_paged(tester).debugCrossfading, isTrue);
        final status = _status(tester);
        expect(status.startToken, lessThanOrEqualTo(cursor));
        expect(status.endToken, greaterThan(cursor));

        await _settle(tester);
        expect(_paged(tester).debugCrossfading, isFalse);
        expect(_paged(tester).debugLayoutCount, layouts + 1);
        expect(tester.takeException(), isNull);
      });

      testWidgets('leaving full screen: no spread flip mid-way', (
        tester,
      ) async {
        await _pumpReader(
          tester,
          size: _fullScreen,
          tweak: (s) => s.copyWith(pageTurnStyle: style),
        );
        await _turnForward(tester, 2);
        expect(_paged(tester).debugSpread, isTrue);
        final anchor = _paged(tester).debugFirstToken as int;
        final layouts = _paged(tester).debugLayoutCount as int;

        // Down to a narrow window: auto spread ends at 900 wide, but only
        // once the resize is over.
        const narrow = Size(760, 732);
        await _liveResize(
          tester,
          from: _fullScreen,
          to: narrow,
          onFrame: (_) {
            expect(_paged(tester).debugSpread, isTrue);
            expect(_paged(tester).debugLayoutCount, layouts);
          },
        );
        await tester.pump(kPagedResizeSettle);
        await tester.pump();
        expect(_paged(tester).debugSpread, isFalse);
        expect(_paged(tester).debugLayoutCount, layouts + 1);
        final status = _status(tester);
        expect(status.startToken, lessThanOrEqualTo(anchor));
        expect(status.endToken, greaterThan(anchor));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('paged: a typography change still re-lays out at once', (
    tester,
  ) async {
    final container = await _pumpReader(
      tester,
      tweak: (s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide),
    );
    final layouts = _paged(tester).debugLayoutCount as int;
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(bookFontSize: 24));
    await tester.pump();
    expect(_paged(tester).debugLayoutCount, layouts + 1);
    expect(_paged(tester).debugResizePending, isFalse);
    expect(_paged(tester).debugCrossfading, isFalse);

    // …even in the middle of a resize.
    await _liveResize(tester, from: _windowed, to: _fullScreen, frames: 6);
    expect(_paged(tester).debugResizePending, isTrue);
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(bookFontSize: 21));
    await tester.pump();
    expect(_paged(tester).debugLayoutCount, layouts + 2);
    expect(_paged(tester).debugResizePending, isFalse);
    // Set for the size on screen right now, not the pre-resize one.
    expect(_paged(tester).debugLayoutSize, isNot(_windowed));
    await _settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('paged: a resize that comes back needs no re-layout', (
    tester,
  ) async {
    await _pumpReader(
      tester,
      tweak: (s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide),
    );
    final layouts = _paged(tester).debugLayoutCount as int;
    await _liveResize(tester, from: _windowed, to: const Size(1200, 760));
    await _liveResize(tester, from: const Size(1200, 760), to: _windowed);
    expect(_paged(tester).debugResizePending, isFalse);
    await _settle(tester);
    expect(_paged(tester).debugLayoutCount, layouts);
    expect(tester.takeException(), isNull);
  });

  group('scroll reader', () {
    dynamic scroll(WidgetTester tester) =>
        tester.state(find.byType(NormalBookView));

    ScrollPosition position(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(NormalBookView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    for (final (name, to) in [
      ('entering full screen', _fullScreen),
      ('narrowing the window', const Size(640, 700)),
    ]) {
      testWidgets('$name keeps the top line pinned, every frame', (
        tester,
      ) async {
        await _pumpReader(
          tester,
          tweak: (s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll),
        );
        position(tester).jumpTo(2400);
        await _settle(tester);
        final (token, y) = scroll(tester).debugTopLine() as (int, double);
        expect(token, greaterThan(0));
        double? lineY() => scroll(tester).debugLineTopOf(token) as double?;

        await _liveResize(
          tester,
          from: _windowed,
          to: to,
          onFrame: (frame) {
            // The line holding the top token stays exactly where it was
            // (its neighbours re-wrap around it), and is never off by a
            // frame: the correction lands inside layout.
            expect(scroll(tester).debugAnchor, (token, y));
            expect(lineY(), closeTo(y, 0.5), reason: 'frame $frame');
          },
        );
        await _settle(tester);
        expect(scroll(tester).debugAnchor, isNull);
        expect(lineY(), closeTo(y, 0.5));

        // After settling the reader scrolls freely again.
        position(tester).jumpTo(position(tester).pixels + 300);
        await tester.pump();
        expect(scroll(tester).debugTopLine()!.$1, isNot(token));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('StableBreakpoint', () {
    test('holds its side within the hysteresis band', () {
      final b = StableBreakpoint(840, hysteresis: 40);
      expect(b.resolve(900), isTrue);
      expect(b.resolve(830), isTrue); // within the band: no flip
      expect(b.resolve(819), isFalse);
      expect(b.resolve(850), isFalse); // within the band again
      expect(b.resolve(861), isTrue);
    });

    test('holds still while frozen', () {
      final b = StableBreakpoint(840);
      expect(b.resolve(1000), isTrue);
      expect(b.resolve(600, frozen: true), isTrue);
      expect(b.resolve(600), isFalse);
    });
  });
}
