import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../providers.dart';
import '../engines/advanced_voices.dart';
import '../engines/sherpa_tts_isolate.dart';
import '../engines/voice_pace.dart';

/// How well an on-device voice keeps up with reading aloud on this phone.
enum VoiceSpeedVerdict {
  /// Comfortably faster than playback: no gaps, room for faster reading.
  great,

  /// Keeps up at normal pace, with little to spare.
  ok,

  /// Slower than (or barely as fast as) playback: pauses between sentences.
  tooSlow,
}

/// Real-time factor (seconds of work per second of audio) at or below which
/// a voice runs great. The narrator prefetches two sentences, so anything
/// comfortably under 1 plays without gaps.
const double kSpeedGreatMaxRtf = 0.5;

/// Above this the voice can't stay ahead of playback in practice: the
/// measurement is one warm sentence on an idle phone, and real reading adds
/// heat, other apps and faster speeds on top.
const double kSpeedOkMaxRtf = 0.85;

/// Classifies a measured real-time factor.
VoiceSpeedVerdict classifyRtf(double rtf) {
  if (rtf.isNaN || rtf <= 0) return VoiceSpeedVerdict.tooSlow;
  if (rtf <= kSpeedGreatMaxRtf) return VoiceSpeedVerdict.great;
  if (rtf <= kSpeedOkMaxRtf) return VoiceSpeedVerdict.ok;
  return VoiceSpeedVerdict.tooSlow;
}

/// One measurement of one voice on one device.
@immutable
class VoiceSpeedResult {
  const VoiceSpeedResult({
    required this.voiceId,
    required this.rtf,
    required this.measuredAt,
    required this.device,
  });

  final String voiceId;

  /// Synthesis time divided by audio duration (lower is faster).
  final double rtf;
  final DateTime measuredAt;

  /// [deviceFingerprint] at measuring time. A result restored from a
  /// backup onto another phone doesn't match and is ignored.
  final String device;

  VoiceSpeedVerdict get verdict => classifyRtf(rtf);

  Map<String, Object?> toJson() => {
    'voice': voiceId,
    'rtf': rtf,
    'at': measuredAt.toUtc().toIso8601String(),
    'device': device,
  };

  static VoiceSpeedResult? fromJson(Object? json) {
    if (json is! Map) return null;
    final voice = json['voice'];
    final rtf = json['rtf'];
    final at = DateTime.tryParse('${json['at']}');
    final device = json['device'];
    if (voice is! String || rtf is! num || at == null || device is! String) {
      return null;
    }
    return VoiceSpeedResult(
      voiceId: voice,
      rtf: rtf.toDouble(),
      measuredAt: at,
      device: device,
    );
  }
}

/// Identifies this phone well enough to tell a restored backup apart: OS,
/// OS version and core count. An OS update changes it too, which simply
/// asks for a fresh measurement (speed can change with the OS).
String deviceFingerprint() =>
    '${Platform.operatingSystem}|${Platform.operatingSystemVersion}|'
    '${Platform.numberOfProcessors}';

/// What a benchmark measured: wall time for [audioSeconds] of speech.
typedef SpeedSample = ({Duration elapsed, double audioSeconds});

/// Times synthesis of [text] with [spec]; injectable for tests.
typedef SpeedBenchmark =
    Future<SpeedSample> Function(
      SherpaModelSpec spec,
      String text,
      String? lang,
    );

/// The sample read for the check: about six seconds of ordinary prose, long
/// enough that per-call overhead doesn't dominate, short enough to finish
/// quickly even on a slow phone.
String speedCheckText(String lang) => lang == 'tr'
    ? 'Sabah sisi yavaşça dağılırken küçük liman uyanmaya başladı. '
          'Balıkçılar ağlarını topluyor, martılar iskelenin üstünde dönüyordu.'
    : 'As the morning fog slowly lifted, the little harbour began to wake. '
          'Fishermen gathered their nets while gulls circled over the pier.';

/// The real benchmark: a private synthesis isolate, one untimed warm-up
/// (the first inference pays for graph setup), then one timed sentence.
/// The isolate and its model are freed afterwards.
Future<SpeedSample> runSherpaSpeedBenchmark(
  SherpaModelSpec spec,
  String text,
  String? lang,
) async {
  final isolate = await SherpaTtsIsolate.spawn();
  try {
    await isolate.load(spec);
    await isolate.generate(
      text: lang == 'tr' ? 'Merhaba.' : 'Hello.',
      speed: 1,
      sid: spec.sid,
      lang: lang,
      numSteps: spec.numSteps,
    );
    final watch = Stopwatch()..start();
    final out = await isolate.generate(
      text: text,
      speed: 1,
      sid: spec.sid,
      lang: lang,
      numSteps: spec.numSteps,
    );
    watch.stop();
    final seconds = out.sampleRate > 0
        ? out.samples.length / out.sampleRate
        : 0.0;
    return (elapsed: watch.elapsed, audioSeconds: seconds);
  } finally {
    isolate.dispose();
  }
}

