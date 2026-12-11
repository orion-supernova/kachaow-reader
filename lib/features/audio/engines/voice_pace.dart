import 'dart:math' as math;

import '../speech_rate.dart';
import 'sherpa_tts_isolate.dart';

/// How fast an on-device voice model can talk, and how its pace follows the
/// `speed` it is asked for.
///
/// The models take a length scale ("speed"); past a point they stop
/// speeding up cleanly and start swallowing syllables and whole words. The
/// limits below were measured (Dec 2026, sherpa-onnx 1.13.4, the catalog's
/// int8 models) by synthesizing book sentences at rising speeds and
/// transcribing them back with a speech recognizer: the share of words
/// recovered held steady up to about 1.25-1.3x and then fell off a cliff
/// (Supertonic: ~95% at 1.25x, ~80% at 1.5x, ~20% at 1.75x and ~15% at
/// 2.5x, the speed 450 WPM used to ask for; Kokoro and Piper degrade the
/// same way, Piper Turkish from 1.3x). [maxSpeed] stays below that cliff.
///
/// The heard pace isn't linear in `speed` either (Piper barely speeds up:
/// 1.3x speed is only ~1.15x the words), so it is modelled as
/// `wpm = naturalWpm * speed ^ paceExponent`, fitted on the same runs with
/// the app's pauses between sentences included.
///
/// System voices have their own limits and are not governed by this.
class VoicePace {
  const VoicePace({
    required this.naturalWpm,
    required this.maxSpeed,
    this.paceExponent = 1,
  });

  /// Words per minute at speed 1, pauses between sentences included (the
  /// pace a listener actually hears).
  final double naturalWpm;

  /// Fastest speed the model still renders every word at.
  final double maxSpeed;

  /// How the heard pace follows the speed (see the class docs).
  final double paceExponent;

  /// Slowest speed asked of a model (slower just drags the vowels).
  static const double minSpeed = 0.5;

  /// The pace heard at model [speed].
  double wpmAt(double speed) => naturalWpm * math.pow(speed, paceExponent);

  /// The model speed for the narrator's engine-neutral [rate]
  /// (`wpm / 350`), so a WPM setting sounds like that many words a minute.
  double speedForRate(double rate) {
    final wpm = rate * kReferenceWpm;
    if (wpm <= 0) return minSpeed;
    final speed = math.pow(wpm / naturalWpm, 1 / paceExponent).toDouble();
    return speed.clamp(minSpeed, maxSpeed).toDouble();
  }

  /// The fastest pace this voice reads at cleanly, rounded down to a
  /// multiple of 5.
  int get maxWpm => (wpmAt(maxSpeed) / 5).floor() * 5;
}

/// The pace profile of [family] speaking language [lang] (a bare code).
/// Turkish words are long (agglutination), so the same voice says fewer of
/// them a minute than English words — the same speech, counted in words.
VoicePace voicePaceFor(SherpaFamily family, String lang) {
  final tr = lang.toLowerCase() == 'tr';
  return switch (family) {
    // Measured 111 WPM (TR) / 174 WPM (EN) at speed 1.
    SherpaFamily.supertonic => VoicePace(
      naturalWpm: tr ? 111 : 174,
      paceExponent: 0.93,
      maxSpeed: 1.25,
    ),
    // English only in the catalog; 186 WPM at speed 1.
    SherpaFamily.kokoro => const VoicePace(
      naturalWpm: 186,
      paceExponent: 0.64,
      maxSpeed: 1.3,
    ),
    // Piper: 131 WPM (TR) / 207 WPM (EN) at speed 1; Turkish voices start
    // dropping words from 1.3x.
    SherpaFamily.vits => VoicePace(
      naturalWpm: tr ? 131 : 207,
      paceExponent: tr ? 0.6 : 0.52,
      maxSpeed: 1.2,
    ),
  };
}

/// The bare language code of [locale] ('tr-TR' → 'tr').
String bareLanguage(String locale) =>
    locale.split(RegExp('[-_]')).first.toLowerCase();

/// The language Supertonic is told to speak for a book in [locale]. A book
/// in a language the model doesn't know reads as English rather than
/// failing.
String supertonicLanguage(SherpaModelSpec spec, String locale) {
  final lang = spec.lang ?? bareLanguage(locale);
  return kSupertonic3Languages.contains(lang) ? lang : 'en';
}

/// The language [spec]'s voice reads in, for a book in [locale].
String voiceLanguage(SherpaModelSpec spec, String locale) {
  switch (spec.family) {
    case SherpaFamily.supertonic:
      return supertonicLanguage(spec, locale);
    case SherpaFamily.kokoro:
      return 'en'; // the catalog's Kokoro voices are English
    case SherpaFamily.vits:
      // The Piper voice id names it: '.../tr_TR-fahrettin-medium.onnx'.
      final name = (spec.files['model'] ?? '').split('/').last;
      final m = RegExp(r'^([a-z]{2,3})_').firstMatch(name);
      return m?.group(1) ?? bareLanguage(locale);
  }
}
