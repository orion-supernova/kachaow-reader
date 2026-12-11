// Accessibility checks for the app's key screens: Flutter's guideline
// testers (tap targets, labels, text contrast) in every identity, large
// text without overflow, and the reader's screen-reader semantics. What is
// covered and what remains: docs/accessibility.md.
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_a11y.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/book_detail_screen.dart';
import 'package:kachaow_reader/features/onboarding/goal_reminders.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_flow.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_state.dart';
import 'package:kachaow_reader/features/pro/paywall_screen.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/features/reader/a11y/reader_a11y.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/stats/stats_screen.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_purchases.dart';
import 'helpers/reader_harness.dart';

Future<void> _frames(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps [home] on a 390×844 phone in identity [theme] at [textScale],
/// over an in-memory library holding one half-read book.
Future<void> _pumpScreen(
  WidgetTester tester,
  Widget home, {
  KaThemeId theme = KaThemeId.obsidian,
  double textScale = 1,
  bool screenReader = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      purchasesGatewayProvider.overrideWithValue(FakePurchasesGateway()),
      goalReminderSchedulerProvider.overrideWithValue(FakeReminderScheduler()),
    ],
  );
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Half-read Book',
          author: const Value('Some Author'),
          format: 'epub',
          tokenCount: 1001,
          sentenceCount: 40,
          paragraphCount: 10,
          importedAt: DateTime(2026),
          currentToken: const Value(420),
          lastOpenedAt: Value(DateTime(2026, 3, 2)),
        ),
      );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.forId(theme)),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            accessibleNavigation: screenReader,
          ),
          child: AppIconScope(
            icons: AppIconSet(AppIconStyle.phosphor),
            child: child!,
          ),
        ),
        home: home,
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await _frames(tester);
}

