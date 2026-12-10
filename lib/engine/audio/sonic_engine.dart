import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../../models/app_settings.dart';
import 'wav.dart';

/// True under `flutter test`, where there is no audio backend to init.
bool get _inFlutterTest =>
    !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

/// Whether [SonicEngine] would actually make a sound under [s] — i.e. whether
/// it's worth holding the audio device at all.
///
/// Audio mode narrates, so its cursor advances once per spoken word: a
/// per-word click there would fire over the speech, and is never wanted. That
/// leaves the noise bed as audio mode's only reason to hold the device.
bool needsSonicEngine(AppSettings s) =>
    s.noiseType != NoiseType.off ||
    (s.clicksEnabled && s.readingMode != ReaderMode.audio);

/// Optional audio layer for the reader: a per-word transition click and a
/// looping noise bed. Entirely fail-soft — any audio error is swallowed so
/// it can never interrupt reading.
///
/// Initialize this ONLY when it will actually make a sound, and [release] it
/// as soon as it won't. SoLoud starts a CoreAudio output unit on init and
/// keeps it running (its own idle auto-stop only fires when a voice is
/// explicitly stopped, never when one simply ends), and on iOS a running
/// output unit is what tells the system the app is playing — a silent engine
/// left initialized pins the lock-screen button to "playing" for the whole
/// session, no matter what the app publishes as its playback rate.
class SonicEngine {
  bool _initialized = false;
  bool _initFailed = false;

  AudioSource? _click;
  final Map<NoiseType, AudioSource> _noiseSources = {};

  SoundHandle? _noiseHandle;
  NoiseType _currentNoise = NoiseType.off;

  SoLoud get _soloud => SoLoud.instance;

  /// The init in flight, if any. Concurrent [ensureInitialized] calls share
  /// it, and [release] waits for it — otherwise a release that lands mid-
  /// init would find `_initialized` still false, return early, and the init
  /// would then complete and hold the device with nobody left to free it.
  Future<void>? _initFuture;

  Future<void> ensureInitialized() {
    if (_initialized || _initFailed) return Future.value();
    return _initFuture ??= _init().whenComplete(() => _initFuture = null);
  }

  Future<void> _init() async {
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

  /// Stops the noise bed and hands the audio device back to the OS.
  ///
  /// Sources are owned by the SoLoud instance and are invalid once it is torn
  /// down, so they're dropped here and reloaded by the next
  /// [ensureInitialized]. `_initFailed` is deliberately NOT reset — a backend
  /// that failed once shouldn't be retried on every release/acquire cycle.
  Future<void> release() async {
    final pendingInit = _initFuture;
    if (pendingInit != null) await pendingInit;
    await _stopNoise();
    _currentNoise = NoiseType.off;
    _click = null;
    _noiseSources.clear();
    if (!_initialized) return;
    _initialized = false;
    try {
      if (_soloud.isInitialized) _soloud.deinit();
    } catch (e) {
      if (kDebugMode) debugPrint('SonicEngine release failed: $e');
    }
  }

  Future<void> dispose() => release();
}
