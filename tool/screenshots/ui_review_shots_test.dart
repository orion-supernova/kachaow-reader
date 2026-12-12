// UI review harness for the design system: Home (library), search, the
// mini-player over the tabs, book detail, stats, the paywall (Pro alone,
// Pro and Ultra), the first-run onboarding and the reader (Read, Speed,
// Listen, the mode picker, chrome away), on a phone, in Obsidian (dark) and
// Atelier (light), with the real fonts. Stress states too: an iPhone SE
// width (320pt) and 200% text.
//
//   flutter test tool/screenshots/ui_review_shots_test.dart
//
// Output lands in docs/ui-review/<theme>_<surface>.png (the default app
// style), and docs/ui-review/styles/<style>_<theme>_<surface>.png for every
// implemented app style.
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/styles/styles.dart';
import 'package:kachaow_reader/core/ui/ka_gallery.dart';
import 'package:kachaow_reader/core/ui/ka_style_preview.dart';
import 'package:kachaow_reader/features/library/cover_art.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/library/book_detail_screen.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/stats/stats_screen.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/features/onboarding/goal_reminders.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_flow.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_state.dart';
import 'package:kachaow_reader/features/player/reader_dock.dart';
import 'package:kachaow_reader/features/pro/paywall_screen.dart';
import 'package:kachaow_reader/features/pro/paywall_tiers.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/helpers/fake_purchases.dart';

Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest) {
    final loader = FontLoader(entry['family'] as String);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
  final mi = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (mi.existsSync()) {
    final l = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(mi.readAsBytesSync())));
    await l.load();
  }
}

final _shotKey = GlobalKey();

Future<void> _snap(
  WidgetTester tester,
  String name, {
  String dir = 'docs/ui-review',
}) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$dir/$name.png')..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 14]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _books = [
  ('The Left Hand of Darkness', 'Ursula K. Le Guin', 'epub', 0.42, 9),
  ('Meditations', 'Marcus Aurelius', 'pdf', 0.08, 3),
  ('A Wizard of Earthsea', 'Ursula K. Le Guin', 'epub', 1.0, 0),
  ('Thinking, Fast and Slow', 'Daniel Kahneman', 'epub', 0.0, 0),
  ('Notes on Design', '', 'md', 0.63, 5),
  ('The Name of the Rose', 'Umberto Eco', 'mobi', 0.0, 0),
  ('Middlemarch', 'George Eliot', 'epub', 0.21, 2),
  ('Invisible Cities', 'Italo Calvino', 'pdf', 0.0, 0),
  ('The Overstory', 'Richard Powers', 'epub', 0.0, 0),
];

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  required KaThemeId theme,
  required Widget Function() home,
  KaStyle style = KaStyle.lamplit,
  FakePurchasesGateway? gateway,
  bool books = true,
  bool sessions = false,
  Size size = const Size(390, 844),
  FakeViewPadding padding = const FakeViewPadding(top: 59, bottom: 34),
  double textScale = 1,
  TokenCacheStore? tokens,
  AppSettings Function(AppSettings)? tweak,
  Future<void> Function(ProviderContainer c)? beforePump,
}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      purchasesGatewayProvider.overrideWithValue(
        gateway ?? FakePurchasesGateway(),
      ),
      goalReminderSchedulerProvider.overrideWithValue(FakeReminderScheduler()),
      // Home reads the passage where each book was left off from here.
      tokenCacheStoreProvider.overrideWithValue(
        tokens ?? _MemoryTokenCache(_libraryTokens()),
      ),
    ],
  );
  container.read(settingsProvider.notifier).update((s) {
    final base = s.copyWith(
      themeId: theme,
      appStyle: style,
      readingMode: ReaderMode.audio,
    );
    return tweak == null ? base : tweak(base);
  });
  if (sessions) await _seedSessions(db);
  if (books) {
    final repo = container.read(libraryRepositoryProvider);
    for (final (i, (t, a, f, p, opened)) in _books.indexed) {
      const n = 60000;
      await repo.insertBook(
        BooksCompanion.insert(
          id: 'b$i',
          title: t,
          author: Value(a),
          format: f,
          tokenCount: n,
          sentenceCount: 4000,
          paragraphCount: 900,
          importedAt: DateTime(2026, 1, i + 1),
          currentToken: Value((n * p).round().clamp(0, n - 1)),
          lastOpenedAt: opened > 0
              ? Value(DateTime(2026, 3, opened))
              : const Value(null),
          language: const Value('en'),
        ),
      );
    }
  }
  if (beforePump != null) await beforePump(container);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(
            KaTheme.resolve(theme, container.read(settingsProvider).appStyle),
          ),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(container.read(settingsProvider).iconStyle),
            child: child!,
          ),
          home: home(),
        ),
      ),
    ),
  );
  addTearDown(() async {
    ReaderDock.instance.debugShowMinimized(null);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await _settle(tester);
  return container;
}

/// A week of reading ending today, today past a 20-minute goal.
Future<void> _seedSessions(AppDatabase db) async {
  final stats = StatsRepository(db);
  final now = DateTime.now();
  const minutes = [18, 9, 26, 31, 0, 24, 22];
  for (var i = 0; i < minutes.length; i++) {
    if (minutes[i] == 0) continue;
    final d = DateTime(now.year, now.month, now.day - (6 - i), 9);
    final id = await stats.startSession(bookId: 'b0', startedAt: d);
    await stats.updateSession(id, seconds: minutes[i] * 60, words: 5200);
  }
}

class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

const _prose =
    'It was a bright cold day in April, and the clocks were striking '
    'thirteen. The hallway smelt of boiled cabbage and old rag mats. At one '
    'end of it a coloured poster, too large for indoor display, had been '
    'tacked to the wall. It depicted simply an enormous face, more than a '
    'metre wide: the face of a man of about forty-five, with a heavy black '
    'moustache and ruggedly handsome features.';

List<Token> _readerTokens() =>
    Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
      for (final t in const [
        'The Coming of Winter',
        'Orgoreyn',
        'On the Ice',
      ]) ...[
        RawBlock(t, kind: BlockKind.heading),
        for (var p = 0; p < 10; p++) RawBlock(_prose),
      ],
    ]);

