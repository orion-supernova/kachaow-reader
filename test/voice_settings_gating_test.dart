// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_models.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_providers.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/features/settings/voice_settings_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTts extends TtsService {
  @override
  Future<List<TtsVoice>> getVoices({String? language}) async => const [];
  @override
  Future<bool> stop() async => true;
}

class _ReadyAdvanced extends AdvancedVoiceStore {
  @override
  Future<void> init() async {}
  @override
  AdvancedModelStatus statusOf(String modelId) => AdvancedModelStatus.ready;
  @override
  String? modelDirOf(String modelId) => '/m/$modelId';
}

void main() {
  late List<ProFeature?> paywalls;
  late bool grant;

  setUp(() {
    paywalls = [];
    grant = false;
    ProPaywall.presenter = (_, feature) async {
      paywalls.add(feature);
      return grant;
    };
  });
  tearDown(() => ProPaywall.presenter = (_, _) async => false);

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool pro = false,
    bool proxyDown = false,
    num premiumWeight = 2,
  }) async {
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        ttsServiceProvider.overrideWithValue(_FakeTts()),
        advancedVoiceStoreProvider.overrideWith((_) => _ReadyAdvanced()),
        elevenLabsAuthProvider.overrideWithValue(
          ProxyAuth(
            baseUrl: Uri.parse('https://proxy.invalid'),
            appUserId: () async => 'rc-user',
          ),
        ),
        elevenLabsHttpProvider.overrideWithValue(
          MockClient((req) async {
            // Not deployed yet: the host answers with an HTML 404.
            if (proxyDown) return http.Response('<html>Not Found</html>', 404);
            if (req.url.path == '/voices') {
              return http.Response(
                jsonEncode({
                  'voices': [
                    {'voice_id': 'r', 'name': 'Rachel'},
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/quota') {
              return http.Response(
                jsonEncode({
                  'plan': 'subscription',
                  'unit': 'credits',
                  'limit': 100000,
                  'used': 10000,
                  'remaining': 90000,
                  'resetsAt': '2027-01-01T00:00:00.000Z',
                  'charsPerMinute': 900,
                  'tiers': [
                    {'id': 'standard', 'weight': 1},
                    {'id': 'premium', 'weight': premiumWeight},
                  ],
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          }),
        ),
      ],
    );
    addTearDown(c.dispose);
    c.read(proStatusProvider.notifier).set(pro);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(c.read(settingsProvider).iconStyle),
            child: child!,
          ),
          home: const VoiceSettingsScreen(),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return c;
  }

  testWidgets('Advanced voices are free: chosen without Pro, no paywall', (
    tester,
  ) async {
    final c = await pump(tester);
    await tester.tap(find.text('Heart'));
    await tester.pump();
    expect(paywalls, isEmpty);
    expect(c.read(settingsProvider).narrationVoice, 'advanced:kokoro-3');
  });

  testWidgets('the Advanced tier says FREE; the cloud tier wears the badge', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('FREE'), findsWidgets);
    expect(find.byKey(const ValueKey('pro-badge-locked')), findsWidgets);
    expect(find.byKey(const ValueKey('pro-badge-unlocked')), findsNothing);
  });

  testWidgets('for Pro users the same badge shows, unlocked', (tester) async {
    await pump(tester, pro: true);
    expect(find.byKey(const ValueKey('pro-badge-unlocked')), findsWidgets);
    expect(find.byKey(const ValueKey('pro-badge-locked')), findsNothing);
  });

  testWidgets('with Pro, no paywall; free tiers never ask', (tester) async {
    final c = await pump(tester, pro: true);
    await tester.tap(find.text('Emma'));
    await tester.pump();
    expect(paywalls, isEmpty);
    expect(c.read(settingsProvider).narrationVoice, 'advanced:kokoro-21');
  });

  testWidgets('Studio Voices are listed for everyone; choosing one without '
      'Pro shows the paywall', (tester) async {
    final c = await pump(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Studio Voices'), findsOneWidget);
    expect(find.textContaining('ElevenLabs'), findsNothing);
    expect(find.text('Monthly allowance'), findsNothing, reason: 'Pro only');
    await tester.tap(find.text('Rachel'));
    await tester.pump();
    expect(paywalls, [ProFeature.elevenLabsVoices]);
    expect(c.read(settingsProvider).narrationVoice, 'auto');
  });

  testWidgets('Pro users see the remaining monthly allowance', (tester) async {
    await pump(tester, pro: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Monthly allowance'), findsOneWidget);
    // The server's numbers, as listening time per quality tier.
    expect(
      find.textContaining(
        '1 h 40 min Standard or 50 min Premium left this month',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Renews'), findsOneWidget);
  });

  testWidgets('the allowance follows the server, not a built-in number', (
    tester,
  ) async {
    await pump(tester, pro: true, premiumWeight: 3);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      find.textContaining('1 h 40 min Standard or 33 min Premium'),
      findsOneWidget,
    );
  });

  testWidgets('quality is a setting of the narration, not a voice filter', (
    tester,
  ) async {
    final c = await pump(tester, pro: true);
    expect(c.read(elevenLabsPrefsProvider).tier, StudioVoiceTier.standard);
    // One voice list, then the quality as two cards that explain it.
    expect(find.text('Rachel'), findsOneWidget);
    expect(find.textContaining('not which voices you can choose'), findsOne);
    expect(
      find.text(
        'Richer and more expressive. It uses your allowance twice as fast.',
      ),
      findsOneWidget,
    );
    final premium = find.byKey(const ValueKey('studio-quality-premium'));
    await tester.ensureVisible(premium);
    await tester.tap(premium);
    await tester.pump();
    expect(c.read(elevenLabsPrefsProvider).tier, StudioVoiceTier.premium);
    // Switching quality leaves the list exactly as it was.
    expect(find.text('Rachel'), findsOneWidget);
  });

  testWidgets('the device limit links to Your devices', (tester) async {
    final c = await pump(tester, pro: true);
    c
        .read(elevenLabsHealthProvider)
        .report(
          const ElevenLabsException(
            ElevenLabsErrorKind.deviceLimit,
            maxDevices: 5,
          ),
        );
    await tester.pump();
    expect(
      find.textContaining('already in use on 5 devices'),
      findsOneWidget,
    );
    // The row in the section and the button on the notice.
    expect(find.text('Your devices'), findsNWidgets(2));
  });

  testWidgets('an unreachable or undeployed service shows a calm short '
      'break note, not an error', (tester) async {
    await pump(tester, pro: true, proxyDown: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('studio-voices-paused')), findsOneWidget);
    expect(find.text('Studio Voices are taking a short break'), findsOneWidget);
    expect(find.textContaining('went wrong'), findsNothing);
    expect(find.textContaining('isn’t offered'), findsNothing);
    expect(find.text('Monthly allowance'), findsNothing);
  });

  testWidgets('a "not Pro" verdict from the server offers the paywall', (
    tester,
  ) async {
    final c = await pump(tester, pro: true);
    c
        .read(elevenLabsHealthProvider)
        .report(const ElevenLabsException(ElevenLabsErrorKind.notPro));
    await tester.pump();
    expect(
      find.textContaining('Studio Voices come with Ka-Chaow Pro'),
      findsOneWidget,
    );
    await tester.tap(find.text('Get Pro'));
    await tester.pump();
    expect(paywalls, [ProFeature.elevenLabsVoices]);
  });

  testWidgets('a Studio Voice can be picked with Pro', (tester) async {
    final c = await pump(tester, pro: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Rachel'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(settingsProvider).narrationVoice, 'eleven:r');
  });
}
