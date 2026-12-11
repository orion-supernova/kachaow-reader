import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/library/collection_chips.dart';
import 'package:kachaow_reader/features/pro/pro_actions.dart';
import 'package:kachaow_reader/features/pro/pro_badge.dart';
import 'package:kachaow_reader/features/settings/contact_us.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/l10n/app_localizations_en.dart';
import 'package:kachaow_reader/l10n/app_localizations_tr.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An app shell driven by the settings the way `KaChowApp` is: an explicit
/// language, or null (follow the device) for "System default".
Future<ProviderContainer> _pumpApp(
  WidgetTester tester, {
  required Widget home,
  bool pro = false,
  Map<String, Object> prefsValues = const {},
}) async {
  tester.view.physicalSize = const Size(900, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues(prefsValues);
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
  );
  addTearDown(c.dispose);
  c.read(proStatusProvider.notifier).set(pro);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: Consumer(
        builder: (context, ref, _) {
          final s = ref.watch(settingsProvider);
          return MaterialApp(
            locale: appLocaleOf(
              followSystem: s.followSystemLanguage,
              localeCode: s.localeCode,
            ),
            localeListResolutionCallback: (locales, _) =>
                resolveAppLocale(ref, locales),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
            builder: (context, child) =>
                AppIconScope(icons: AppIconSet(s.iconStyle), child: child!),
            home: home,
          );
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return c;
}

void main() {
  group('ProBadge', () {
    testWidgets('free users see it locked', (tester) async {
      await _pumpApp(
        tester,
        home: const Scaffold(body: Center(child: ProBadge())),
      );
      expect(find.byKey(const ValueKey('pro-badge-locked')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-badge-unlocked')), findsNothing);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.bySemanticsLabel('Pro feature'), findsOneWidget);
    });

    testWidgets('Pro users see the same badge, unlocked', (tester) async {
      await _pumpApp(
        tester,
        pro: true,
        home: const Scaffold(body: Center(child: ProBadge())),
      );
      expect(find.byKey(const ValueKey('pro-badge-unlocked')), findsOneWidget);
      expect(find.byKey(const ValueKey('pro-badge-locked')), findsNothing);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.bySemanticsLabel('Pro feature, unlocked'), findsOneWidget);
    });

    testWidgets('a locked badge with a feature opens its paywall', (
      tester,
    ) async {
      final calls = <ProFeature?>[];
      final saved = ProPaywall.presenter;
      addTearDown(() => ProPaywall.presenter = saved);
      ProPaywall.presenter = (_, f) async {
        calls.add(f);
        return false;
      };
      await _pumpApp(
        tester,
        home: const Scaffold(
          body: Center(
            child: ProBadge(feature: ProFeature.unlimitedCollections),
          ),
        ),
      );
      await tester.tap(find.byType(ProBadge));
      await tester.pumpAndSettle();
      expect(calls, [ProFeature.unlimitedCollections]);
    });

    testWidgets('holds still under reduced motion', (tester) async {
      await _pumpApp(
        tester,
        pro: true,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: Center(child: ProBadge())),
        ),
      );
      expect(find.byType(ShaderMask), findsNothing);
    });
  });

  group('Pro value list', () {
    test('downloadable voices are free and nothing Pro names ElevenLabs', () {
      for (final l10n in [AppLocalizationsEn(), AppLocalizationsTr()]) {
        for (final f in kProBenefitOrder) {
          final copy = proFeatureCopy(l10n, f);
          for (final text in [copy.title, copy.body, copy.headline]) {
            expect(text.toLowerCase(), isNot(contains('elevenlabs')));
          }
        }
        for (final text in [
          l10n.ob4VoicesPro,
          l10n.ob4PaywallSub,
          l10n.ob4PaywallHeadline,
          l10n.ob4ProCardBody,
        ]) {
          expect(text.toLowerCase(), isNot(contains('elevenlabs')));
        }
      }
      expect(kProBenefitOrder.toSet(), ProFeature.values.toSet());
      expect(collectionNeedsPro(kFreeCollectionLimit - 1), isFalse);
      expect(collectionNeedsPro(kFreeCollectionLimit), isTrue);
    });
  });

  group('Contact us', () {
    test('mailto Uri: address, subject with version and platform', () {
      final uri = supportMailUri(version: '1.0.0', platform: 'iOS');
      expect(uri.scheme, 'mailto');
      expect(uri.path, 'info@walhallaa.com');
      expect(uri.queryParameters['subject'], 'Ka-Chaow Reader 1.0.0 – iOS');
      // Spaces as %20 (mail apps show a literal '+').
      expect(
        uri.toString(),
        'mailto:info@walhallaa.com'
        '?subject=Ka-Chaow%20Reader%201.0.0%20%E2%80%93%20iOS',
      );
      expect(
        supportPlatformName(platform: TargetPlatform.android, isWeb: false),
        'Android',
      );
      expect(supportPlatformName(isWeb: true), 'Web');
    });

    testWidgets('no mail app: copies the address and says so', (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      Uri? launched;
      await _pumpApp(
        tester,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => contactSupport(
                context,
                launcher: (uri) async {
                  launched = uri;
                  return false;
                },
              ),
              child: const Text('contact'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('contact'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(launched?.path, kSupportEmail);
      expect(copied, kSupportEmail);
      expect(
        find.textContaining('we copied info@walhallaa.com'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
  });

  group('App language', () {
    test('device language: first one the app speaks, else English', () {
      expect(systemLanguageCode(const [Locale('tr', 'TR')]), 'tr');
      expect(
        systemLanguageCode(const [Locale('de'), Locale('tr'), Locale('en')]),
        'tr',
      );
      expect(systemLanguageCode(const [Locale('fr')]), 'en');
    });

    test('settings saved before the option keep their chosen language', () {
      final old = AppSettings.fromJson({'localeCode': 'tr'});
      expect(old.followSystemLanguage, isFalse);
      expect(AppSettings.fromJson(const {}).followSystemLanguage, isTrue);
      final round = AppSettings.fromJson(
        const AppSettings(followSystemLanguage: false).toJson(),
      );
      expect(round.followSystemLanguage, isFalse);
    });

    testWidgets('choosing Türkçe flips the app; System follows the device', (
      tester,
    ) async {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final c = await _pumpApp(tester, home: const SettingsScreen());

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('App language'), findsOneWidget);
      expect(c.read(settingsProvider).followSystemLanguage, isTrue);

      await tester.tap(find.text('Türkçe'));
      await tester.pumpAndSettle();
      expect(find.text('Ayarlar'), findsOneWidget);
      expect(find.text('Uygulama dili'), findsOneWidget);
      expect(c.read(settingsProvider).localeCode, 'tr');
      expect(c.read(settingsProvider).followSystemLanguage, isFalse);

      // Back to the device's language (English here).
      await tester.tap(find.text('Cihaz dili'));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      expect(c.read(settingsProvider).followSystemLanguage, isTrue);
      expect(c.read(settingsProvider).localeCode, 'en');
    });

    testWidgets('System default on a Turkish device shows Turkish', (
      tester,
    ) async {
      tester.platformDispatcher.localesTestValue = const [Locale('tr', 'TR')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      final c = await _pumpApp(tester, home: const SettingsScreen());
      expect(find.text('Ayarlar'), findsOneWidget);
      // The stored language follows too (voices, sample book, reminders).
      expect(c.read(settingsProvider).localeCode, 'tr');
    });

    testWidgets('the index is grouped into titled sections, Pro on top', (
      tester,
    ) async {
      tester.platformDispatcher.localesTestValue = const [Locale('en', 'US')];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await _pumpApp(tester, home: const SettingsScreen());
      double y(Finder f) => tester.getTopLeft(f).dy;
      final pro = find.byKey(const ValueKey('settings-pro-card'));
      final reading = find.byKey(const ValueKey('settings-category-reading'));
      final audio = find.byKey(const ValueKey('settings-category-audio'));
      final goals = find.byKey(const ValueKey('settings-category-wellbeing'));
      final app = find.byKey(const ValueKey('settings-category-display'));
      final contact = find.byKey(const ValueKey('settings-support-contact'));
      final about = find.byKey(const ValueKey('settings-category-about'));
      final order = [pro, reading, audio, goals, app, contact, about];
      for (final f in order) {
        expect(f, findsOneWidget);
      }
      for (var i = 1; i < order.length; i++) {
        expect(y(order[i]), greaterThan(y(order[i - 1])));
      }
    });
  });
}