List<Token>? _libraryTokensCache;

/// A long book's worth of prose (≥ 60,000 tokens), so every seeded book's
/// position lands mid-text.
List<Token> _libraryTokens() => _libraryTokensCache ??= Tokenizer(
  FrequencySet(const ['the', 'a']),
).tokenize([for (var p = 0; p < 900; p++) RawBlock(_prose)]);

/// Boots the reader on a 42%-read book in [mode].
Future<void> _openReader(
  WidgetTester tester, {
  required KaThemeId theme,
  required AppSettings Function(AppSettings) tweak,
  KaStyle style = KaStyle.lamplit,
}) async {
  final tokens = _readerTokens();
  late Book book;
  await _boot(
    tester,
    theme: theme,
    style: style,
    books: false,
    tokens: _MemoryTokenCache(tokens),
    tweak: tweak,
    home: () => ReaderScreen(book: book),
    beforePump: (c) async {
      final repo = c.read(libraryRepositoryProvider);
      await repo.insertBook(
        BooksCompanion.insert(
          id: 'r0',
          title: 'The Left Hand of Darkness',
          author: const Value('Ursula K. Le Guin'),
          format: 'epub',
          tokenCount: tokens.length,
          sentenceCount: 40,
          paragraphCount: 33,
          importedAt: DateTime(2026),
          currentToken: Value((tokens.length * 0.42).round()),
        ),
      );
      book = (await repo.getBook('r0'))!;
    },
  );
}

