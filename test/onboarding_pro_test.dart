import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/onboarding/goal_reminders.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_flow.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_kit.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_settings.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_state.dart';
import 'package:kachaow_reader/features/onboarding/steps_personal.dart';
import 'package:kachaow_reader/features/pro/paywall_screen.dart';
import 'package:kachaow_reader/features/pro/pro_settings.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/features/pro/purchases_gateway.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_purchases.dart';

late SharedPreferences _prefs;

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget Function() home, {
  FakePurchasesGateway? gateway,
  Map<String, Object> prefs = const {},
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefs);
  _prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(_prefs),
      appDatabaseProvider.overrideWithValue(db),
      purchasesGatewayProvider.overrideWithValue(
        gateway ?? FakePurchasesGateway(),
      ),
      goalReminderSchedulerProvider.overrideWithValue(FakeReminderScheduler()),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
        builder: (context, child) => AppIconScope(
          icons: AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: home(),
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
  return container;
}

/// Demos animate forever, so settle by time instead of pumpAndSettle.
Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await _frames(tester);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('decideStartup', () {
    test('new install goes to onboarding', () {
      expect(
        decideStartup(
          completed: false,
          offerAnswered: false,
          hasBooks: false,
          hasSavedSettings: false,
        ),
        StartupRoute.onboarding,
      );
    });

    test('completed goes home', () {
      expect(
        decideStartup(
          completed: true,
          offerAnswered: false,
          hasBooks: false,
          hasSavedSettings: false,
        ),
        StartupRoute.home,
      );
    });

    test('existing users get the offer, once', () {
      expect(
        decideStartup(
          completed: false,
          offerAnswered: false,
          hasBooks: true,
          hasSavedSettings: false,
        ),
        StartupRoute.homeWithOffer,
      );
      expect(
        decideStartup(
          completed: false,
          offerAnswered: false,
          hasBooks: false,
          hasSavedSettings: true,
        ),
        StartupRoute.homeWithOffer,
      );
      expect(
        decideStartup(
          completed: false,
          offerAnswered: true,
          hasBooks: true,
          hasSavedSettings: true,
        ),
        StartupRoute.home,
      );
    });

    test('a flow left halfway resumes even with saved settings', () {
      expect(
        decideStartup(
          completed: false,
          offerAnswered: false,
          hasBooks: false,
          hasSavedSettings: true,
          inProgress: true,
        ),
        StartupRoute.onboarding,
      );
    });

    test('steps per mode', () {
      expect(stepsFor(OnboardingMode.firstRun).first, OnboardingStep.welcome);
      expect(stepsFor(OnboardingMode.firstRun).last, OnboardingStep.paywall);
      expect(
        stepsFor(OnboardingMode.tour),
        isNot(contains(OnboardingStep.paywall)),
      );
      expect(stepsFor(OnboardingMode.personalise), [
        OnboardingStep.rhythm,
        OnboardingStep.look,
        OnboardingStep.speed,
        OnboardingStep.reminder,
      ]);
    });
  });

  group('pure helpers', () {
    test('yearly savings', () {
      final plans = FakePurchasesGateway.samplePlans();
      expect(yearlySavingsPercent(plans[0], plans[1]), 50);
      expect(yearlySavingsPercent(null, plans[1]), 0);
    });

    test('wpm calibration', () {
      expect(measuredWpm(250, const Duration(minutes: 1)), 250);
      expect(measuredWpm(100, Duration.zero), 0);
      expect(suggestedKaChaowWpm(250), 300);
      expect(suggestedKaChaowWpm(50), 150);
      expect(suggestedKaChaowWpm(2000), 700);
    });
  });

  group('onboarding flow', () {
    testWidgets('tour walks the four demos and finishes', (tester) async {
      OnboardingResult? result;
      final c = await _pump(
        tester,
        () => OnboardingFlow(
          mode: OnboardingMode.tour,
          onFinished: (r) => result = r,
        ),
      );
      for (var i = 0; i < stepsFor(OnboardingMode.tour).length; i++) {
        expect(result, isNull);
        await _tap(tester, 'ob-next');
      }
      expect(result, isNotNull);
      // A replayed tour never touches the first-run flag.
      expect(c.read(onboardingStatusProvider).completed, isFalse);
    });

    testWidgets('back returns to the previous step', (tester) async {
      await _pump(
        tester,
        () => OnboardingFlow(mode: OnboardingMode.tour, onFinished: (_) {}),
      );
      int index() => tester.widget<ObProgress>(find.byType(ObProgress)).index;
      expect(index(), 0);
      await _tap(tester, 'ob-next');
      expect(index(), 1);
      await _tap(tester, 'ob-back');
      expect(index(), 0);
    });

    testWidgets('first run: skip lands on the paywall, closing it completes', (
      tester,
    ) async {
      OnboardingResult? result;
      final c = await _pump(
        tester,
        () => OnboardingFlow(
          mode: OnboardingMode.firstRun,
          onFinished: (r) => result = r,
        ),
      );
      expect(_prefs.getBool(OnboardingKeys.started), isTrue);
      await _tap(tester, 'ob-skip');
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      expect(find.byType(PaywallView), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-yearly')), findsOneWidget);
      await _tap(tester, 'paywall-close');
      await _frames(tester);
      expect(result, isNotNull);
      expect(c.read(onboardingStatusProvider).completed, isTrue);
      expect(_prefs.getInt(OnboardingKeys.completed), kOnboardingVersion);
    });

    testWidgets('personalisation writes the goal', (tester) async {
      final c = await _pump(
        tester,
        () => OnboardingFlow(
          mode: OnboardingMode.personalise,
          onFinished: (_) {},
        ),
      );
      await _tap(tester, 'ob-goal-30');
      expect(c.read(settingsProvider).dailyGoalMinutes, 30);
    });

    testWidgets('initial step starts mid-flow', (tester) async {
      await _pump(
        tester,
        () => OnboardingFlow(
          mode: OnboardingMode.firstRun,
          initialStep: OnboardingStep.firstBook,
          onFinished: (_) {},
        ),
      );
      expect(find.byKey(const ValueKey('ob-book-sample')), findsOneWidget);
    });

    testWidgets('settings offers replay and redo', (tester) async {
      await _pump(
        tester,
        () => const Scaffold(
          body: SingleChildScrollView(child: TourSettingsGroup()),
        ),
      );
      expect(
        find.byKey(const ValueKey('settings-replay-tour')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-redo-personal')),
        findsOneWidget,
      );
      await _tap(tester, 'settings-replay-tour');
      expect(find.byType(OnboardingFlow), findsOneWidget);
    });
  });

  group('paywall', () {
    testWidgets('no key: store unavailable, CTA continues free', (
      tester,
    ) async {
      bool? closed;
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (pro) => closed = pro),
        gateway: FakePurchasesGateway(configured: false),
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      expect(c.read(proStoreProvider).status, ProStoreStatus.unavailable);
      expect(find.byKey(const ValueKey('paywall-unavailable')), findsOneWidget);
      await _tap(tester, 'paywall-cta');
      expect(closed, isFalse);
    });

    testWidgets('offerings load with localised prices and trial terms', (
      tester,
    ) async {
      final c = await _pump(tester, () => PaywallView(onClose: (_) {}));
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      expect(find.byKey(const ValueKey('plan-monthly')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-yearly')), findsOneWidget);
      expect(find.byKey(const ValueKey('plan-lifetime')), findsOneWidget);
      expect(find.textContaining(r'$29.99'), findsWidgets);
      final terms = tester.widget<Text>(
        find.byKey(const ValueKey('paywall-terms')),
      );
      expect(terms.data, contains('7'));
      expect(terms.data, contains(r'$29.99'));
    });

    testWidgets('ineligible users are not promised a trial', (tester) async {
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        gateway: FakePurchasesGateway(
          plans: FakePurchasesGateway.samplePlans(trialEligible: false),
        ),
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      final terms = tester.widget<Text>(
        find.byKey(const ValueKey('paywall-terms')),
      );
      expect(terms.data, isNot(contains('free')));
    });

    testWidgets('purchase success unlocks Pro and celebrates', (tester) async {
      final gateway = FakePurchasesGateway();
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        gateway: gateway,
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      await _tap(tester, 'paywall-cta');
      await _frames(tester, 12);
      expect(gateway.purchases, 1);
      expect(c.read(proStatusProvider), isTrue);
      expect(find.byKey(const ValueKey('paywall-welcome')), findsOneWidget);
    });

    testWidgets('cancelled purchase stays on the paywall', (tester) async {
      final gateway = FakePurchasesGateway(
        purchaseResult: PurchaseResultKind.cancelled,
      );
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        gateway: gateway,
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      await _tap(tester, 'paywall-cta');
      await _frames(tester, 12);
      expect(gateway.purchases, 1);
      expect(c.read(proStatusProvider), isFalse);
      expect(find.byKey(const ValueKey('paywall-plans')), findsOneWidget);
      expect(find.byKey(const ValueKey('paywall-welcome')), findsNothing);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('restore brings Pro back', (tester) async {
      final gateway = FakePurchasesGateway(
        restoreResult: RestoreResultKind.restored,
      );
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        gateway: gateway,
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      await _tap(tester, 'paywall-restore');
      await _frames(tester, 12);
      expect(gateway.restores, 1);
      expect(c.read(proStatusProvider), isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('failed offerings show a retry', (tester) async {
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        gateway: FakePurchasesGateway(failPlans: true),
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      expect(find.byKey(const ValueKey('paywall-error')), findsOneWidget);
    });

    testWidgets('fits a 320pt phone without overflow', (tester) async {
      final c = await _pump(
        tester,
        () => PaywallView(onClose: (_) {}),
        size: const Size(320, 568),
      );
      await c.read(proStoreProvider.notifier).init();
      await _frames(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('paywall-cta')), findsOneWidget);
    });
  });

  group('store and gating', () {
    test('entitlement updates keep proStatusProvider in sync', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final gateway = FakePurchasesGateway();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          purchasesGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(c.dispose);
      c.listen(proStoreProvider, (_, _) {});
      await c.read(proStoreProvider.notifier).init();
      expect(c.read(proStatusProvider), isFalse);
      gateway.updates.add(FakePurchasesGateway.activeYearly);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(proStatusProvider), isTrue);
      gateway.updates.add(ProEntitlement.none);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(proStatusProvider), isFalse);
    });

    test('debug override forces Pro and persists', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          purchasesGatewayProvider.overrideWithValue(FakePurchasesGateway()),
        ],
      );
      addTearDown(c.dispose);
      c.listen(proStoreProvider, (_, _) {});
      await c.read(proStoreProvider.notifier).init();
      c.read(proStoreProvider.notifier).setDebugOverride(true);
      expect(c.read(proStatusProvider), isTrue);
      expect(prefs.getString(kProDebugOverrideKey), 'on');
      c.read(proStoreProvider.notifier).setDebugOverride(null);
      expect(c.read(proStatusProvider), isFalse);
      expect(prefs.getString(kProDebugOverrideKey), isNull);
    });

    test('every Pro feature is gated', () {
      for (final f in ProFeature.values) {
        expect(isProFeatureGated(f), isTrue, reason: f.name);
      }
      expect(kFreeCollectionLimit, 3);
    });

    testWidgets('ensure: free user sees the presenter, Pro passes', (
      tester,
    ) async {
      final calls = <ProFeature?>[];
      final saved = ProPaywall.presenter;
      addTearDown(() => ProPaywall.presenter = saved);
      ProPaywall.presenter = (_, f) async {
        calls.add(f);
        return false;
      };
      late WidgetRef wref;
      late BuildContext ctx;
      final c = await _pump(
        tester,
        () => Consumer(
          builder: (context, ref, _) {
            wref = ref;
            ctx = context;
            return const SizedBox();
          },
        ),
      );
      expect(canUseProFeature(wref, ProFeature.annotationExport), isFalse);
      expect(
        await ProPaywall.ensure(ctx, wref, ProFeature.annotationExport),
        isFalse,
      );
      expect(calls, [ProFeature.annotationExport]);
      c.read(proStatusProvider.notifier).set(true);
      expect(
        await ProPaywall.ensure(ctx, wref, ProFeature.annotationExport),
        isTrue,
      );
      expect(calls, hasLength(1));
    });

    testWidgets('settings Pro card: free opens the plans in one tap', (
      tester,
    ) async {
      final calls = <ProFeature?>[];
      final saved = ProPaywall.presenter;
      addTearDown(() => ProPaywall.presenter = saved);
      ProPaywall.presenter = (_, f) async {
        calls.add(f);
        return false;
      };
      final c = await _pump(
        tester,
        () => const Scaffold(body: ProSettingsCard()),
      );
      await tester.tap(find.byKey(const ValueKey('settings-pro-card')));
      await _frames(tester);
      expect(calls, [null]);
      expect(find.byType(ProManageScreen), findsNothing);

      // Pro: the card opens status and management instead.
      c.read(proStoreProvider.notifier).setDebugOverride(true);
      addTearDown(() => _prefs.remove(kProDebugOverrideKey));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('settings-pro-card')));
      await _frames(tester);
      expect(find.byType(ProManageScreen), findsOneWidget);
      expect(calls, hasLength(1));
    });
  });
}
