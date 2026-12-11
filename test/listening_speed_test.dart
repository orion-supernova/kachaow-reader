import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/audio/engines/sherpa_tts_isolate.dart';
import 'package:kachaow_reader/features/audio/engines/voice_pace.dart';
import 'package:kachaow_reader/features/audio/listen_speed_control.dart';
import 'package:kachaow_reader/features/audio/listening_speed.dart';
import 'package:kachaow_reader/features/audio/speech_rate.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _studio = 'eleven:JBFqnCBsd6RMkjVDRZzb';

Future<ProviderContainer> _container(Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(p)],
  );
  addTearDown(c.dispose);
  return c;
}

void _setVoice(ProviderContainer c, String voice) => c
    .read(settingsProvider.notifier)
    .update((s) => s.copyWith(narrationVoice: voice));

void main() {
  group('speed values', () {
    test('snap to the 0.05 step without float noise', () {
      expect(snapListenSpeed(1.0500001), 1.05);
      expect(snapListenSpeed(0.93), 0.95);
      expect(snapListenSpeed(1.0 + 0.05 + 0.05), 1.1);
    });

    test('format with the locale decimal separator', () {
      expect(formatListenSpeed(1, 'en'), '1.0×');
      expect(formatListenSpeed(1.25, 'en'), '1.25×');
      expect(formatListenSpeed(0.9, 'en'), '0.9×');
      expect(formatListenSpeed(1.5, 'tr'), '1,5×');
      expect(formatListenSpeed(1.25, 'tr-TR'), '1,25×');
    });
  });

  group('profiles', () {
    test('Studio Voices suggest 1.0× and allow 0.5–2.0×', () {
      final p = listenSpeedProfile(ListenVoiceKind.studio);
      expect(p.suggested, 1.0);
      expect((p.min, p.max), (0.5, 2.0));
    });

    test('brisk engines suggest a little slower than their own pace', () {
      expect(listenSpeedProfile(ListenVoiceKind.appleSystem).suggested, 0.9);
      expect(listenSpeedProfile(ListenVoiceKind.piper).suggested, 0.9);
      expect(listenSpeedProfile(ListenVoiceKind.androidSystem).suggested, 1);
      expect(listenSpeedProfile(ListenVoiceKind.kokoro).suggested, 1);
      expect(listenSpeedProfile(ListenVoiceKind.supertonic).suggested, 1);
    });

    test('on-device models stop at their clean ceiling, rounded down', () {
      const spec = SherpaModelSpec(family: SherpaFamily.supertonic, files: {});
      final voice = modelListenVoice('advanced:x', spec, 'en');
      final pace = voicePaceFor(SherpaFamily.supertonic, 'en');
      final ceiling = pace.wpmAt(pace.maxSpeed) / pace.naturalWpm;
      expect(voice.profile.max, lessThanOrEqualTo(ceiling));
      expect(voice.profile.max, greaterThan(ceiling - kListenSpeedStep));
      expect(voice.profile.clamp(3), voice.profile.max);
    });
  });

  group('the engine plays exactly the chosen speed', () {
    test('Studio: 1.0× is natural playback, 1.5× is 1.5×', () {
      expect(naturalSpeedForRate(speechRateForWpm(1.0 * kStudioNaturalWpm)), 1);
      expect(
        naturalSpeedForRate(speechRateForWpm(1.5 * kStudioNaturalWpm)),
        closeTo(1.5, 1e-9),
      );
    });

    test('iOS: 1.0× of the voice is its native "normal" rate', () {
      expect(
        iosNativeRate(speechRateForWpm(1.0 * kIosNaturalWpm)),
        closeTo(0.5, 1e-9),
      );
    });

    test('a measured voice keeps the multiplier', () {
      const measured = 188.0;
      final rate = speechRateForWpm(1.2 * measured);
      expect(paceMultiplier(rate, measured), closeTo(1.2, 1e-9));
    });
  });

  group('migration from the shared reading WPM', () {
    final studio = studioListenVoice(_studio);
    final apple = systemListenVoice('auto', TargetPlatform.iOS);

    test('a speed reader\'s WPM never becomes the narration speed', () {
      expect(
        migratedListenSpeed(targetWpm: 400, wasListening: true, voice: studio),
        isNull,
      );
      expect(
        migratedListenSpeed(targetWpm: 300, wasListening: true, voice: apple),
        isNull,
      );
      // The untouched default (250) was never a listening choice.
      expect(
        migratedListenSpeed(targetWpm: 250, wasListening: true, voice: studio),
        isNull,
      );
    });

    test('a pace set while listening carries over as a speed', () {
      expect(
        migratedListenSpeed(targetWpm: 150, wasListening: true, voice: studio),
        0.85,
      );
      expect(
        migratedListenSpeed(targetWpm: 220, wasListening: true, voice: apple),
        1.05,
      );
    });

    test('nothing carries when another mode was in use', () {
      expect(
        migratedListenSpeed(targetWpm: 150, wasListening: false, voice: studio),
        isNull,
      );
    });

    test('a pace at the suggestion stores nothing', () {
      expect(
        migratedListenSpeed(targetWpm: 175, wasListening: true, voice: studio),
        isNull,
      );
    });
  });

  group('ListeningSpeeds', () {
    test('defaults to the suggestion, remembers per voice, and is '
        'independent of the reading WPM', () async {
      final c = await _container({kProLastKnownKey: true});
      // Android in tests: the device voice suggests 1.0×.
      expect(c.read(listenSpeedProvider), 1.0);
      final speeds = c.read(listeningSpeedsProvider.notifier);
      speeds.set(c.read(listenVoiceProvider), 1.3);
      expect(c.read(listenSpeedProvider), 1.3);

      _setVoice(c, _studio);
      expect(c.read(listenVoiceProvider).kind, ListenVoiceKind.studio);
      expect(c.read(listenSpeedProvider), 1.0, reason: 'its own suggestion');
      speeds.set(c.read(listenVoiceProvider), 1.15);

      // Speed reading at 450 WPM changes nothing for Listen.
      c
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(targetWpm: 450));
      expect(c.read(listenSpeedProvider), 1.15);

      _setVoice(c, 'auto');
      expect(c.read(listenSpeedProvider), 1.3);
    });

    test('choosing the suggestion forgets the entry; values persist', () async {
      final c = await _container({});
      final voice = c.read(listenVoiceProvider);
      final speeds = c.read(listeningSpeedsProvider.notifier);
      speeds.set(voice, 1.4);
      expect(c.read(listeningSpeedsProvider), {voice.key: 1.4});
      speeds.resetToSuggested(voice);
      expect(c.read(listeningSpeedsProvider), isEmpty);
      speeds.set(voice, 9);
      expect(c.read(listenSpeedProvider), voice.profile.max);
      final prefs = c.read(sharedPrefsProvider);
      expect(prefs.getString(kListenSpeedsPrefsKey), contains('"auto":2.0'));
    });

    test('without Pro a Studio selection narrates (and is timed) as the '
        'device voice', () async {
      final c = await _container({});
      _setVoice(c, _studio);
      expect(c.read(listenVoiceProvider).key, 'auto');
    });

    test('migrates once: a listener keeps their pace, a speed reader gets '
        'the suggestion', () async {
      final listener = await _container({
        'app_settings': const AppSettings(
          readingMode: ReaderMode.audio,
          targetWpm: 150,
        ).encode(),
      });
      // Android device voice, 172 WPM natural: 150 WPM is 0.85×.
      expect(listener.read(listenSpeedProvider), 0.85);
      final prefs = listener.read(sharedPrefsProvider);
      expect(prefs.getBool(kListenSpeedsMigratedKey), isTrue);

      final reader = await _container({
        'app_settings': const AppSettings(
          readingMode: ReaderMode.kaChaow,
          targetWpm: 420,
        ).encode(),
      });
      expect(reader.read(listenSpeedProvider), 1.0);
    });

    test('the migration never runs twice', () async {
      final c = await _container({
        'app_settings': const AppSettings(
          readingMode: ReaderMode.audio,
          targetWpm: 150,
        ).encode(),
        kListenSpeedsMigratedKey: true,
      });
      expect(c.read(listenSpeedProvider), 1.0);
    });
  });

  group('ListenSpeedControl', () {
    testWidgets('shows the speed and Suggested; steps, and returns to the '
        'suggestion', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final l10n = lookupAppLocalizations(const Locale('en'));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.atelier),
            home: const Scaffold(body: Center(child: ListenSpeedControl())),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.text(l10n.listenSpeedSuggested), findsOneWidget);

      await tester.tap(find.byTooltip(l10n.rc2Faster));
      await tester.pump();
      expect(find.text('1.05×'), findsOneWidget);
      expect(find.text(l10n.listenSpeedSuggested), findsNothing);
      final reset = find.text(l10n.listenSpeedBackToSuggested('1.0×'));
      expect(reset, findsOneWidget);

      await tester.tap(reset);
      await tester.pump();
      expect(find.text('1.0×'), findsOneWidget);
      expect(find.text(l10n.listenSpeedSuggested), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('large text does not overflow', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.atelier),
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(body: Center(child: ListenSpeedControl())),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
