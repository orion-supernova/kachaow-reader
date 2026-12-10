// Design-review harness for the narration-voice manager: the four tiers
// (device, neural, advanced, ElevenLabs) in their main states, in light
// (Atelier) and dark (Obsidian), with real soft shadows. Rendered as an
// iPhone (Personal Voice and the Settings guidance are Apple-specific).
//
//   flutter test tool/screenshots/voices_shots_test.dart
//
// Output lands in build/shots/voices_*.png.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/core/nav/ka_route.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_key_store.dart';
import 'package:kachaow_reader/features/audio/engines/elevenlabs/elevenlabs_providers.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/features/settings/voice_settings_screen.dart';
import 'package:kachaow_reader/features/settings/voice_tiers/elevenlabs_section.dart';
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

/// Advanced store frozen in a chosen state per model.
class _FakeAdvancedStore extends AdvancedVoiceStore {
  _FakeAdvancedStore(this.states);
  final Map<String, (AdvancedModelStatus, double)> states;

  @override
  Future<void> init() async {}
  @override
  AdvancedModelStatus statusOf(String modelId) =>
      states[modelId]?.$1 ?? AdvancedModelStatus.notDownloaded;
  @override
  double progressOf(String modelId) => states[modelId]?.$2 ?? 0;
  @override
  int receivedBytesOf(String modelId) =>
      ((states[modelId]?.$2 ?? 0) *
              (advancedModelById(modelId)?.archiveBytes ?? 0))
          .round();
}

const _voicesJson = {
  'voices': [
    {
      'voice_id': 'v-rachel',
      'name': 'Rachel',
      'category': 'premade',
      'preview_url': 'https://example.invalid/r.mp3',
      'labels': {'accent': 'American', 'description': 'calm'},
    },
    {
      'voice_id': 'v-george',
      'name': 'George',
      'category': 'premade',
      'labels': {'accent': 'British', 'description': 'warm'},
    },
    {
      'voice_id': 'v-mine',
      'name': 'My narrator',
      'category': 'cloned',
      'labels': <String, String>{},
    },
  ],
  'has_more': false,
};

http.Client _fakeHttp() => MockClient((req) async {
  if (req.url.path.endsWith('/voices')) {
    return http.Response(jsonEncode(_voicesJson), 200);
  }
  if (req.url.path.endsWith('/subscription')) {
    return http.Response(
      jsonEncode({
        'tier': 'creator',
        'character_count': 38210,
        'character_limit': 121000,
      }),
      200,
    );
  }
  return http.Response('{}', 404);
});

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
    final out = File('build/shots/voices_$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 14]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _mockVoiceChannel(String personal) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('ka_chow_reader/voices'), (
        call,
      ) async {
        switch (call.method) {
          case 'listVoices':
            return [
              {
                'id': 'p1',
                'name': 'Murat',
                'language': 'en-US',
                'quality': 'premium',
                'isPersonal': true,
              },
              {
                'id': 'v1',
                'name': 'Ava',
                'language': 'en-US',
                'quality': 'premium',
              },
              {
                'id': 'v2',
                'name': 'Zoe',
                'language': 'en-US',
                'quality': 'premium',
              },
              {
                'id': 'v3',
                'name': 'Daniel',
                'language': 'en-GB',
                'quality': 'enhanced',
              },
              {
                'id': 'v4',
                'name': 'Samantha',
                'language': 'en-US',
                'quality': 'default',
              },
              {
                'id': 'v5',
                'name': 'Fred',
                'language': 'en-US',
                'quality': 'default',
              },
              {
                'id': 'v6',
                'name': 'Karen',
                'language': 'en-AU',
                'quality': 'default',
              },
              {
                'id': 'v7',
                'name': 'Moira',
                'language': 'en-IE',
                'quality': 'default',
              },
            ];
          case 'personalVoiceStatus':
            return personal;
        }
        return null;
      });
}

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  required KaThemeId theme,
  required double height,
  bool connected = false,
  bool pro = false,
  String selected = 'auto',
  Map<String, (AdvancedModelStatus, double)> advanced = const {},
  String personal = 'notDetermined',
}) async {
  debugDisableShadows = false;
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() {
    debugDisableShadows = true;
    debugDefaultTargetPlatformOverride = null;
  });
  tester.view.physicalSize = Size(390, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _mockVoiceChannel(personal);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final secrets = MemorySecretStore();
  if (connected) {
    secrets.values[ElevenLabsKeyStore.storageKey] = 'sk_test_0000000000003f9a';
  }
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      ttsServiceProvider.overrideWithValue(_FakeTts()),
      secretStoreProvider.overrideWithValue(secrets),
      elevenLabsHttpProvider.overrideWithValue(_fakeHttp()),
      advancedVoiceStoreProvider.overrideWith(
        (ref) => _FakeAdvancedStore(advanced),
      ),
    ],
  );
  container.read(proStatusProvider.notifier).set(pro);
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(themeId: theme, narrationVoice: selected));
  final ka = KaTheme.forId(theme);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(ka),
          scrollBehavior: const KaScrollBehavior(),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(container.read(settingsProvider).iconStyle),
            child: child!,
          ),
          home: const Scaffold(body: SizedBox()),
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
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(
    nav.push(KaPageRoute<void>(builder: (_) => const VoiceSettingsScreen())),
  );
  await _settle(tester);
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await _settle(tester, 6);
  return container;
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      testWidgets('free, fresh', (tester) async {
        await _boot(tester, theme: theme, height: 3000);
        await _snap(tester, '${t}_free_full');
      });

      testWidgets('pro, connected, downloading', (tester) async {
        await _boot(
          tester,
          theme: theme,
          height: 3400,
          connected: true,
          pro: true,
          selected: 'eleven:v-rachel',
          personal: 'authorized',
          advanced: {
            'supertonic3': (AdvancedModelStatus.downloading, 0.46),
            'kokoro1': (AdvancedModelStatus.paused, 0.18),
          },
        );
        await _snap(tester, '${t}_pro_full');
      });

      testWidgets('phone viewport', (tester) async {
        await _boot(
          tester,
          theme: theme,
          height: 844,
          pro: true,
          selected: 'advanced:supertonic3-0',
          advanced: {'supertonic3': (AdvancedModelStatus.ready, 1)},
        );
        await _snap(tester, '${t}_phone_top');
      });

      testWidgets('key sheet', (tester) async {
        await _boot(tester, theme: theme, height: 844, pro: true);
        final ctx = tester.element(find.byType(VoiceSettingsScreen));
        unawaited(showElevenLabsKeySheet(ctx));
        await _settle(tester, 8);
        await _snap(tester, '${t}_key_sheet');
      });
    });
  }
}
