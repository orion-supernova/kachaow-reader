import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/audio/engines/sherpa_tts_isolate.dart';
import 'package:kachaow_reader/features/audio/engines/voice_pace.dart';
import 'package:kachaow_reader/features/audio/speech_rate.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopTicker implements RsvpTicker {
  @override
  bool get isActive => false;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void dispose() {}
}

void main() {
  group('VoicePace', () {
    test('REGRESSION: 450 WPM no longer asks a model for 2.5x', () {
      // The founder's setting: Supertonic got speed 2.5 and swallowed most
      // of each sentence. Every family now stops below its cliff.
      for (final family in SherpaFamily.values) {
        for (final lang in ['en', 'tr']) {
          final pace = voicePaceFor(family, lang);
          final speed = pace.speedForRate(speechRateForWpm(450));
          expect(speed, lessThanOrEqualTo(1.3), reason: '$family $lang');
          expect(speed, pace.maxSpeed);
        }
      }
    });

    test('the heard pace matches the WPM asked for, below the ceiling', () {
      for (final family in SherpaFamily.values) {
        for (final lang in ['en', 'tr']) {
          final pace = voicePaceFor(family, lang);
          for (final wpm in [100, 130, pace.maxWpm]) {
            final speed = pace.speedForRate(speechRateForWpm(wpm));
            if (speed <= VoicePace.minSpeed) continue;
            expect(
              pace.wpmAt(speed),
              closeTo(wpm.toDouble(), 1.5),
              reason: '$family $lang $wpm',
            );
          }
        }
      }
    });

    test('the ceiling is the pace at the max speed, in steps of 5', () {
      final st = voicePaceFor(SherpaFamily.supertonic, 'tr');
      expect(st.maxWpm % 5, 0);
      expect(st.maxWpm, lessThanOrEqualTo(st.wpmAt(st.maxSpeed)));
      expect(st.maxWpm, greaterThan(st.wpmAt(st.maxSpeed) - 5));
      // Turkish counts fewer (longer) words a minute than English.
      expect(
        st.maxWpm,
        lessThan(voicePaceFor(SherpaFamily.supertonic, 'en').maxWpm),
      );
    });

    test('speed never drops below the floor', () {
      final pace = voicePaceFor(SherpaFamily.kokoro, 'en');
      expect(pace.speedForRate(0), VoicePace.minSpeed);
      expect(pace.speedForRate(speechRateForWpm(40)), VoicePace.minSpeed);
    });
  });

  group('voiceLanguage', () {
    test('Piper voices speak their own language', () {
      final tr = SherpaModelSpec.vits('/x', 'tr_TR-fahrettin-medium');
      final en = SherpaModelSpec.vits('/x', 'en_US-amy-medium');
      expect(voiceLanguage(tr, 'en'), 'tr');
      expect(voiceLanguage(en, 'tr'), 'en');
    });

    test('Supertonic follows the book, English when it lacks the language', () {
      const spec = SherpaModelSpec(family: SherpaFamily.supertonic, files: {});
      expect(voiceLanguage(spec, 'tr-TR'), 'tr');
      expect(voiceLanguage(spec, 'zz'), 'en');
    });
  });

  group('the Listen ceiling', () {
    test('listenWpm holds the target to the ceiling', () {
      expect(listenWpm(450, 135), 135);
      expect(listenWpm(120, 135), 120);
      expect(listenWpm(450, null), 450);
    });

    test('a faster request at the ceiling leaves a higher target alone', () {
      expect(listenTargetFor(475, target: 450, maxWpm: 135), isNull);
      expect(listenTargetFor(160, target: 120, maxWpm: 135), 135);
      expect(listenTargetFor(110, target: 450, maxWpm: 135), 110);
      expect(listenTargetFor(900, target: 450, maxWpm: null), 900);
    });
  });

  group('ReaderControls in Listen', () {
    Future<RsvpController> pump(
      WidgetTester tester, {
      required int target,
      int? maxWpm,
    }) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final tokens = Tokenizer(
        FrequencySet.empty(),
      ).tokenize([RawBlock('One two three. Four five six.')]);
      final controller = RsvpController(
        tokens: tokens,
        settings: AppSettings(readingMode: ReaderMode.audio, targetWpm: target),
        tickerFactory: (_) => _NoopTicker(),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.atelier),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ReaderControls(
                  controller: controller,
                  audioMode: true,
                  maxWpm: maxWpm,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return controller;
    }

    final l10n = lookupAppLocalizations(const Locale('en'));

    testWidgets('a voice ceiling below the target: the gauge shows the '
        'ceiling, says so, and Faster stops there', (tester) async {
      final c = await pump(tester, target: 450, maxWpm: 135);
      expect(find.text('135'), findsOneWidget);
      expect(find.text('450'), findsNothing);
      expect(find.text(l10n.listenVoiceMaxWpm(135)), findsOneWidget);
      await tester.tap(find.byTooltip(l10n.rc2Faster));
      await tester.pump();
      // The target the other modes use is untouched.
      expect(c.settings.targetWpm, 450);
      // Slower steps down from what is heard, not from 450.
      await tester.tap(find.byTooltip(l10n.rc2Slower));
      await tester.pump();
      expect(c.settings.targetWpm, 110);
      expect(find.text(l10n.listenVoiceMaxWpm(135)), findsNothing);
      // Faster climbs back to the ceiling and no further.
      await tester.tap(find.byTooltip(l10n.rc2Faster));
      await tester.pump();
      expect(c.settings.targetWpm, 135);
      await tester.tap(find.byTooltip(l10n.rc2Faster));
      await tester.pump();
      expect(c.settings.targetWpm, 135);
      expect(find.text(l10n.listenVoiceMaxWpm(135)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no ceiling (system voices): the full range, no note', (
      tester,
    ) async {
      final c = await pump(tester, target: 450);
      expect(find.text('450'), findsOneWidget);
      expect(find.textContaining('words per minute'), findsNothing);
      await tester.tap(find.byTooltip(l10n.rc2Faster));
      await tester.pump();
      expect(c.settings.targetWpm, 475);
    });

    test('the note reads naturally in Turkish', () {
      final tr = lookupAppLocalizations(const Locale('tr'));
      expect(
        tr.listenVoiceMaxWpm(135),
        'Bu ses dakikada en fazla 135 kelime okuyabiliyor',
      );
    });
  });
}