/// Measures how fast each Advanced voice runs on this phone and remembers
/// the answer per voice and device, so the voice settings can recommend
/// (or gently warn about) a model.
class VoiceSpeedCheckStore extends ChangeNotifier {
  VoiceSpeedCheckStore({
    required SharedPreferences prefs,
    SpeedBenchmark? benchmark,
    String Function()? device,
    this.timeout = const Duration(seconds: 90),
  }) : _prefs = prefs,
       _benchmark = benchmark ?? runSherpaSpeedBenchmark,
       _device = (device ?? deviceFingerprint)();

  static const String _keyPrefix = 'vinfraSpeedCheck.';

  /// Recorded when the timed sentence doesn't finish within [timeout].
  static const double _timedOutRtf = 10;

  final SharedPreferences _prefs;
  final SpeedBenchmark _benchmark;
  final String _device;

  /// A synthesis this slow is treated as "too slow" without waiting more.
  final Duration timeout;

  final Set<String> _running = {};
  final Set<String> _failed = {};

  /// The stored result for [voiceId] on this device, if any.
  VoiceSpeedResult? resultFor(String voiceId) {
    final raw = _prefs.getString('$_keyPrefix$voiceId');
    if (raw == null) return null;
    try {
      final r = VoiceSpeedResult.fromJson(jsonDecode(raw));
      return r != null && r.device == _device ? r : null;
    } catch (_) {
      return null;
    }
  }

  /// The most recent result for any voice of [modelId] (speakers of one
  /// model run at the same speed, so one measurement speaks for all).
  VoiceSpeedResult? resultForModel(String modelId) {
    VoiceSpeedResult? best;
    for (final v in kAdvancedVoices.where((v) => v.modelId == modelId)) {
      final r = resultFor(v.id);
      if (r != null &&
          (best == null || r.measuredAt.isAfter(best.measuredAt))) {
        best = r;
      }
    }
    return best;
  }

  bool isRunning(String modelId) => _running.contains(modelId);

  /// The last check of [modelId] couldn't run (not "too slow": broken).
  bool hasFailed(String modelId) => _failed.contains(modelId);

  /// Times [voice] (its model must be on disk, [spec] from the voice
  /// store) reading in [localeCode]'s language and stores the result. One
  /// check per model at a time; returns null when it couldn't run.
  Future<VoiceSpeedResult?> check(
    AdvancedVoice voice,
    SherpaModelSpec spec, {
    required String localeCode,
  }) async {
    final modelId = voice.modelId;
    if (_running.contains(modelId)) return null;
    _running.add(modelId);
    _failed.remove(modelId);
    notifyListeners();
    try {
      final lang = voiceLanguage(spec, localeCode);
      final passLang = spec.family == SherpaFamily.supertonic ? lang : null;
      double rtf;
      try {
        final sample = await _benchmark(
          spec,
          speedCheckText(lang),
          passLang,
        ).timeout(timeout);
        if (sample.audioSeconds <= 0) {
          throw StateError('the voice produced no audio');
        }
        rtf = sample.elapsed.inMicroseconds / 1e6 / sample.audioSeconds;
      } on TimeoutException {
        // Not even one sentence in [timeout]: unambiguously too slow.
        rtf = _timedOutRtf;
      }
      final result = VoiceSpeedResult(
        voiceId: voice.id,
        rtf: rtf,
        measuredAt: DateTime.now(),
        device: _device,
      );
      await _prefs.setString(
        '$_keyPrefix${voice.id}',
        jsonEncode(result.toJson()),
      );
      return result;
    } catch (e) {
      debugPrint('Voice speed check of ${voice.id} failed: $e');
      _failed.add(modelId);
      return null;
    } finally {
      _running.remove(modelId);
      notifyListeners();
    }
  }
}

final voiceSpeedCheckProvider = ChangeNotifierProvider<VoiceSpeedCheckStore>(
  (ref) => VoiceSpeedCheckStore(prefs: ref.watch(sharedPrefsProvider)),
);
