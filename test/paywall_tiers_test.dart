import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/pro/paywall_screen.dart';
import 'package:kachaow_reader/features/pro/paywall_tiers.dart';
import 'package:kachaow_reader/features/pro/pro_actions.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/features/pro/purchases_gateway.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/fake_purchases.dart';

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakePurchasesGateway gateway, {
  KaThemeId theme = KaThemeId.obsidian,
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
      purchasesGatewayProvider.overrideWithValue(gateway),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.forId(theme)),
        builder: (context, child) => AppIconScope(
          icons: AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: PaywallView(onClose: (_) {}),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await container.read(proStoreProvider.notifier).init();
  await _frames(tester);
  return container;
}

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

  testWidgets('without Ultra packages the paywall sells Pro alone', (
    tester,
  ) async {
    await _pump(tester, FakePurchasesGateway());
    expect(find.byType(PaywallTierSwitch), findsNothing);
    expect(find.byType(PaywallCompareTable), findsNothing);
    expect(find.byKey(const ValueKey('plan-lifetime')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-ultraYearly')), findsNothing);
  });

  testWidgets('with Ultra: switch tiers, Ultra has no lifetime, buys Ultra', (
    tester,
  ) async {
    final gateway = FakePurchasesGateway(
      plans: FakePurchasesGateway.samplePlansWithUltra(),
    );
    ProPlan? bought;
    gateway.onPurchase = (p) => bought = p;
    await _pump(tester, gateway);
    expect(find.byType(PaywallTierSwitch), findsOneWidget);
    // Pro first: its three plans.
    expect(find.byKey(const ValueKey('plan-yearly')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-lifetime')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-ultraYearly')), findsNothing);

    await _tap(tester, 'tier-ultra');
    expect(find.byKey(const ValueKey('plan-ultraYearly')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-ultraMonthly')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-lifetime')), findsNothing);
    final terms = tester.widget<Text>(
      find.byKey(const ValueKey('paywall-terms')),
    );
    expect(terms.data, contains(r'$79.99'));

    await tester.dragUntilVisible(
      find.byType(PaywallCompareTable),
      find.byType(CustomScrollView),
      const Offset(0, -300),
    );
    expect(find.byType(PaywallCompareTable), findsOneWidget);

    await _tap(tester, 'plan-ultraMonthly');
    await _tap(tester, 'paywall-cta');
    expect(bought?.kind, ProPlanKind.ultraMonthly);
  });

  testWidgets('a Pro subscriber is offered the Ultra upgrade only', (
    tester,
  ) async {
    final gateway = FakePurchasesGateway(
      plans: FakePurchasesGateway.samplePlansWithUltra(),
    )..entitlementAtStart = FakePurchasesGateway.activeYearly;
    await _pump(tester, gateway);
    expect(find.byType(PaywallTierSwitch), findsNothing);
    expect(find.byKey(const ValueKey('plan-ultraYearly')), findsOneWidget);
    expect(find.byKey(const ValueKey('plan-yearly')), findsNothing);
    expect(find.byKey(const ValueKey('paywall-welcome')), findsNothing);
  });

  test('the Pro list sells only what is gated; reading stays free', () async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final pro = PaywallTierSummary.features(
      l10n,
      PaywallTier.pro,
    ).map((f) => f.$2).toList();
    // Every gated feature but Studio Voices (its own allowance line) is
    // listed by its benefit title...
    for (final f in proBenefitsHere()) {
      if (f == ProFeature.elevenLabsVoices) continue;
      expect(pro, contains(proFeatureCopy(l10n, f).title), reason: '$f');
    }
    // ...plus the Studio Voices allowance and unlimited Ask, nothing else.
    expect(pro.length, proBenefitsHere().length + 1);
    for (final line in pro) {
      expect(line.toLowerCase(), isNot(contains('speed')));
      expect(line.toLowerCase(), isNot(contains('advanced voices')));
    }
    expect(l10n.ob4FreeStaysFree, contains('speed reading'));
  });

  test('the lock-screen player is free and never sold as Pro', () async {
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      debugDefaultTargetPlatformOverride = platform;
      try {
        for (final code in ['en', 'tr']) {
          final l10n = await AppLocalizations.delegate.load(Locale(code));
          for (final f in proBenefitsHere()) {
            final copy = proFeatureCopy(l10n, f);
            final text = '${copy.title} ${copy.body} ${copy.headline}'
                .toLowerCase();
            for (final banned in [
              'live activity',
              'canlı etkinlik',
              'dynamic island',
              'lock screen',
              'kilit ekran',
            ]) {
              expect(text, isNot(contains(banned)), reason: '$platform $f');
            }
          }
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
  });
}
