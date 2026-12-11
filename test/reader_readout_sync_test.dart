import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/settings_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/page_readout.dart';
import 'package:kachaow_reader/features/reader/paged/page_painter.dart';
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

/// The page readout (pages / time left / percent) is one app-wide setting:
/// the page's own footer while the chrome is away (full screen, reading)
/// and the bottom bar both read and cycle it, and it survives reopening.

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
      RawBlock([for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')),
  ],
]);

final _l10n = lookupAppLocalizations(const Locale('en'));

class _Harness {
  _Harness(this.prefs, this.db, this.tokens);
  final SharedPreferences prefs;
  final AppDatabase db;
  final List<Token> tokens;
  late ProviderContainer container;

  /// Opens (or re-opens, with a fresh provider graph over the same stored
  /// settings) the book in Read mode.
  Future<void> open(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
      ],
    );
    addTearDown(container.dispose);
    final book = (await container
        .read(libraryRepositoryProvider)
        .getBook('b1'))!;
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
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<_Harness> _setUp(WidgetTester tester, {bool scroll = false}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'app_settings': const AppSettings()
        .copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: scroll ? PageTurnStyle.scroll : PageTurnStyle.slide,
        )
        .encode(),
  });
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final tokens = _tokens();
  final h = _Harness(prefs, db, tokens);
  final setup = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  await setup
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Readout Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 1,
          paragraphCount: 27,
          importedAt: DateTime(2026),
        ),
      );
  setup.dispose();
  await h.open(tester);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  return h;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// The resting page's painter (the newest, should a crossfade be running).
BookPagesPainter _pagePainter(WidgetTester tester) => tester
    .widgetList<CustomPaint>(
      find.descendant(
        of: find.byType(PagedBookView),
        matching: find.byType(CustomPaint),
      ),
    )
    .map((c) => c.painter)
    .whereType<BookPagesPainter>()
    .last;

String? _footerLeft(WidgetTester tester) =>
    _pagePainter(tester).pages.first.furniture.footerLeft;

/// Where the footer's left text sits on screen.
Offset _footerLeftSpot(WidgetTester tester) {
  final frame = _pagePainter(tester).frame;
  final origin = tester.getTopLeft(find.byType(PagedBookView));
  return origin + Offset(frame.content.left + 12, frame.footerBaseline);
}

PageReadout _stored(_Harness h) =>
    SettingsRepository(h.prefs).load().pageReadout;

void main() {
  testWidgets('a tap on the full-screen footer cycles the shared readout, '
      'the bottom bar follows, and it survives reopening', (tester) async {
    final h = await _setUp(tester);
    // Turn a page: the chrome tucks away, leaving the page and its footer.
    await tester.tapAt(const Offset(380, 420));
    await _settle(tester);
    final page = h.container.read(settingsProvider).pageReadout;
    expect(page, PageReadout.pages);
    expect(_footerLeft(tester), contains('of'));
    final status = tester
        .widget<PagedBookView>(find.byType(PagedBookView))
        .normalController!
        .status;
    final pageBefore = status.value!.page;

    // Footer (bottom-left, inside the page-back third) → time left; the
    // page does not turn back.
    await tester.tapAt(_footerLeftSpot(tester));
    await _settle(tester);
    expect(h.container.read(settingsProvider).pageReadout, PageReadout.time);
    expect(_stored(h), PageReadout.time);
    expect(status.value!.page, pageBefore, reason: 'no page turn');
    expect(_footerLeft(tester), contains('left in chapter'));

    // The chrome's bottom bar reads the same setting.
    await tester.tapAt(const Offset(195, 420));
    await _settle(tester);
    final bar = tester.widget<PageReadoutText>(find.byType(PageReadoutText));
    expect(bar.lines.primary, contains('left in chapter'));

    // Cycling from the bar updates the page footer too.
    await tester.tap(find.byType(PageReadoutText));
    await _settle(tester);
    expect(h.container.read(settingsProvider).pageReadout, PageReadout.percent);
    expect(_footerLeft(tester), endsWith('%'));

    // Reopen the book on a fresh provider graph: the choice is still there.
    await tester.pumpWidget(const SizedBox());
    await h.open(tester);
    expect(h.container.read(settingsProvider).pageReadout, PageReadout.percent);
    expect(_footerLeft(tester), endsWith('%'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scroll layout shows the readout in its footer when the '
      'chrome is away, and a tap cycles the same setting', (tester) async {
    final h = await _setUp(tester, scroll: true);
    expect(find.byType(NormalBookView), findsOneWidget);
    // Chrome up: the footer readout is hidden and takes no touch.
    final footer = find.byWidgetPredicate(
      (w) => w.runtimeType.toString() == '_ScrollFooterReadout',
    );
    expect(footer, findsOneWidget);
    // Hide the chrome with a tap on the page.
    await tester.tapAt(const Offset(195, 420));
    await _settle(tester);
    final pressable = find.descendant(
      of: footer,
      matching: find.byType(KaPressable),
    );
    expect(tester.getSize(pressable).height, greaterThanOrEqualTo(44));
    await tester.tap(pressable);
    await _settle(tester);
    expect(h.container.read(settingsProvider).pageReadout, PageReadout.time);
    expect(_stored(h), PageReadout.time);
    expect(
      find.descendant(of: footer, matching: find.textContaining('left in')),
      findsOneWidget,
    );
    expect(_l10n.lg3ReadoutTap, isNotEmpty);
    expect(tester.takeException(), isNull);
  });
}