Future<void> _reset(WidgetTester tester) async {
  ReaderDock.instance.debugShowMinimized(null);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(_loadFonts);

  // Every implemented app style, in both a light and a dark theme: home,
  // the library below it, the reader, a sheet, and Display settings with
  // the style picker. Output: docs/ui-review/styles/<style>_<theme>_*.png.
  for (final style in KaStyles.available) {
    for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
      final t = theme == KaThemeId.obsidian ? 'dark' : 'light';
      final n = '${style.name}_$t';
      const dir = 'docs/ui-review/styles';

      testWidgets('style $n', (tester) async {
        await _boot(
          tester,
          theme: theme,
          style: style,
          home: () => const HomeShell(),
          tweak: (s) => s.copyWith(readingMode: ReaderMode.normal),
        );
        await _snap(tester, '${n}_1_home', dir: dir);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -560));
        await _settle(tester);
        await _snap(tester, '${n}_2_library', dir: dir);
        await _reset(tester);

        await _openReader(
          tester,
          theme: theme,
          style: style,
          tweak: (s) => s.copyWith(
            readingMode: ReaderMode.normal,
            pageTurnStyle: PageTurnStyle.curl,
          ),
        );
        await _snap(tester, '${n}_3_reader', dir: dir);
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await tester.tap(find.byTooltip(l10n.readerContents).first);
        await _settle(tester, 8);
        await _snap(tester, '${n}_4_sheet', dir: dir);
        await _reset(tester);

        await _boot(
          tester,
          theme: theme,
          style: style,
          books: false,
          home: () =>
              const SettingsCategoryScreen(category: SettingsCategory.display),
        );
        await _snap(tester, '${n}_5_display_settings', dir: dir);
        // The picker's row scrolled to its end: the styles past the first
        // two and a bit.
        await tester.drag(
          find
              .ancestor(
                of: find.byType(KaStylePreview).first,
                matching: find.byType(SingleChildScrollView),
              )
              .first,
          const Offset(-1200, 0),
        );
        await _settle(tester);
        await _snap(tester, '${n}_5b_style_picker_end', dir: dir);
        await _reset(tester);

        await _boot(
          tester,
          theme: theme,
          style: style,
          books: false,
          home: () => const KaGallery(),
        );
        for (var i = 1; i <= 6; i++) {
          if (i > 1) {
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -700),
            );
            await _settle(tester, 6);
          }
          await _snap(tester, '${n}_6_gallery_$i', dir: dir);
        }
      });
    }
  }

  for (final theme in [KaThemeId.obsidian, KaThemeId.atelier]) {
    final t = theme == KaThemeId.obsidian ? 'dark' : 'light';

    testWidgets('$t home', (tester) async {
      await _boot(
        tester,
        theme: theme,
        home: () => const HomeShell(),
        tweak: (s) => s.copyWith(readingMode: ReaderMode.normal),
      );
      await _snap(tester, '${t}_01_home');

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -560));
      await _settle(tester);
      await _snap(tester, '${t}_02_home_shelves');

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -700));
      await _settle(tester);
      await _snap(tester, '${t}_03_library_grid');
    });

    testWidgets('$t search', (tester) async {
      await _boot(tester, theme: theme, home: () => const HomeShell());
      await tester.enterText(find.byType(TextField), 'le guin');
      await _settle(tester);
      await _snap(tester, '${t}_04_search');
      await tester.enterText(find.byType(TextField), 'dostoevsky');
      await _settle(tester);
      await _snap(tester, '${t}_05_search_empty');
    });

    testWidgets('$t mini-player', (tester) async {
      final c = await _boot(
        tester,
        theme: theme,
        home: () => const HomeShell(),
      );
      final book = await tester.runAsync(
        () => c.read(libraryRepositoryProvider).getBook('b0'),
      );
      ReaderDock.instance.debugShowMinimized(book);
      await _settle(tester);
      await _snap(tester, '${t}_06_mini_player');
    });

    testWidgets('$t empty library', (tester) async {
      await _boot(
        tester,
        theme: theme,
        books: false,
        home: () => const HomeShell(),
      );
      await _snap(tester, '${t}_07_empty');
    });

    testWidgets('$t paywall', (tester) async {
      var c = await _boot(
        tester,
        theme: theme,
        books: false,
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_10_paywall_pro_only');
      await _reset(tester);

      c = await _boot(
        tester,
        theme: theme,
        books: false,
        gateway: FakePurchasesGateway(
          plans: FakePurchasesGateway.samplePlansWithUltra(),
        ),
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -380));
      await _settle(tester, 6);
      await _snap(tester, '${t}_11_paywall_tiers_pro');
      await tester.tap(find.byKey(const ValueKey('tier-ultra')));
      await _settle(tester, 6);
      await _snap(tester, '${t}_12_paywall_tiers_ultra');
      await tester.dragUntilVisible(
        find.byType(PaywallCompareTable),
        find.byType(CustomScrollView),
        const Offset(0, -300),
      );
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
      await _settle(tester, 6);
      await _snap(tester, '${t}_13_paywall_compare');
      await _reset(tester);

      c = await _boot(
        tester,
        theme: theme,
        books: false,
        gateway: FakePurchasesGateway(
          plans: FakePurchasesGateway.samplePlansWithUltra(),
        ),
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_14_paywall_top');
    });

    testWidgets('$t book detail', (tester) async {
      await _boot(
        tester,
        theme: theme,
        home: () => const BookDetailScreen(bookId: 'b0'),
      );
      await _snap(tester, '${t}_08_book_detail');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -420));
      await _settle(tester);
      await _snap(tester, '${t}_09_book_detail_scrolled');
    });

    testWidgets('$t stats', (tester) async {
      await _boot(
        tester,
        theme: theme,
        sessions: true,
        home: () => const StatsScreen(),
      );
      await _settle(tester, 10);
      await _snap(tester, '${t}_15_stats');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -520));
      await _settle(tester);
      await _snap(tester, '${t}_16_stats_scrolled');
    });

    testWidgets('$t small phone', (tester) async {
      await _boot(
        tester,
        theme: theme,
        size: const Size(320, 568),
        padding: const FakeViewPadding(top: 20),
        home: () => const HomeShell(),
      );
      await _snap(tester, '${t}_17_home_se');
    });

    testWidgets('$t large text', (tester) async {
      await _boot(
        tester,
        theme: theme,
        textScale: 2,
        home: () => const HomeShell(),
      );
      await _snap(tester, '${t}_18_home_text200');
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
      await _settle(tester);
      await _snap(tester, '${t}_19_home_text200_grid');
    });

    AppSettings Function(AppSettings) mode(
      ReaderMode m, {
      KaChaowStyle style = KaChaowStyle.word,
    }) =>
        (s) => s.copyWith(
          readingMode: m,
          kaChaowStyle: style,
          pageTurnStyle: PageTurnStyle.curl,
        );

    testWidgets('$t reader read', (tester) async {
      await _openReader(tester, theme: theme, tweak: mode(ReaderMode.normal));
      await _snap(tester, '${t}_30_reader_read');
      await tester.tapAt(const Offset(195, 430));
      await _settle(tester, 6);
      await _snap(tester, '${t}_34_reader_read_bare');
    });

    testWidgets('$t reader contents sheet', (tester) async {
      await _openReader(tester, theme: theme, tweak: mode(ReaderMode.normal));
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.readerContents).first);
      await _settle(tester, 8);
      await _snap(tester, '${t}_37_sheet_contents');
    });

    testWidgets('$t book opening', (tester) async {
      await _boot(tester, theme: theme, home: () => const HomeShell());
      // Tap the cover in the "You left off here" spread, then catch the
      // book mid-opening and once it has opened into the reader.
      await tester.tap(find.byType(BookCoverArt).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _snap(tester, '${t}_38_book_opening');
      await tester.pump(const Duration(milliseconds: 200));
      await _snap(tester, '${t}_39_book_opening_late');
      await _settle(tester);
    });

    testWidgets('$t display settings', (tester) async {
      await _boot(
        tester,
        theme: theme,
        books: false,
        home: () =>
            const SettingsCategoryScreen(category: SettingsCategory.display),
      );
      await _snap(tester, '${t}_40_display_settings');
    });

    testWidgets('$t gallery', (tester) async {
      await _boot(
        tester,
        theme: theme,
        books: false,
        home: () => const KaGallery(),
      );
      await _snap(tester, '${t}_50_gallery_1');
      for (var i = 2; i <= 8; i++) {
        await tester.drag(find.byType(ListView).first, const Offset(0, -700));
        await _settle(tester, 6);
        await _snap(tester, '${t}_50_gallery_$i');
      }
    });

    testWidgets('$t reader listen', (tester) async {
      await _openReader(tester, theme: theme, tweak: mode(ReaderMode.audio));
      await _snap(tester, '${t}_31_reader_listen');
    });

    testWidgets('$t reader speed', (tester) async {
      await _openReader(tester, theme: theme, tweak: mode(ReaderMode.kaChaow));
      await _snap(tester, '${t}_32_reader_speed');
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
      await _settle(tester, 6);
      await _snap(tester, '${t}_33_reader_mode_picker');
    });

    testWidgets('$t reader speed playing', (tester) async {
      await _openReader(
        tester,
        theme: theme,
        tweak: (s) => mode(ReaderMode.kaChaow)(
          s,
        ).copyWith(fullscreenHintSeen: true, focusModeOnPlay: true),
      );
      await tester.tapAt(const Offset(195, 430));
      for (var i = 0; i < 14; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await _snap(tester, '${t}_35_reader_speed_playing');
    });

    testWidgets('$t reader sentence', (tester) async {
      await _openReader(
        tester,
        theme: theme,
        tweak: mode(ReaderMode.kaChaow, style: KaChaowStyle.sentence),
      );
      await _snap(tester, '${t}_36_reader_sentence');
    });

    testWidgets('$t onboarding', (tester) async {
      for (final (i, step) in stepsFor(OnboardingMode.firstRun).indexed) {
        if (step == OnboardingStep.paywall) continue;
        await _boot(
          tester,
          theme: theme,
          books: false,
          home: () => OnboardingFlow(
            mode: OnboardingMode.firstRun,
            initialStep: step,
            onFinished: (_) {},
          ),
        );
        await _snap(tester, '${t}_2${i}_onboarding_${step.name}');
        await _reset(tester);
      }
    });
  }
}
