// ignore_for_file: invalid_use_of_visible_for_testing_member
// Design-review harness for onboarding and the paywall: renders every
// onboarding step and the paywall states with the real bundled fonts,
// real shadows and real safe areas.
//
//   flutter test tool/screenshots/onboarding_shots_test.dart
//
// Output: build/shots/onboarding/<theme>_<device>_<surface>.png
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/onboarding/goal_reminders.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_flow.dart';
import 'package:kachaow_reader/features/onboarding/onboarding_state.dart';
import 'package:kachaow_reader/features/pro/paywall_screen.dart';
import 'package:kachaow_reader/features/pro/pro_settings.dart';
import 'package:kachaow_reader/features/pro/pro_store.dart';
import 'package:kachaow_reader/features/pro/purchases_gateway.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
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
    final family = entry['family'] as String;
    final loader = FontLoader(family);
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
    final out = File('build/shots/onboarding/$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 14]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Device {
  const _Device(this.name, this.size, this.top, this.bottom, [this.side = 0]);
  final String name;
  final Size size;
  final double top;
  final double bottom;
  final double side;
}

const _devices = [
  _Device('phone', Size(390, 844), 59, 34),
  _Device('small', Size(320, 568), 20, 0),
  _Device('ipad', Size(1024, 1366), 24, 20),
  _Device('desktop', Size(1280, 800), 0, 0),
];

const _landscape = _Device('landscape', Size(844, 390), 0, 21, 59);

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  required _Device device,
  required KaThemeId theme,
  required Widget Function() home,
  FakePurchasesGateway? gateway,
  String locale = 'en',
}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = device.size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
    top: device.top,
    bottom: device.bottom,
    left: device.side,
    right: device.side,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: device.top,
    bottom: device.bottom,
    left: device.side,
    right: device.side,
  );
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
      .update((s) => s.copyWith(themeId: theme, localeCode: locale));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _shotKey,
        child: Consumer(
          builder: (context, ref, _) {
            final s = ref.watch(settingsProvider);
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: Locale(s.localeCode),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: buildThemeData(KaTheme.forId(s.themeId)),
              builder: (context, child) =>
                  AppIconScope(icons: AppIconSet(s.iconStyle), child: child!),
              home: home(),
            );
          },
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await _settle(tester);
  return container;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    for (final d in _devices) {
      testWidgets('$t ${d.name} onboarding', (tester) async {
        for (final (i, step) in OnboardingStep.values.indexed) {
          final c = await _boot(
            tester,
            device: d,
            theme: theme,
            home: () => OnboardingFlow(
              mode: OnboardingMode.firstRun,
              initialStep: step,
              onFinished: (_) {},
            ),
          );
          if (step == OnboardingStep.paywall) {
            await c.read(proStoreProvider.notifier).init();
            await _settle(tester, 6);
          }
          await _snap(
            tester,
            '${t}_${d.name}_${(i + 1).toString().padLeft(2, '0')}_${step.name}',
          );
          // Reset between steps.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 1));
        }
      });

      testWidgets('$t ${d.name} paywall', (tester) async {
        final c = await _boot(
          tester,
          device: d,
          theme: theme,
          home: () => PaywallView(onClose: (_) {}),
        );
        await c.read(proStoreProvider.notifier).init();
        await _settle(tester, 6);
        await _snap(tester, '${t}_${d.name}_paywall');
      });
    }

    testWidgets('$t paywall variants', (tester) async {
      const phone = _Device('phone', Size(390, 844), 59, 34);
      // Contextual (opened from a feature).
      var c = await _boot(
        tester,
        device: phone,
        theme: theme,
        home: () =>
            PaywallView(feature: ProFeature.elevenLabsVoices, onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_phone_paywall_elevenlabs');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // No key: store unavailable.
      c = await _boot(
        tester,
        device: phone,
        theme: theme,
        gateway: FakePurchasesGateway(configured: false),
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_phone_paywall_unavailable');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // Already Pro.
      c = await _boot(
        tester,
        device: phone,
        theme: theme,
        gateway: FakePurchasesGateway(
          entitlementAtStart: FakePurchasesGateway.activeYearly,
        ),
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 8);
      await _snap(tester, '${t}_phone_paywall_pro');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));

      // Turkish.
      c = await _boot(
        tester,
        device: phone,
        theme: theme,
        locale: 'tr',
        home: () => PaywallView(onClose: (_) {}),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_phone_paywall_tr');
    });

    testWidgets('$t landscape onboarding', (tester) async {
      for (final step in [
        OnboardingStep.welcome,
        OnboardingStep.read,
        OnboardingStep.rhythm,
        OnboardingStep.paywall,
      ]) {
        final c = await _boot(
          tester,
          device: _landscape,
          theme: theme,
          home: () => OnboardingFlow(
            mode: OnboardingMode.firstRun,
            initialStep: step,
            onFinished: (_) {},
          ),
        );
        await c.read(proStoreProvider.notifier).init();
        await _settle(tester, 6);
        await _snap(tester, '${t}_landscape_${step.name}');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
    });

    testWidgets('$t settings pro', (tester) async {
      const phone = _Device('phone', Size(390, 844), 59, 34);
      var c = await _boot(
        tester,
        device: phone,
        theme: theme,
        home: () => const Scaffold(body: SettingsScreen()),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_phone_settings');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
      c = await _boot(
        tester,
        device: phone,
        theme: theme,
        gateway: FakePurchasesGateway(
          entitlementAtStart: ProEntitlement(
            active: true,
            productId: ProProductIds.yearly,
            willRenew: true,
            expiresAt: DateTime(2027, 12, 10),
            store: ProStore.appStore,
          ),
        ),
        home: () => const ProManageScreen(),
      );
      await c.read(proStoreProvider.notifier).init();
      await _settle(tester, 6);
      await _snap(tester, '${t}_phone_pro_manage');
    });
  }
}
