import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/goals/goal_notifications.dart'
    show rootNavigatorKey;
import 'package:kachaow_reader/features/player/reader_dock.dart';
import 'package:kachaow_reader/features/reader/book_search.dart';
import 'package:kachaow_reader/features/reader/line_guide.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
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
    for (var p = 0; p < 8; p++)
      RawBlock(
        [
          for (var w = 0; w < 40; w++) 'word$c$p$w',
          if (c == 3 && p == 4) 'Zephyr',
        ].join(' '),
      ),
  ],
]);

/// Pumps the reader in Read mode with [style] on a phone-sized surface.
Future<(ProviderContainer, AppDatabase, List<Token>)> _pumpReader(
  WidgetTester tester, {
  PageTurnStyle style = PageTurnStyle.slide,
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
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
  container.read(settingsProvider.notifier).update((s) {
    final base = s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: style,
    );
    return tweak == null ? base : tweak(base);
  });
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Paged Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 27,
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
  // Unmount before the in-memory database closes (teardowns run last-in
  // first-out): the reader saves its position on dispose.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pump();
  await tester.pump();
  // Let background pagination finish so page numbers are known.
  await tester.pump(const Duration(milliseconds: 400));
  return (container, db, tokens);
}

RsvpController _controllerOf(WidgetTester tester) =>
    tester.widget<PagedBookView>(find.byType(PagedBookView)).controller;

