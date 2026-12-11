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
import 'package:kachaow_reader/features/audio/listen_voice_sheet.dart';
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

  setUp(() {
    paywalls = [];
    ProPaywall.presenter = (_, feature) async {
      paywalls.add(feature);
      return false;
    };
  });
  tearDown(() => ProPaywall.presenter = (_, _) async => false);

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    required bool pro,
    required String voice,
    double textScale = 1,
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
            if (req.url.path == '/voices') {
              return http.Response(
                jsonEncode({
                  'voices': [
                    {
                      'voice_id': 'JBFqnCBsd6RMkjVDRZzb',
                      'name': 'George - Warm, Captivating Storyteller',
                      'labels': {'accent': 'british', 'gender': 'male'},
                    },
                  ],
                }),
                200,
              );
            }
            if (req.url.path == '/quota') {
              return http.Response(
                jsonEncode({
                  'limit': 100000,
                  'used': 10000,
                  'remaining': 90000,
                  'charsPerMinute': 900,
                  'tiers': [
                    {'id': 'standard', 'weight': 1},
                    {'id': 'premium', 'weight': 2},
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
    c
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(narrationVoice: voice));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(c.read(settingsProvider).iconStyle),
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            ),
          ),
          home: const Scaffold(body: ListenVoiceSheet()),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    await tester.pump();
    return c;
  }

  testWidgets('a Studio listener gets voice, speed, quality and allowance '
      'in one place', (tester) async {
    final c = await pump(
      tester,
      pro: true,
      voice: 'eleven:JBFqnCBsd6RMkjVDRZzb',
    );
    expect(find.text('Voice and speed'), findsOneWidget);
    // Clean name in the "reading now" row and the switch list (the
    // downloaded on-device George is listed too).
    expect(find.text('George'), findsNWidgets(3));
    expect(find.textContaining('Captivating'), findsNothing);
    expect(find.text('Studio Voice · Standard'), findsOneWidget);
    expect(find.textContaining('British · Male'), findsOneWidget);
    expect(find.text('1.0×'), findsOneWidget);
    expect(find.text('Suggested'), findsOneWidget);
    expect(find.byKey(const ValueKey('studio-quality-premium')), findsOne);
    expect(find.byKey(const ValueKey('listen-voice-allowance')), findsOne);
    expect(find.byKey(const ValueKey('listen-voice-all')), findsOne);

    // Switching to the device voice drops the Studio-only parts.
    await tester.tap(find.byKey(const ValueKey('listen-voice-auto')));
    await tester.pump();
    expect(c.read(settingsProvider).narrationVoice, 'auto');
    expect(find.byKey(const ValueKey('studio-quality-premium')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without Pro a Studio Voice opens the paywall', (tester) async {
    final c = await pump(tester, pro: false, voice: 'auto');
    final george = find.byKey(
      const ValueKey('listen-voice-eleven:JBFqnCBsd6RMkjVDRZzb'),
    );
    await tester.ensureVisible(george);
    await tester.tap(george);
    await tester.pump();
    expect(paywalls, [ProFeature.elevenLabsVoices]);
    expect(c.read(settingsProvider).narrationVoice, 'auto');
  });

  testWidgets('large text lays out without overflow', (tester) async {
    await pump(
      tester,
      pro: true,
      voice: 'eleven:JBFqnCBsd6RMkjVDRZzb',
      textScale: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
