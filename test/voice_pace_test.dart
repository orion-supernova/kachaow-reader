import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/engines/sherpa_tts_isolate.dart';
import 'package:kachaow_reader/features/audio/engines/voice_pace.dart';
import 'package:kachaow_reader/features/audio/speech_rate.dart';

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
}