/// The screens the guideline testers walk. The paywall is left to its own
/// test below: its link row scales to fit one line, which the square test
/// font makes artificially tiny.
final _screens = <String, Widget Function()>{
  'library': () => const HomeShell(),
  'settings': () => const SettingsScreen(),
  'stats': () => const StatsScreen(),
  'book details': () => const BookDetailScreen(bookId: 'b1'),
  // The first run is welcome, read, listen, Ka-Chaow, first book and the
  // paywall; Guided runs in the tour, rhythm and reminder in "Make it
  // yours".
  for (final (mode, step) in [
    (OnboardingMode.firstRun, OnboardingStep.welcome),
    (OnboardingMode.firstRun, OnboardingStep.kaChaow),
    (OnboardingMode.tour, OnboardingStep.guided),
    (OnboardingMode.personalise, OnboardingStep.rhythm),
    (OnboardingMode.personalise, OnboardingStep.reminder),
  ])
    'onboarding ${step.name}': () => OnboardingFlow(
      mode: mode,
      initialStep: step,
      onFinished: (_) {},
    ),
};

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('accent fill', () {
    for (final id in KaThemeId.values) {
      test('white text on the ${id.name} accent fill meets AA', () {
        final fill = KaTheme.forId(id).accentFill;
        final ratio = 1.05 / (fill.computeLuminance() + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      });
    }
  });

  group('guidelines', () {
    for (final theme in KaThemeId.values) {
      for (final screen in _screens.entries) {
        testWidgets('${screen.key} (${theme.name})', (tester) async {
          final handle = tester.ensureSemantics();
          await _pumpScreen(tester, screen.value(), theme: theme);
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        });
      }
    }

    testWidgets('iOS targets are 44pt (library, settings, onboarding)', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final handle = tester.ensureSemantics();
      for (final key in ['library', 'settings', 'onboarding rhythm']) {
        await _pumpScreen(tester, _screens[key]!());
        await expectLater(
          tester,
          meetsGuideline(iOSTapTargetGuideline),
          reason: key,
        );
      }
      handle.dispose();
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('paywall: labelled targets, AA text, no doubled labels', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpScreen(tester, PaywallView(onClose: (_) {}), textScale: 1.3);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      // A button's text is read once, not "Restore purchases, Restore
      // purchases".
      expect(find.bySemanticsLabel('Restore purchases'), findsOneWidget);
      handle.dispose();
    });
  });

  group('large text', () {
    for (final scale in [1.3, 2.0]) {
      for (final screen in _screens.entries) {
        testWidgets('${screen.key} at ×$scale lays out without overflow', (
          tester,
        ) async {
          await _pumpScreen(tester, screen.value(), textScale: scale);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('library semantics', () {
    testWidgets('tabs and book cards can be activated by a screen reader', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpScreen(tester, const HomeShell());
      expect(
        tester.getSemantics(find.bySemanticsLabel('Stats')),
        matchesSemantics(
          label: 'Stats',
          isButton: true,
          hasSelectedState: true,
          hasTapAction: true,
        ),
      );
      final card = find.bySemanticsLabel(RegExp('Half-read Book'));
      expect(card, findsWidgets);
      final data = tester.getSemantics(card.first).getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });
  });

  group('reader semantics', () {
    testWidgets('pages turn by named actions and read their words', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpHarnessReader(
        tester,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          pageTurnStyle: PageTurnStyle.slide,
        ),
      );
      await settleFrames(tester);
      final page = find.bySemanticsLabel(RegExp(r'^Chapter 1'));
      expect(page, findsOneWidget);
      final node = tester.getSemantics(page);
      final data = node.getSemanticsData();
      final names = [
        for (final id in data.customSemanticsActionIds ?? const <int>[])
          CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(names, containsAll(['Next page', 'Previous page']));
      // Activation shows the controls; it never turns the page back.
      expect(data.hasAction(SemanticsAction.tap), isTrue);

      final first = data.label;
      final next = (data.customSemanticsActionIds ?? const <int>[]).firstWhere(
        (id) => CustomSemanticsAction.getAction(id)!.label == 'Next page',
      );
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        next,
      );
      await settleFrames(tester, 20);
      final after = tester
          .getSemantics(find.bySemanticsLabel(RegExp('.')).first)
          .owner!
          .rootSemanticsNode!;
      var turned = false;
      after.visitChildren((_) => true);
      void walk(SemanticsNode n) {
        final l = n.getSemanticsData().label;
        if (l.length > 200 && l != first) turned = true;
        n.visitChildren((c) {
          walk(c);
          return true;
        });
      }

      walk(after);
      expect(turned, isTrue, reason: 'the page label changes after a turn');
      handle.dispose();
    });

    testWidgets('the title line is its own heading', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpHarnessReader(
        tester,
        tweak: (s) => s.copyWith(readingMode: ReaderMode.audio),
      );
      await settleFrames(tester);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Harness Book, Chapter 1')),
        matchesSemantics(label: 'Harness Book, Chapter 1', isHeader: true),
      );
      handle.dispose();
    });

    testWidgets('the paused flash stage reads its sentence and steps it', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final container = await pumpHarnessReader(
        tester,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.word,
        ),
      );
      await settleFrames(tester);
      final tokens = harnessTokens();
      final first = sentenceTextAt(tokens, 0);
      final stage = find.bySemanticsLabel(first);
      expect(stage, findsOneWidget);
      final node = tester.getSemantics(stage);
      final data = node.getSemanticsData();
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      final ids = data.customSemanticsActionIds ?? const <int>[];
      final labels = [
        for (final id in ids) CustomSemanticsAction.getAction(id)!.label,
      ];
      expect(
        labels,
        containsAll(['Previous sentence', 'Next sentence', 'Open Book view']),
      );
      final nextId = ids.firstWhere(
        (id) => CustomSemanticsAction.getAction(id)!.label == 'Next sentence',
      );
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.customAction,
        nextId,
      );
      await settleFrames(tester);
      // The same element now reads the next sentence.
      final after = node.getSemanticsData().label;
      expect(after, isNot(first));
      expect(after, isNotEmpty);
      expect(
        tokens.map((t) => t.text).join(' '),
        contains(after.split(' ').first),
      );
      expect(container.read(settingsProvider).readingMode, ReaderMode.kaChaow);
      handle.dispose();
    });

    testWidgets('with a screen reader, Ka-Chaow offers Listen', (tester) async {
      final container = await pumpHarnessReader(
        tester,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.word,
        ),
      );
      // The harness has no screen reader: the notice stays away.
      expect(find.byType(RsvpScreenReaderNotice), findsNothing);

      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await settleFrames(tester);
      expect(find.byType(RsvpScreenReaderNotice), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('rsvp-notice-listen')));
      await settleFrames(tester);
      expect(container.read(settingsProvider).readingMode, ReaderMode.audio);
    });
  });

  test('the minimum target follows the platform', () {
    expect(KaA11y.appleTarget, 44);
    expect(KaA11y.materialTarget, 48);
  });
}
