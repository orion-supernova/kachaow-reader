import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart'
    show PageStatus;
import 'package:kachaow_reader/features/reader/page_numbers.dart'
    show PageCount;
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pumps an empty screen with the providers the sheets need and returns
/// the container plus a context to open sheets from.
Future<(ProviderContainer, BuildContext)> _pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(container.dispose);
  if (tweak != null) container.read(settingsProvider.notifier).update(tweak);
  late BuildContext ctx;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  return (container, ctx);
}

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  group('Themes & Settings layout', () {
    testWidgets('Pages / Scroll sits at the top and restores the last '
        'paged turn style', (tester) async {
      final (c, ctx) = await _pump(
        tester,
        tweak: (s) => s.copyWith(pageTurnStyle: PageTurnStyle.curl),
      );
      showAppearanceSheet(ctx, readMode: true);
      await tester.pumpAndSettle();

      expect(find.byType(KaSegmented<bool>), findsOneWidget);
      expect(find.text(l10n.rs2Pages), findsOneWidget);
      expect(find.text(l10n.rs2Scroll), findsOneWidget);
      // Scroll is a layout now, not a fourth turn style: one "Scroll".
      expect(find.text(l10n.readerPageTurnCurl), findsOneWidget);

      // Pick Fade, go to Scroll, come back: Fade again, not Curl.
      await tester.tap(find.text(l10n.readerPageTurnFade));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.fade);

      await tester.tap(find.text(l10n.rs2Scroll));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.scroll);
      expect(c.read(settingsProvider).lastPagedTurnStyle, PageTurnStyle.fade);
      // The turn styles step aside while scrolling.
      expect(find.text(l10n.readerPageTurnFade), findsNothing);
      expect(find.text(l10n.rs2ScrollHint), findsOneWidget);

      await tester.tap(find.text(l10n.rs2Pages));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.fade);
    });

    testWidgets('a style set elsewhere is remembered on the way to Scroll', (
      tester,
    ) async {
      final (c, ctx) = await _pump(
        tester,
        tweak: (s) => s.copyWith(pageTurnStyle: PageTurnStyle.slide),
      );
      showAppearanceSheet(ctx, readMode: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.rs2Scroll));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.rs2Pages));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.slide);
    });

    testWidgets('outside Read mode there is no layout or Line Guide', (
      tester,
    ) async {
      final (_, ctx) = await _pump(tester);
      showAppearanceSheet(ctx, readMode: false);
      await tester.pumpAndSettle();
      expect(find.byType(KaSegmented<bool>), findsNothing);
      expect(find.text(l10n.readerLineGuide), findsNothing);
      expect(find.text(l10n.rdAutoWarm), findsOneWidget);
    });

    testWidgets('text size steps and Customize reveals spacing', (
      tester,
    ) async {
      final (c, ctx) = await _pump(tester);
      showAppearanceSheet(ctx, readMode: true);
      await tester.pumpAndSettle();
      final before = c.read(settingsProvider).bookFontSize;
      // The turn tiles above are page-sized now: bring the Text card in
      // (it's right below them), then step.
      await tester.scrollUntilVisible(
        find.byTooltip(l10n.rs2Larger),
        120,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(l10n.rs2Larger));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).bookFontSize, before + 1);
      await tester.tap(find.byTooltip(l10n.rs2Smaller));
      await tester.tap(find.byTooltip(l10n.rs2Smaller));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).bookFontSize, before - 1);

      expect(find.text(l10n.readerLineSpacing), findsNothing);
      // Customize sits below the page themes, fonts and quick styles.
      await tester.scrollUntilVisible(
        find.text(l10n.rs2Customize),
        200,
        scrollable: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      );
      await tester.ensureVisible(find.text(l10n.rs2Customize));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.rs2Customize));
      await tester.pumpAndSettle();
      // The live sample pins at the top; the controls scroll under it.
      final sheet = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first;
      await tester.scrollUntilVisible(
        find.text(l10n.readerLineSpacing),
        120,
        scrollable: sheet,
      );
      expect(find.text(l10n.readerLineSpacing), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(l10n.readerJustify),
        120,
        scrollable: sheet,
      );
      expect(find.text(l10n.readerMargins), findsOneWidget);
      await tester.ensureVisible(find.text(l10n.readerJustify));
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.readerJustify));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).bookJustify, isTrue);
    });
  });

  testWidgets('the menu switches to Scroll in place', (tester) async {
    final (c, ctx) = await _pump(tester);
    var contents = 0;
    showReaderMenu(
      ctx,
      ReaderMenuActions(
        onContents: () => contents++,
        onSearch: () {},
        onAppearance: () {},
        onToggleLineGuide: () {},
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.rs2Scroll));
    await tester.pumpAndSettle();
    expect(c.read(settingsProvider).pageTurnStyle, PageTurnStyle.scroll);
    // Still open; then an action closes it and runs.
    await tester.tap(find.text(l10n.readerContents));
    await tester.pumpAndSettle();
    expect(contents, 1);
    expect(find.text(l10n.readerContents), findsNothing);
  });

  testWidgets('on a wide window sheets float as panels', (tester) async {
    final (_, ctx) = await _pump(tester, size: const Size(1280, 800));
    showReaderMenu(
      ctx,
      ReaderMenuActions(
        onContents: () {},
        onSearch: () {},
        onAppearance: () {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KaGrabber), findsNothing);
    final panel = tester.getRect(find.text(l10n.readerContents));
    expect(panel.left, greaterThan(800), reason: 'under the top-right tools');
    // No layout switch outside Read mode.
    expect(find.byType(KaSegmented<bool>), findsNothing);
  });

  testWidgets('contents page numbers read "~" while they are estimates', (
    tester,
  ) async {
    final (_, ctx) = await _pump(tester);
    final tokens = Tokenizer(FrequencySet(const ['the'])).tokenize([
      for (var c = 1; c <= 3; c++) ...[
        RawBlock('Part $c', kind: BlockKind.heading),
        RawBlock([for (var w = 0; w < 30; w++) 'word$c$w'].join(' ')),
      ],
    ]);
    final chapters = buildChapters(ReaderContext.paragraphs(tokens));
    // The surface's readout: an estimated total while the book is still
    // being set.
    final status = ValueNotifier<PageStatus?>(
      const PageStatus(
        chapterTitle: null,
        total: PageCount(30, exact: false),
      ),
    );
    addTearDown(status.dispose);
    showContentsSheet(
      ctx,
      bookId: 'b',
      title: 'T',
      author: 'A',
      tokens: tokens,
      chapters: chapters,
      currentToken: 0,
      onJump: (_) {},
      pageForChapter: (c) => c * 10,
      pagesChanged: status,
    );
    await tester.pumpAndSettle();
    expect(find.text('~11'), findsOneWidget);
    expect(find.text('~21'), findsOneWidget);
    expect(find.text('11'), findsNothing);

    // Pagination finished: exact numbers, no tilde.
    status.value = const PageStatus(
      chapterTitle: null,
      total: PageCount(31),
    );
    await tester.pumpAndSettle();
    expect(find.text('11'), findsOneWidget);
    expect(find.text('21'), findsOneWidget);
    expect(find.textContaining('~'), findsNothing);
  });
}
