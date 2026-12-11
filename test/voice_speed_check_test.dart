import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/audio/device_check/voice_speed_check.dart';
import 'package:kachaow_reader/features/audio/device_check/voice_speed_check_row.dart';
import 'package:kachaow_reader/features/audio/engines/advanced_voices.dart';
import 'package:kachaow_reader/features/audio/engines/sherpa_tts_isolate.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ReadyAdvanced extends AdvancedVoiceStore {
  @override
  Future<void> init() async {}
  @override
  AdvancedModelStatus statusOf(String modelId) => AdvancedModelStatus.ready;
  @override
  String? modelDirOf(String modelId) => '/m/$modelId';
}

void main() {
  final kokoro = advancedVoiceById('kokoro-3')!;
  final supertonic = advancedVoiceById('supertonic3-0')!;
  SherpaModelSpec specOf(AdvancedVoice v) =>
      AdvancedVoiceStore.specForVoice(v, '/m/${v.modelId}');

  SpeedBenchmark bench(double rtf, {List<String?>? langs}) =>
      (spec, text, lang) async {
        langs?.add(lang);
        return (
          elapsed: Duration(milliseconds: (rtf * 6000).round()),
          audioSeconds: 6.0,
        );
      };

  Future<SharedPreferences> prefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  group('classifyRtf', () {
    test('great, ok and too slow bands', () {
      expect(classifyRtf(0.2), VoiceSpeedVerdict.great);
      expect(classifyRtf(kSpeedGreatMaxRtf), VoiceSpeedVerdict.great);
      expect(classifyRtf(0.7), VoiceSpeedVerdict.ok);
      expect(classifyRtf(kSpeedOkMaxRtf), VoiceSpeedVerdict.ok);
      expect(classifyRtf(0.9), VoiceSpeedVerdict.tooSlow);
      expect(classifyRtf(2.5), VoiceSpeedVerdict.tooSlow);
      expect(classifyRtf(double.nan), VoiceSpeedVerdict.tooSlow);
      expect(classifyRtf(0), VoiceSpeedVerdict.tooSlow);
    });
  });

  group('VoiceSpeedCheckStore', () {
    test('measures, persists per voice and device, and reloads', () async {
      final p = await prefs();
      final langs = <String?>[];
      final store = VoiceSpeedCheckStore(
        prefs: p,
        benchmark: bench(0.3, langs: langs),
        device: () => 'phone-a',
      );
      final r = await store.check(
        supertonic,
        specOf(supertonic),
        localeCode: 'tr-TR',
      );
      expect(r!.rtf, closeTo(0.3, 1e-9));
      expect(r.verdict, VoiceSpeedVerdict.great);
      expect(langs, ['tr'], reason: 'Supertonic reads the app language');

      final again = VoiceSpeedCheckStore(prefs: p, device: () => 'phone-a');
      expect(again.resultFor(supertonic.id)?.rtf, closeTo(0.3, 1e-9));
      expect(again.resultForModel('supertonic3')?.voiceId, supertonic.id);
      expect(again.resultForModel('kokoro1'), isNull);

      final otherPhone = VoiceSpeedCheckStore(
        prefs: p,
        device: () => 'phone-b',
      );
      expect(otherPhone.resultFor(supertonic.id), isNull);
    });

    test('Kokoro is timed in English without a language hint', () async {
      final langs = <String?>[];
      final store = VoiceSpeedCheckStore(
        prefs: await prefs(),
        benchmark: bench(1.4, langs: langs),
        device: () => 'd',
      );
      final r = await store.check(kokoro, specOf(kokoro), localeCode: 'tr');
      expect(r!.verdict, VoiceSpeedVerdict.tooSlow);
      expect(langs, [null]);
    });

    test('a synthesis that never finishes counts as too slow', () async {
      final store = VoiceSpeedCheckStore(
        prefs: await prefs(),
        benchmark: (_, _, _) => Completer<SpeedSample>().future,
        device: () => 'd',
        timeout: const Duration(milliseconds: 20),
      );
      final r = await store.check(kokoro, specOf(kokoro), localeCode: 'en');
      expect(r!.verdict, VoiceSpeedVerdict.tooSlow);
      expect(store.isRunning('kokoro1'), isFalse);
    });

    test('a broken run is reported as failed, not as slow', () async {
      final store = VoiceSpeedCheckStore(
        prefs: await prefs(),
        benchmark: (_, _, _) async => throw StateError('model missing'),
        device: () => 'd',
      );
      expect(
        await store.check(kokoro, specOf(kokoro), localeCode: 'en'),
        isNull,
      );
      expect(store.hasFailed('kokoro1'), isTrue);
      expect(store.resultForModel('kokoro1'), isNull);
    });

    test('one check per model at a time', () async {
      final gate = Completer<SpeedSample>();
      var runs = 0;
      final store = VoiceSpeedCheckStore(
        prefs: await prefs(),
        benchmark: (_, _, _) {
          runs++;
          return gate.future;
        },
        device: () => 'd',
      );
      final first = store.check(kokoro, specOf(kokoro), localeCode: 'en');
      expect(store.isRunning('kokoro1'), isTrue);
      expect(
        await store.check(kokoro, specOf(kokoro), localeCode: 'en'),
        isNull,
      );
      gate.complete((elapsed: const Duration(seconds: 3), audioSeconds: 6.0));
      expect((await first)!.verdict, VoiceSpeedVerdict.great);
      expect(runs, 1);
    });
  });

  group('VoiceSpeedCheckRow', () {
    Future<VoiceSpeedCheckStore> pump(
      WidgetTester tester,
      String modelId, {
      Map<String, double> measured = const {},
      String locale = 'en',
    }) async {
      final p = await prefs();
      final checks = VoiceSpeedCheckStore(
        prefs: p,
        benchmark: bench(0.3),
        device: () => 'd',
      );
      for (final e in measured.entries) {
        final v = advancedVoiceById(e.key)!;
        await VoiceSpeedCheckStore(
          prefs: p,
          benchmark: bench(e.value),
          device: () => 'd',
        ).check(v, specOf(v), localeCode: locale);
      }
      final c = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          advancedVoiceStoreProvider.overrideWith((_) => _ReadyAdvanced()),
          voiceSpeedCheckProvider.overrideWith((_) => checks),
        ],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            locale: Locale(locale),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.forId(KaThemeId.atelier)),
            builder: (context, child) => AppIconScope(
              icons: AppIconSet(c.read(settingsProvider).iconStyle),
              child: child!,
            ),
            home: Scaffold(
              body: VoiceSpeedCheckRow(
                model: advancedModelById(modelId)!,
                localeCode: locale,
              ),
            ),
          ),
        ),
      );
      return checks;
    }

    testWidgets('too slow Kokoro points at Supertonic when it runs well', (
      tester,
    ) async {
      await pump(
        tester,
        'kokoro1',
        measured: {'kokoro-3': 1.6, 'supertonic3-0': 0.4},
      );
      expect(find.text('Too slow for this device'), findsOneWidget);
      expect(find.textContaining('Supertonic 3 will sound'), findsOneWidget);
    });

    testWidgets('too slow everywhere suggests Neural voices (Turkish)', (
      tester,
    ) async {
      await pump(
        tester,
        'supertonic3',
        measured: {'supertonic3-5': 1.2},
        locale: 'tr',
      );
      expect(find.text('Bu cihaz için fazla yavaş'), findsOneWidget);
      expect(find.textContaining('Nöral sesler'), findsOneWidget);
    });

    testWidgets('an unmeasured ready model offers the check and runs it', (
      tester,
    ) async {
      final checks = await pump(tester, 'supertonic3');
      expect(find.text('How smooth is it here?'), findsOneWidget);
      await tester.tap(find.text('Check speed'));
      await tester.pumpAndSettle();
      expect(checks.resultForModel('supertonic3'), isNotNull);
      expect(find.text('Runs great on this device'), findsOneWidget);
    });
  });
}
