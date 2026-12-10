import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers.dart';

/// Speech-rate calibration: turns the reader's WPM setting into each
/// engine's native rate so that a given WPM *sounds the same* on iOS,
/// Android and the neural voices. See docs/audio/speech_rate.md.
///
/// The narrator speaks in one engine-neutral unit, the **speech rate**:
/// `rate = wpm / kReferenceWpm`, i.e. 0.5 means "175 words per minute"
/// (the shared app convention, see `naturalSpeedForRate` in speech_engine).
/// Engines convert that to their own scale:
///
///  * iOS AVSpeechSynthesizer — `AVSpeechUtterance.rate` is NOT linear: 0.5
///    is the voice's natural pace, the lower half only slows to ~0.56×,
///    and the upper half climbs steeply to ~4×. [iosNativeRate] inverts the
///    measured curve ([kIosRateCurve]).
///  * Android TextToSpeech — `setSpeechRate` is a linear multiplier of the
///    voice's natural pace (1.0 = normal), see [androidNativeRate].
///  * Piper (neural) — `speed` is a linear multiplier of the model's natural
///    pace, see [neuralSpeed].
///
/// Each conversion also needs the voice's natural pace in WPM (its pace at
/// native "normal"). Defaults come from measurements ([kIosNaturalWpm] etc.);
/// [PaceCalibration] replaces them with a per-voice on-device measurement
/// when one is available.
const double kReferenceWpm = 350;

/// The narrator's engine-neutral speech rate for [wpm].
double speechRateForWpm(num wpm) => wpm / kReferenceWpm;

/// Natural pace (WPM) of iOS voices at `AVSpeechUtterance.rate == 0.5`.
/// Measured: 206 WPM for the compact en-US (Samantha) and en-GB (Daniel)
/// voices rendering a 77-word passage with `AVSpeechSynthesizer.write`.
const double kIosNaturalWpm = 206;

/// Natural pace (WPM) of Android voices at `setSpeechRate(1.0)`. Google's
/// speech services voices speak ~165–180 WPM; the on-device measurement
/// ([PaceCalibration]) replaces this for the actual installed engine.
const double kAndroidNaturalWpm = 172;

/// Natural pace (WPM) of the Piper voices at `speed == 1.0` (medium-quality
/// en_US models ~160–170 WPM).
const double kNeuralNaturalWpm = 165;

/// Measured iOS curve: `AVSpeechUtterance.rate` → pace multiplier relative
/// to the voice's pace at 0.5 (raw WPM ÷ 206). Plateaus in the measurement
/// (the compact voices quantize the rate) were dropped so the table is
/// strictly increasing and invertible.
const List<(double rate, double multiplier)> kIosRateCurve = [
  (0.00, 0.558),
  (0.10, 0.670),
  (0.25, 0.772),
  (0.30, 0.835),
  (0.40, 0.913),
  (0.50, 1.000),
  (0.55, 1.296),
  (0.60, 1.592),
  (0.65, 1.830),
  (0.70, 2.112),
  (0.75, 2.495),
  (0.80, 2.811),
  (0.85, 3.131),
  (0.90, 3.524),
  (1.00, 4.044),
];

/// Pace multiplier (relative to the voice's natural pace) that a speech
/// [rate] asks of a voice whose natural pace is [naturalWpm].
double paceMultiplier(double rate, double naturalWpm) =>
    rate * kReferenceWpm / naturalWpm;

/// `AVSpeechUtterance.rate` (0…1) for [rate], by inverting [kIosRateCurve]
/// with piecewise-linear interpolation. Out-of-range asks clamp to the
/// voice's limits (~0.56× … ~4×).
double iosNativeRate(double rate, {double naturalWpm = kIosNaturalWpm}) {
  final m = paceMultiplier(rate, naturalWpm);
  final curve = kIosRateCurve;
  if (m <= curve.first.$2) return curve.first.$1;
  if (m >= curve.last.$2) return curve.last.$1;
  for (var i = 1; i < curve.length; i++) {
    final (r1, m1) = curve[i];
    if (m <= m1) {
      final (r0, m0) = curve[i - 1];
      final t = (m - m0) / (m1 - m0);
      return r0 + (r1 - r0) * t;
    }
  }
  return curve.last.$1;
}

