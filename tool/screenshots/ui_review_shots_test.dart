// UI review harness for the Dec 2026 design pass: Home (library), search,
// the mini-player over the tabs, the paywall (Pro alone, Pro and Ultra),
// and the first-run onboarding, on a phone, in Obsidian (dark) and Atelier
// (light), with the real fonts.
//
//   flutter test tool/screenshots/ui_review_shots_test.dart
//
// Output lands in docs/ui-review/<theme>_<surface>.png. The reader surfaces
// come from reader_shots_test.dart (copied over by hand).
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
import 'package:kachaow_reader/data/db/app_database.dart';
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

Future<void> _snap(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('docs/ui-review/$name.png')..createSync(recursive: true);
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
  FakePurchasesGateway? gateway,
  bool books = true,
}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 59, bottom: 34);
  addTearDown(tester.view.reset);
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
    ],
  );
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(themeId: theme, readingMode: ReaderMode.audio));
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
          theme: buildThemeData(KaTheme.forId(theme)),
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

Future<void> _reset(WidgetTester tester) async {
  ReaderDock.instance.debugShowMinimized(null);
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.obsidian, KaThemeId.atelier]) {
    final t = theme == KaThemeId.obsidian ? 'dark' : 'light';

    testWidgets('$t home', (tester) async {
      await _boot(tester, theme: theme, home: () => const HomeShell());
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
