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
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_key_store.dart';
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
    bool key = false,
  }) async {
    tester.view.physicalSize = const Size(390, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final secrets = MemorySecretStore();
    if (key) secrets.values[ElevenLabsKeyStore.storageKey] = 'sk_fake';
    final c = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        ttsServiceProvider.overrideWithValue(_FakeTts()),
        secretStoreProvider.overrideWithValue(secrets),
        advancedVoiceStoreProvider.overrideWith((_) => _ReadyAdvanced()),
        elevenLabsHttpProvider.overrideWithValue(
          MockClient(
            (req) async => req.url.path.endsWith('/voices')
                ? http.Response(
                    jsonEncode({
                      'voices': [
                        {'voice_id': 'r', 'name': 'Rachel'},
                      ],
                      'has_more': false,
                    }),
                    200,
                  )
                : http.Response('{}', 404),
          ),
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

  testWidgets('connecting ElevenLabs is gated too', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Connect').last);
    await tester.pump();
    expect(paywalls, [ProFeature.elevenLabsVoices]);
  });

  testWidgets('an ElevenLabs voice from the library can be picked with Pro', (
    tester,
  ) async {
    final c = await pump(tester, pro: true, key: true);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('Rachel'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.read(settingsProvider).narrationVoice, 'eleven:r');
  });
}
