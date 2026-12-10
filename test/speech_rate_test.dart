import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/audio/speech_rate.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';

/// WPM → native rate calibration: the same WPM must sound the same on iOS
/// (non-linear AVSpeechUtterance.rate), Android (linear setSpeechRate) and
/// the neural voices.
void main() {
  /// The pace (WPM) a native iOS rate produces for a voice whose natural
  /// pace is [natural] — the forward model of the measured curve.
  double iosWpm(double nativeRate, {double natural = kIosNaturalWpm}) =>
      iosMultiplierForNativeRate(nativeRate) * natural;

  double androidWpm(double nativeRate, {double natural = kAndroidNaturalWpm}) =>
      nativeRate * natural;

  test('the neutral rate is WPM / 350 (0.5 = 175 wpm)', () {
    expect(speechRateForWpm(175), 0.5);
    expect(speechRateForWpm(350), 1.0);
  });

  test(
    'iOS: 0.5 is the voice\'s natural pace and the curve inverts exactly',
    () {
      expect(
        iosNativeRate(speechRateForWpm(kIosNaturalWpm)),
        closeTo(0.5, 1e-9),
      );
      for (var r = 0.0; r <= 1.0; r += 0.05) {
        final m = iosMultiplierForNativeRate(r);
        final back = iosNativeRate(m * kIosNaturalWpm / kReferenceWpm);
        expect(back, closeTo(r, 1e-9), reason: 'rate $r');
      }
    },
  );

  test(
    'iOS: native rate is monotonic in WPM and clamps at the voice limits',
    () {
      var last = -1.0;
      for (var wpm = 60; wpm <= 1000; wpm += 10) {
        final r = iosNativeRate(speechRateForWpm(wpm));
        expect(r, greaterThanOrEqualTo(last));
        expect(r, inInclusiveRange(0.0, 1.0));
        last = r;
      }
      expect(iosNativeRate(speechRateForWpm(40)), 0.0);
      expect(iosNativeRate(speechRateForWpm(5000)), 1.0);
    },
  );

  test('the same WPM sounds the same on iOS, Android and neural', () {
    for (final wpm in [150, 200, 250, 300, 400, 500]) {
      final rate = speechRateForWpm(wpm);
      final ios = iosWpm(iosNativeRate(rate));
      final android = androidWpm(androidNativeRate(rate));
      final neural = neuralSpeed(rate) * kNeuralNaturalWpm;
      expect(ios, closeTo(wpm, wpm * 0.01), reason: 'iOS at $wpm');
      expect(android, closeTo(wpm, wpm * 0.01), reason: 'Android at $wpm');
      expect(neural, closeTo(wpm, wpm * 0.01), reason: 'neural at $wpm');
    }
  });

  test('REGRESSION: the old wpm/350 mapping is gone (250 wpm was ~440 wpm on '
      'iOS and ~125 wpm on Android)', () {
    final rate = speechRateForWpm(250);
    // Old: AVSpeech rate 0.714 → ~2.2× → ~450 WPM.
    expect(iosNativeRate(rate), lessThan(0.6));
    // Old: setSpeechRate(0.714) → slower than normal.
    expect(androidNativeRate(rate), greaterThan(1.3));
  });

  test('a measured natural pace shifts the mapping for that voice', () {
    final rate = speechRateForWpm(200);
    // A slow premium voice (170 WPM at 0.5) needs a higher native rate.
    expect(
      iosNativeRate(rate, naturalWpm: 170),
      greaterThan(iosNativeRate(rate)),
    );
    expect(
      iosWpm(iosNativeRate(rate, naturalWpm: 170), natural: 170),
      closeTo(200, 2),
    );
    expect(androidNativeRate(rate, naturalWpm: 200), closeTo(1.0, 1e-9));
  });

  test('measurements outside a sane window are rejected', () {
    expect(wpmFromMeasurement(words: 40, seconds: 12), closeTo(200, 1e-9));
    expect(wpmFromMeasurement(words: 40, seconds: 0.1), isNull);
    expect(wpmFromMeasurement(words: 40, seconds: 1), isNull); // 2400 wpm
    expect(wpmFromMeasurement(words: 0, seconds: 10), isNull);
    expect(kCalibrationWords, greaterThan(30));
  });

  test('PaceCalibration keys per platform and voice, and reports changes', () {
    Map<String, double>? saved;
    final c = PaceCalibration(onChanged: (all) => saved = all);
    final key = PaceCalibration.keyFor('apple', 'com.apple.voice.Ava', 'en');
    expect(c.naturalWpm(key), isNull);
    c.record(key, 181);
    expect(c.naturalWpm(key), 181);
    expect(saved, {key: 181});
    expect(PaceCalibration.keyFor('android', null, 'en'), 'android|default:en');
  });

  group('SystemSpeechEngine', () {
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('uses the measured pace for the resolved voice', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calibration = PaceCalibration();
      final engine = SystemSpeechEngine(
        tts: TtsService(),
        selectedVoiceId: () => null,
        calibration: calibration,
      );
      final rate = speechRateForWpm(172);
      expect(engine.nativeRateFor(rate), closeTo(1.0, 1e-9));
      calibration.record(PaceCalibration.keyFor('android', null, 'en'), 215);
      expect(engine.nativeRateFor(rate), closeTo(172 / 215, 1e-9));
    });

    test('maps through the iOS curve on Apple platforms', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final engine = SystemSpeechEngine(
        tts: TtsService(),
        selectedVoiceId: () => null,
      );
      expect(
        engine.nativeRateFor(speechRateForWpm(kIosNaturalWpm)),
        closeTo(0.5, 1e-9),
      );
    });
  });
}
