import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../../models/app_settings.dart';
import 'wav.dart';

/// True under `flutter test`, where there is no audio backend to init.
bool get _inFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// Optional audio layer for the reader: a per-word transition click and a
/// looping noise bed. Entirely fail-soft — any audio error is swallowed so
/// it can never interrupt reading. SoLoud is a process-wide singleton, so
/// this engine only manages its own noise voice.
class SonicEngine {
  bool _initialized = false;
  bool _initFailed = false;

  AudioSource? _click;
  final Map<NoiseType, AudioSource> _noiseSources = {};

  SoundHandle? _noiseHandle;
  NoiseType _currentNoise = NoiseType.off;

  SoLoud get _soloud => SoLoud.instance;

  Future<void> ensureInitialized() async {
    if (_initialized || _initFailed) return;
    if (_inFlutterTest) {
      _initFailed = true; // no audio backend in the test host
      return;
    }
    try {
      if (!_soloud.isInitialized) {
        await _soloud.init();
      }
      _click = await _soloud.loadMem('kachow_click.wav', WavSynth.click());
      _noiseSources[NoiseType.white] = await _soloud.loadMem(
        'kachow_white.wav',
        WavSynth.whiteNoise(),
      );
      _noiseSources[NoiseType.pink] = await _soloud.loadMem(
        'kachow_pink.wav',
        WavSynth.pinkNoise(),
      );
      _noiseSources[NoiseType.brown] = await _soloud.loadMem(
        'kachow_brown.wav',
        WavSynth.brownNoise(),
      );
      _initialized = true;
    } catch (e) {
      _initFailed = true;
      if (kDebugMode) debugPrint('SonicEngine init failed: $e');
    }
  }

  /// Plays the transition click at [pitch] (relative play speed).
  void click(double pitch) {
    if (!_initialized) return;
    final source = _click;
    if (source == null) return;
    try {
      final handle = _soloud.play(source, volume: 0.7);
      _soloud.setRelativePlaySpeed(handle, pitch.clamp(0.5, 2.0));
    } catch (_) {}
  }

  /// Starts, swaps, or stops the looping noise bed to match [type].
  Future<void> setNoise(NoiseType type, double volume) async {
    if (!_initialized) return;
    if (type == _currentNoise) {
      setNoiseVolume(volume);
      return;
    }
    await _stopNoise();
    _currentNoise = type;
    if (type == NoiseType.off) return;
    final source = _noiseSources[type];
    if (source == null) return;
    try {
      _noiseHandle = _soloud.play(source, volume: volume, looping: true);
    } catch (_) {}
  }

  void setNoiseVolume(double volume) {
    final handle = _noiseHandle;
    if (handle == null) return;
    try {
      _soloud.setVolume(handle, volume.clamp(0.0, 1.0));
    } catch (_) {}
  }

  Future<void> _stopNoise() async {
    final handle = _noiseHandle;
    _noiseHandle = null;
    if (handle == null) return;
    try {
      await _soloud.stop(handle);
    } catch (_) {}
  }

  Future<void> dispose() async {
    await _stopNoise();
    _currentNoise = NoiseType.off;
  }
}