PageStatus? _status(WidgetTester tester) => tester
    .widget<PagedBookView>(find.byType(PagedBookView))
    .normalController!
    .status
    .value;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('Read mode lays the book out as numbered pages', (tester) async {
    await _pumpReader(tester);
    expect(find.byType(PagedBookView), findsOneWidget);
    expect(find.byType(NormalBookView), findsNothing);
    expect(find.byType(ReaderControls), findsNothing);
    final status = _status(tester)!;
    expect(status.page, 1);
    expect(status.totalPages, greaterThan(3));
    expect(status.chapterTitle, 'Chapter 1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping the right edge turns forward, the left edge back', (
    tester,
  ) async {
    await _pumpReader(tester);
    final c = _controllerOf(tester);
    expect(c.index, 0);

    await tester.tapAt(const Offset(370, 420));
    await _settle(tester);
    expect(_status(tester)!.page, 2);
    final secondPageStart = c.index;
    expect(secondPageStart, greaterThan(0));
    expect(_status(tester)!.startToken, secondPageStart);

    await tester.tapAt(const Offset(20 + 10, 420));
    await _settle(tester);
    expect(_status(tester)!.page, 1);
    expect(c.index, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe turns the page; a short drag settles back', (
    tester,
  ) async {
    await _pumpReader(tester);
    await tester.dragFrom(const Offset(340, 400), const Offset(-40, 0));
    await _settle(tester);
    expect(_status(tester)!.page, 1, reason: 'a nudge should not turn');

    await tester.flingFrom(const Offset(340, 400), const Offset(-200, 0), 1200);
    await _settle(tester);
    expect(_status(tester)!.page, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the cover-to-end walk visits every page once', (tester) async {
    await _pumpReader(tester, style: PageTurnStyle.fade);
    final total = _status(tester)!.totalPages!;
    final c = _controllerOf(tester);
    var last = -1;
    for (var i = 1; i < total; i++) {
      await tester.tapAt(const Offset(370, 420));
      await _settle(tester);
      expect(_status(tester)!.page, i + 1);
      expect(c.index, greaterThan(last));
      last = c.index;
    }
    // Past the last page nothing happens.
    await tester.tapAt(const Offset(370, 420));
    await _settle(tester);
    expect(_status(tester)!.page, total);
  });

  testWidgets('the top-bar ribbon bookmarks the page and lights up', (
    tester,
  ) async {
    final (_, db, _) = await _pumpReader(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.byTooltip(l10n.readerBookmarkPage));
    await tester.pump();
    await tester.pump();
    final marks = await db.select(db.bookmarks).get();
    expect(marks, hasLength(1));
    expect(marks.single.tokenIndex, 0);
    await tester.pump();
    expect(find.byTooltip(l10n.readerRemoveBookmark), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  testWidgets('the Line Guide steps line by line and onto the next page', (
    tester,
  ) async {
    await _pumpReader(
      tester,
      tweak: (s) => s.copyWith(lineGuideEnabled: true, lineGuideLines: 1),
    );
    final c = _controllerOf(tester);
    expect(c.index, 0);
    // Tap well below the band (which starts on line one) to step down.
    // (Above the floating bottom chrome, which is showing.)
    await tester.tapAt(const Offset(195, 600));
    await _settle(tester);
    final secondLine = c.index;
    expect(secondLine, greaterThan(0), reason: 'cursor follows the guide');
    expect(_status(tester)!.page, 1);

    // Keep stepping (↓ steps the guide): it runs off the page and turns it.
    var steps = 0;
    for (; steps < 80 && _status(tester)!.page == 1; steps++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await _settle(tester);
    }
    expect(steps, greaterThan(5), reason: 'stepped line by line, not by page');
    expect(_status(tester)!.page, 2);
    expect(c.index, _status(tester)!.startToken);
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu → search jumps to the match and offers undo', (
    tester,
  ) async {
    final (_, _, tokens) = await _pumpReader(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.byTooltip(l10n.readerMenu));
    await tester.pumpAndSettle();
    expect(find.text(l10n.readerContents), findsOneWidget);
    await tester.tap(find.text(l10n.readerSearch));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'zephyr');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text(l10n.readerSearchResults(1).toUpperCase()),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('Zephyr'));
    await tester.pumpAndSettle();
    final c = _controllerOf(tester);
    expect(tokens[c.index].text, 'Zephyr');
    expect(_status(tester)!.chapterTitle, 'Chapter 3');
    expect(find.text(l10n.undo), findsOneWidget);
    await tester.tap(find.text(l10n.undo));
    await tester.pumpAndSettle();
    expect(c.index, 0);
    expect(_status(tester)!.page, 1);
  });

  testWidgets('a search can be cleared from the page and by closing it', (
    tester,
  ) async {
    await _pumpReader(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    Future<void> openSearch() async {
      await tester.tap(find.byTooltip(l10n.readerMenu));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.readerSearch));
      await tester.pumpAndSettle();
    }

    await openSearch();
    await tester.enterText(find.byType(TextField), 'zephyr');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('Zephyr'));
    await tester.pumpAndSettle();
    // The lit term shows over the page, with a way to clear it.
    expect(find.text('zephyr'), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.rs2ClearSearch));
    await tester.pumpAndSettle();
    expect(find.text('zephyr'), findsNothing);

    // A new search starts empty.
    await openSearch();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
    await tester.enterText(find.byType(TextField), 'zephyr');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.textContaining('Zephyr'));
    await tester.pumpAndSettle();

    // Reopened from the pill it keeps the term; closed without a result,
    // the search ends and the page loses its highlight.
    await tester.tap(find.text('zephyr'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'zephyr',
    );
    await tester.tap(find.byTooltip(l10n.rs2Close));
    await tester.pumpAndSettle();
    expect(find.text('zephyr'), findsNothing);
    await openSearch();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });

  testWidgets('contents lists chapters and jumps to one', (tester) async {
    await _pumpReader(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.byTooltip(l10n.readerMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.readerContents));
    await tester.pumpAndSettle();
    expect(find.byType(KaSegmented<ContentsTab>), findsOneWidget);
    expect(find.text(l10n.hlNotesTab), findsOneWidget);
    await tester.tap(find.text('Chapter 2'));
    await tester.pumpAndSettle();
    expect(_status(tester)!.chapterTitle, 'Chapter 2');
  });

  testWidgets('switching to Scroll keeps the reading position', (tester) async {
    final (container, _, _) = await _pumpReader(tester);
    await tester.tapAt(const Offset(370, 420));
    await _settle(tester);
    await tester.tapAt(const Offset(370, 420));
    await _settle(tester);
    final at = _controllerOf(tester).index;
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
    await tester.pumpAndSettle();
    expect(find.byType(NormalBookView), findsOneWidget);
    final para = ReaderContext.paragraphIndexFor(
      ReaderContext.paragraphs(_tokens()),
      at,
    );
    expect(para, greaterThan(0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pages → Scroll keeps the exact word, not its paragraph', (
    tester,
  ) async {
    final (container, _, tokens) = await _pumpReader(tester);
    final paragraphs = ReaderContext.paragraphs(tokens);
    // Turn until the page starts mid-paragraph.
    var at = 0;
    for (var i = 0; i < 8; i++) {
      await tester.tapAt(const Offset(370, 420));
      await _settle(tester);
      at = _controllerOf(tester).index;
      final p = ReaderContext.paragraphIndexFor(paragraphs, at);
      if (paragraphs[p].startToken != at) break;
    }
    final p = ReaderContext.paragraphIndexFor(paragraphs, at);
    expect(paragraphs[p].startToken, isNot(at), reason: 'mid-paragraph');
    final c = _controllerOf(tester);
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
    await tester.pumpAndSettle();
    expect(find.byType(NormalBookView), findsOneWidget);
    expect(c.index, at, reason: 'the reveal and its settling never track');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(c.index, at);
    // And straight back: the page that opens is the one that was left.
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide));
    await tester.pumpAndSettle();
    expect(c.index, at);
    expect(_status(tester)!.startToken, lessThanOrEqualTo(at));
    expect(_status(tester)!.endToken, greaterThan(at));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a scroll by hand still moves the cursor', (tester) async {
    final (container, _, tokens) = await _pumpReader(tester);
    final c = _controllerOf(tester);
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
    await tester.pumpAndSettle();
    final before = c.index;
    await tester.drag(find.byType(NormalBookView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(c.index, greaterThan(before));
  });

  LineGuideVeil veil(WidgetTester tester) =>
      tester.widget<LineGuideVeil>(find.byType(LineGuideVeil));

  testWidgets('the Line Guide draws the chosen style, tint and padding', (
    tester,
  ) async {
    await _pumpReader(
      tester,
      tweak: (s) => s.copyWith(
        lineGuideEnabled: true,
        lineGuideLines: 2,
        lineGuideStyle: LineGuideStyle.tint,
        lineGuideTint: LineGuideTint.green,
        lineGuidePadding: 9,
        lineGuideSoftEdges: false,
      ),
    );
    final look = veil(tester).look;
    expect(look.style, LineGuideStyle.tint);
    expect(look.tint, lineGuideTintColor(LineGuideTint.green, dark: true));
    expect(look.padding, 9);
    expect(look.feather, 0, reason: 'sharp edges');
    expect(look.lines, 2);
    expect(
      lineGuideTintColor(LineGuideTint.green, dark: true),
      isNot(lineGuideTintColor(LineGuideTint.green, dark: false)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with tap-to-move off a tap leaves the band alone', (
    tester,
  ) async {
    await _pumpReader(
      tester,
      tweak: (s) =>
          s.copyWith(lineGuideEnabled: true, lineGuideTapToMove: false),
    );
    final c = _controllerOf(tester);
    final top = veil(tester).bandTop;
    // (Above the floating bottom chrome, which is showing.)
    await tester.tapAt(const Offset(195, 600));
    await _settle(tester);
    expect(c.index, 0);
    expect(veil(tester).bandTop, top);
    // Arrow keys still move it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(tester);
    expect(veil(tester).bandTop, greaterThan(top));
  });

  for (final where in LineGuideNewPage.values) {
    testWidgets('on a page turn the band goes to ${where.name}', (
      tester,
    ) async {
      await _pumpReader(
        tester,
        tweak: (s) => s.copyWith(
          lineGuideEnabled: true,
          lineGuideLines: 1,
          lineGuideNewPage: where,
        ),
      );
      final first = veil(tester).bandTop;
      for (var i = 0; i < 4; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await _settle(tester);
      }
      final lowered = veil(tester).bandTop;
      expect(lowered, greaterThan(first));
      expect(_status(tester)!.page, 1);
      // Turn by the edge (not by the guide running off the page).
      await tester.tapAt(const Offset(380, 420));
      await _settle(tester);
      expect(_status(tester)!.page, 2);
      final after = veil(tester).bandTop;
      if (where == LineGuideNewPage.top) {
        expect(after, lessThan(lowered));
      } else {
        expect(after, closeTo(lowered, 40), reason: 'about the same line');
        expect(after, greaterThan(first + 20));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('page numbers: exact once counted, re-flowed on a font change', (
    tester,
  ) async {
    final (container, _, _) = await _pumpReader(tester);
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 3; i++) {
      await tester.tapAt(const Offset(380, 420));
      await _settle(tester);
    }
    final c = _controllerOf(tester);
    final before = _status(tester)!;
    expect(before.total!.exact, isTrue);
    expect(before.at!.exact, isTrue);
    expect(before.at!.value, before.page);
    final at = c.index;
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(bookFontSize: s.bookFontSize + 8));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    final after = _status(tester)!;
    expect(after.total!.value, greaterThan(before.total!.value));
    expect(after.total!.exact, isTrue);
    expect(after.startToken, lessThanOrEqualTo(at));
    expect(after.endToken, greaterThan(at), reason: 'the word stays on screen');
    expect(find.textContaining('of ${after.total!.value}'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scroll mode estimates the page and shows a percentage', (
    tester,
  ) async {
    final (container, _, _) = await _pumpReader(tester);
    await tester.tapAt(const Offset(380, 420));
    await _settle(tester);
    final paged = _status(tester)!;
    container
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll));
    await tester.pumpAndSettle();
    final status = tester
        .widget<NormalBookView>(find.byType(NormalBookView))
        .normalController!
        .status
        .value!;
    expect(status.scrolling, isTrue);
    expect(status.at!.exact, isFalse);
    // Same window, same type: the paged layout's own numbers carry over.
    expect(status.total!.value, paged.total!.value);
    expect((status.at!.value - paged.at!.value).abs(), lessThanOrEqualTo(1));
    expect(tester.takeException(), isNull);
  });

  test('search folds case and Turkish i forms without shifting offsets', () {
    expect(foldForSearch('İSTANBUL'), 'istanbul');
    expect(foldForSearch('Işık'), 'işik');
    expect(foldForSearch('İ').length, 1);
    final tokens = Tokenizer(FrequencySet(const [])).tokenize([
      RawBlock('Heading', kind: BlockKind.heading),
      RawBlock('Gezi İstanbul ve Işıklar şehri.'),
    ]);
    final paragraphs = ReaderContext.paragraphs(tokens);
    final hits = searchBook(paragraphs, buildChapters(paragraphs), 'istanbul');
    expect(hits, hasLength(1));
    expect(tokens[hits.single.token].text, 'İstanbul');
    expect(
      hits.single.snippet.substring(
        hits.single.matchStart,
        hits.single.matchStart + hits.single.matchLength,
      ),
      'İstanbul',
    );
    expect(
      searchBook(paragraphs, buildChapters(paragraphs), 'ışık'),
      hasLength(1),
    );
    expect(searchBook(paragraphs, buildChapters(paragraphs), 'x'), isEmpty);
  });

  test('menu actions object is inert until shown', () {
    // Guards the public API the reader composes the menu from.
    final a = ReaderMenuActions(
      onContents: () {},
      onSearch: () {},
      onAppearance: () {},
    );
    expect(a.onToggleLineGuide, isNull);
  });

  testWidgets('the real reader opens, closes and opens again from the dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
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
        .update((s) => s.copyWith(readingMode: ReaderMode.normal));
    await container
        .read(libraryRepositoryProvider)
        .insertBook(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Paged Book',
            format: 'txt',
            tokenCount: tokens.length,
            sentenceCount: 1,
            paragraphCount: 27,
            importedAt: DateTime(2026),
          ),
        );
    final book = (await container
        .read(libraryRepositoryProvider)
        .getBook('b1'))!;
    var libraryTaps = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          navigatorObservers: [ReaderDock.instance.rootObserver],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.obsidian),
          builder: (context, child) => ReaderDockHost(child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  const SizedBox(height: 100),
                  TextButton(
                    onPressed: () => openReader(context, book),
                    child: const Text('open book'),
                  ),
                  TextButton(
                    onPressed: () => libraryTaps++,
                    child: const Text('library'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    for (var round = 1; round <= 3; round++) {
      await tester.tap(find.text('open book'));
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        find.byType(ReaderScreen),
        findsOneWidget,
        reason: 'round $round open',
      );
      expect(tester.takeException(), isNull, reason: 'round $round open');
      // Bring the chrome up if it's hidden, then close with the reader's X.
      if (find.byTooltip(l10n.rc2CloseBook).hitTestable().evaluate().isEmpty) {
        await tester.tapAt(const Offset(195, 422));
        await _settle(tester);
      }
      await tester.tap(find.byTooltip(l10n.rc2CloseBook).hitTestable());
      await _settle(tester);
      await tester.pump(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull, reason: 'round $round close');
      expect(
        find.byType(ReaderScreen),
        findsNothing,
        reason: 'round $round closed',
      );
      await tester.tap(find.text('library'));
      await tester.pump();
      expect(
        libraryTaps,
        round,
        reason: 'round $round: the app still responds',
      );
    }
  });
  testWidgets(
    'in Listen the real reader minimizes and comes back from the dock',
    (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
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
          .update((s) => s.copyWith(readingMode: ReaderMode.audio));
      await container
          .read(libraryRepositoryProvider)
          .insertBook(
            BooksCompanion.insert(
              id: 'b1',
              title: 'Paged Book',
              format: 'txt',
              tokenCount: tokens.length,
              sentenceCount: 1,
              paragraphCount: 27,
              importedAt: DateTime(2026),
            ),
          );
      final book = (await container
          .read(libraryRepositoryProvider)
          .getBook('b1'))!;
      var libraryTaps = 0;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: rootNavigatorKey,
            navigatorObservers: [ReaderDock.instance.rootObserver],
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.obsidian),
            builder: (context, child) => ReaderDockHost(child: child!),
            home: Scaffold(
              body: Builder(
                builder: (context) => Column(
                  children: [
                    const SizedBox(height: 100),
                    TextButton(
                      onPressed: () => openReader(context, book),
                      child: const Text('open book'),
                    ),
                    TextButton(
                      onPressed: () => libraryTaps++,
                      child: const Text('library'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      for (var round = 1; round <= 3; round++) {
        await tester.tap(find.text('open book'));
        await _settle(tester);
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.byType(ReaderScreen).hitTestable(),
          findsOneWidget,
          reason: 'round $round open',
        );
        expect(tester.takeException(), isNull, reason: 'round $round open');
        // Bring the chrome up if it's hidden, then close with the reader's X.
        if (find
            .byTooltip(l10n.uxMinimizePlayer)
            .hitTestable()
            .evaluate()
            .isEmpty) {
          await tester.tapAt(const Offset(195, 422));
          await _settle(tester);
        }
        await tester.tap(find.byTooltip(l10n.uxMinimizePlayer).hitTestable());
        await _settle(tester);
        await tester.pump(const Duration(milliseconds: 800));
        expect(tester.takeException(), isNull, reason: 'round $round close');
        expect(
          find.byType(ReaderScreen).hitTestable(),
          findsNothing,
          reason: 'round $round minimized',
        );
        await tester.tap(find.text('library'));
        await tester.pump();
        expect(
          libraryTaps,
          round,
          reason: 'round $round: the app still responds',
        );
      }
    },
  );
}