/// The pace multiplier an iOS native [nativeRate] produces (the forward
/// curve; used by tests and the docs table).
double iosMultiplierForNativeRate(double nativeRate) {
  final curve = kIosRateCurve;
  final r = nativeRate.clamp(0.0, 1.0);
  for (var i = 1; i < curve.length; i++) {
    final (r1, m1) = curve[i];
    if (r <= r1) {
      final (r0, m0) = curve[i - 1];
      final t = (r - r0) / (r1 - r0);
      return m0 + (m1 - m0) * t;
    }
  }
  return curve.last.$2;
}

/// Android `TextToSpeech.setSpeechRate` value for [rate]. Linear; clamped to
/// what the common engines render cleanly.
double androidNativeRate(
  double rate, {
  double naturalWpm = kAndroidNaturalWpm,
}) => paceMultiplier(rate, naturalWpm).clamp(0.3, 4.0);

/// Piper `speed` for [rate] (linear; clamped to the range the models stay
/// intelligible in).
double neuralSpeed(double rate, {double naturalWpm = kNeuralNaturalWpm}) =>
    paceMultiplier(rate, naturalWpm).clamp(0.5, 3.0);

/// Words per minute measured from a rendered utterance: [words] spoken over
/// [seconds] of speech (leading/trailing silence trimmed natively).
double? wpmFromMeasurement({required int words, required double seconds}) {
  if (words <= 0 || seconds <= 0.2 || seconds.isNaN) return null;
  final wpm = words / seconds * 60;
  // Reject absurd readings (a failed render, a truncated buffer).
  if (wpm < 80 || wpm > 400) return null;
  return wpm;
}

/// A neutral English passage for measuring a voice's natural pace.
/// Ordinary words, no numbers or abbreviations (those expand when spoken
/// and skew the count).
const String kCalibrationPassage =
    'The old keeper climbed the narrow stairs every evening, counting each '
    'step as his father had taught him. At the top he trimmed the wick, '
    'polished the glass, and watched the ships move slowly across the dark '
    'water toward the harbor lights.';

/// Word count of [kCalibrationPassage].
final int kCalibrationWords = kCalibrationPassage
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .length;

/// Per-voice natural-pace measurements, keyed by `platform|voice`. The
/// in-memory map is the source of truth for the session; persistence is the
/// host's concern ([load]/[dump]).
class PaceCalibration {
  PaceCalibration({this.onChanged});

  /// Called after each new measurement (the host persists the map).
  final void Function(Map<String, double> all)? onChanged;

  final Map<String, double> _wpm = {};

  static String keyFor(String platform, String? voiceId, String locale) =>
      '$platform|${voiceId ?? 'default:$locale'}';

  double? naturalWpm(String key) => _wpm[key];

  void record(String key, double wpm) {
    _wpm[key] = wpm;
    onChanged?.call(dump());
  }

  bool has(String key) => _wpm.containsKey(key);

  void load(Map<String, double> values) => _wpm.addAll(values);

  Map<String, double> dump() => Map.unmodifiable(_wpm);
}

/// SharedPreferences key holding the measured natural paces (JSON map).
const String kPaceCalibrationPrefsKey = 'au4.paceCalibration.v1';

/// The app-wide pace calibration, persisted so each voice is measured once
/// per install. Without SharedPreferences (some tests) it stays in memory.
final paceCalibrationProvider = Provider<PaceCalibration>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.watch(sharedPrefsProvider);
  } catch (_) {
    prefs = null; // not overridden (tests): in-memory only
  }
  final calibration = PaceCalibration(
    onChanged: prefs == null
        ? null
        : (all) => prefs!.setString(kPaceCalibrationPrefsKey, jsonEncode(all)),
  );
  try {
    final raw = prefs?.getString(kPaceCalibrationPrefsKey);
    if (raw != null) {
      final decoded = (jsonDecode(raw) as Map).cast<String, Object?>();
      calibration.load({
        for (final e in decoded.entries)
          if (e.value is num) e.key: (e.value as num).toDouble(),
      });
    }
  } catch (_) {
    // A corrupt entry just means re-measuring.
  }
  return calibration;
});
