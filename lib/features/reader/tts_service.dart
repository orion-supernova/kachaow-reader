import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Platform-agnostic TTS service using method channels
class TtsService {
  static const MethodChannel _channel = MethodChannel('ka_chow_reader/tts');
  
  bool _isInitialized = false;
  bool _isSpeaking = false;
  bool _speakLock = false;  // Reentrancy guard for speak()
  double _speechRate = 1.0;
  double _pitch = 1.0;
  double _volume = 1.0;
  String? _currentLanguage;
  String? _currentVoiceId;
  List<TtsVoice> _availableVoices = [];
  List<String> _availableLanguages = [];
  
  // Stream controllers for events
  final _onStartController = StreamController<int?>.broadcast();
  final _onFinishController = StreamController<int?>.broadcast();
  final _onPauseController = StreamController<void>.broadcast();
  final _onResumeController = StreamController<void>.broadcast();
  final _onWordBoundaryController = StreamController<TtsWordBoundary>.broadcast();
  final _onErrorController = StreamController<String>.broadcast();
  final _onRemoteCommandController = StreamController<String>.broadcast();
  final _onInterruptionController = StreamController<TtsInterruption>.broadcast();

  Stream<int?> get onStart => _onStartController.stream;
  Stream<int?> get onFinish => _onFinishController.stream;
  Stream<void> get onPause => _onPauseController.stream;
  Stream<void> get onResume => _onResumeController.stream;
  Stream<TtsWordBoundary> get onWordBoundary => _onWordBoundaryController.stream;
  Stream<String> get onError => _onErrorController.stream;

  /// Lock-screen / headset transport commands: play, pause, toggle, next,
  /// previous (iOS Now Playing).
  Stream<String> get onRemoteCommand => _onRemoteCommandController.stream;

  /// Audio session interruptions (calls, Siri). Playback should pause on
  /// `began` and may resume when `ended` carries `shouldResume`.
  Stream<TtsInterruption> get onInterruption => _onInterruptionController.stream;
  
  bool get isInitialized => _isInitialized;
  bool get isSpeaking => _isSpeaking;
  double get speechRate => _speechRate;
  double get pitch => _pitch;
  double get volume => _volume;
  String? get currentLanguage => _currentLanguage;
  String? get currentVoiceId => _currentVoiceId;
  List<TtsVoice> get availableVoices => _availableVoices;
  List<String> get availableLanguages => _availableLanguages;
  
  /// Initialize the TTS engine
  Future<bool> initialize() async {
    try {
      final result = await _channel.invokeMethod<bool>('initialize');
      _isInitialized = result ?? false;
      if (_isInitialized) {
        await _loadAvailableLanguages();
        await _loadAvailableVoices();
        _setupEventListeners();
      }
      return _isInitialized;
    } catch (e) {
      debugPrint('TTS initialization failed: $e');
      _isInitialized = false;
      return false;
    }
  }
  
  void _setupEventListeners() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onStart':
          _isSpeaking = true;
          final args = call.arguments as Map<dynamic, dynamic>?;
          _onStartController.add(args?['requestId'] as int?);
          break;
        case 'onFinish':
          _isSpeaking = false;
          final args = call.arguments as Map<dynamic, dynamic>?;
          _onFinishController.add(args?['requestId'] as int?);
          break;
        case 'onPause':
          _isSpeaking = false;
          _onPauseController.add(null);
          break;
        case 'onResume':
          _isSpeaking = true;
          _onResumeController.add(null);
          break;
        case 'onWordBoundary':
          final args = call.arguments as Map<dynamic, dynamic>?;
          if (args != null) {
            _onWordBoundaryController.add(TtsWordBoundary(
              start: args['start'] as int,
              end: args['end'] as int,
              text: args['text'] as String,
              requestId: args['requestId'] as int?,
            ));
          }
          break;
        case 'onError':
          _isSpeaking = false;
          _onErrorController.add(call.arguments as String? ?? 'Unknown error');
          break;
        case 'onRemoteCommand':
          final args = call.arguments as Map<dynamic, dynamic>?;
          final command = args?['command'] as String?;
          if (command != null) _onRemoteCommandController.add(command);
          break;
        case 'onInterruption':
          final args = call.arguments as Map<dynamic, dynamic>?;
          if (args != null) {
            _isSpeaking = false;
            _onInterruptionController.add(TtsInterruption(
              began: args['type'] == 'began',
              shouldResume: args['shouldResume'] as bool? ?? false,
            ));
          }
          break;
      }
    });
  }
  
  Future<void> _loadAvailableLanguages() async {
    try {
      final languages = await _channel.invokeMethod<List<dynamic>>('getAvailableLanguages');
      _availableLanguages = languages?.cast<String>() ?? [];
    } catch (e) {
      debugPrint('Failed to load languages: $e');
    }
  }
  
  Future<void> _loadAvailableVoices({String? language}) async {
    try {
      final voices = await _channel.invokeMethod<List<dynamic>>('getVoices', {
        'language': language,
      });
      _availableVoices = voices?.map((v) => TtsVoice.fromMap(v as Map<dynamic, dynamic>)).toList() ?? [];
    } catch (e) {
      debugPrint('Failed to load voices: $e');
    }
  }
  
  /// Speak text with optional parameters
  Future<bool> speak({
    required String text,
    String? language,
    String? voiceId,
    double? rate,
    double? pitch,
    double? volume,
    int? requestId,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }
    if (!_isInitialized) return false;

    // Reentrancy guard: prevent concurrent speak() calls
    if (_speakLock) {
      debugPrint('TTS speak called while already speaking, ignoring');
      return false;
    }

    try {
      _speakLock = true;
      final result = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'language': language ?? _currentLanguage,
        'voiceId': voiceId ?? _currentVoiceId,
        'rate': rate ?? _speechRate,
        'pitch': pitch ?? _pitch,
        'volume': volume ?? _volume,
        'requestId': requestId,
      });

      if (result == true) {
        _isSpeaking = true;
        if (language != null) _currentLanguage = language;
        if (voiceId != null) _currentVoiceId = voiceId;
        if (rate != null) _speechRate = rate;
        if (pitch != null) _pitch = pitch;
        if (volume != null) _volume = volume;
      }
      return result ?? false;
    } catch (e) {
      debugPrint('TTS speak failed: $e');
      return false;
    } finally {
      _speakLock = false;
    }
  }
  
  /// Stop speaking
  Future<bool> stop() async {
    try {
      final result = await _channel.invokeMethod<bool>('stop');
      if (result == true) _isSpeaking = false;
      return result ?? false;
    } catch (e) {
      debugPrint('TTS stop failed: $e');
      return false;
    }
  }
  
  /// Pause speaking (Android 24+)
  Future<bool> pause() async {
    try {
      return await _channel.invokeMethod<bool>('pause') ?? false;
    } catch (e) {
      debugPrint('TTS pause failed: $e');
      return false;
    }
  }
  
  /// Resume speaking
  Future<bool> resume() async {
    try {
      return await _channel.invokeMethod<bool>('resume') ?? false;
    } catch (e) {
      debugPrint('TTS resume failed: $e');
      return false;
    }
  }
  
  /// Set language
  Future<bool> setLanguage(String language) async {
    try {
      final result = await _channel.invokeMethod<bool>('setLanguage', {
        'language': language,
      });
      if (result == true) {
        _currentLanguage = language;
        await _loadAvailableVoices(language: language);
      }
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setLanguage failed: $e');
      return false;
    }
  }
  
  /// Set voice
  Future<bool> setVoice(String voiceId) async {
    try {
      final result = await _channel.invokeMethod<bool>('setVoice', {
        'voiceId': voiceId,
      });
      if (result == true) _currentVoiceId = voiceId;
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setVoice failed: $e');
      return false;
    }
  }
  
  /// Set speech rate (0.0 to 2.0 typically)
  Future<bool> setSpeechRate(double rate) async {
    try {
      final result = await _channel.invokeMethod<bool>('setSpeechRate', {
        'rate': rate.clamp(0.1, 3.0),
      });
      if (result == true) _speechRate = rate.clamp(0.1, 3.0);
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setSpeechRate failed: $e');
      return false;
    }
  }
  
  /// Set pitch (0.5 to 2.0 typically)
  Future<bool> setPitch(double pitch) async {
    try {
      final result = await _channel.invokeMethod<bool>('setPitch', {
        'pitch': pitch.clamp(0.1, 3.0),
      });
      if (result == true) _pitch = pitch.clamp(0.1, 3.0);
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setPitch failed: $e');
      return false;
    }
  }
  
  /// Set volume (0.0 to 1.0)
  Future<bool> setVolume(double volume) async {
    try {
      final result = await _channel.invokeMethod<bool>('setVolume', {
        'volume': volume.clamp(0.0, 1.0),
      });
      if (result == true) _volume = volume.clamp(0.0, 1.0);
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setVolume failed: $e');
      return false;
    }
  }
  
  /// Get available languages
  Future<List<String>> getAvailableLanguages() async {
    await _loadAvailableLanguages();
    return _availableLanguages;
  }
  
  /// Get available voices
  Future<List<TtsVoice>> getVoices({String? language}) async {
    await _loadAvailableVoices(language: language);
    return _availableVoices;
  }
  
  /// Renders [text] silently at the platform's native normal rate (iOS
  /// `AVSpeechUtterance.rate` 0.5, Android `setSpeechRate(1.0)`) and returns
  /// the seconds of speech (silence trimmed), or null when the platform
  /// can't measure. Feeds the per-voice pace calibration
  /// (lib/features/audio/speech_rate.dart).
  Future<double?> measureSpeechSeconds({
    required String text,
    required String language,
    String? voiceId,
  }) async {
    if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return null;
    try {
      final result = await _channel.invokeMethod<Object?>('measureSpeech', {
        'text': text,
        'language': language,
        'voiceId': voiceId,
      });
      return result is num ? result.toDouble() : null;
    } catch (e) {
      debugPrint('TTS measureSpeech failed: $e');
      return null;
    }
  }

  /// iOS only: Now Playing methods are silent no-ops elsewhere (the Android
  /// plugin answers notImplemented; media-session support can come later).
  bool get _supportsNowPlaying => !kIsWeb && Platform.isIOS;

  /// Publish lock-screen metadata and take the remote transport commands.
  Future<void> configureNowPlaying({
    required String title,
    required String author,
    String? coverPath,
    required double durationSec,
    required double positionSec,
  }) async {
    if (!_supportsNowPlaying) return;
    try {
      await _channel.invokeMethod('configureNowPlaying', {
        'title': title,
        'author': author,
        'coverPath': coverPath,
        'durationSec': durationSec,
        'positionSec': positionSec,
      });
    } catch (e) {
      debugPrint('TTS configureNowPlaying failed: $e');
    }
  }

  /// Refresh the lock-screen position/state readout. [chapter] (when
  /// given) becomes the card's title with the book as album.
  Future<void> updateNowPlaying({
    double? positionSec,
    double? durationSec,
    bool? isPlaying,
    String? chapter,
  }) async {
    if (!_supportsNowPlaying) return;
    try {
      await _channel.invokeMethod('updateNowPlaying', {
        'positionSec': positionSec,
        'durationSec': durationSec,
        'isPlaying': isPlaying,
        'chapter': ?chapter,
      });
    } catch (e) {
      debugPrint('TTS updateNowPlaying failed: $e');
    }
  }

  /// Drop the lock-screen card and release the transport commands.
  Future<void> clearNowPlaying() async {
    if (!_supportsNowPlaying) return;
    try {
      await _channel.invokeMethod('clearNowPlaying');
    } catch (e) {
      debugPrint('TTS clearNowPlaying failed: $e');
    }
  }

  /// Shutdown TTS engine
  Future<void> shutdown() async {
    _isInitialized = false;
    _isSpeaking = false;
    // Fired unawaited from dispose(): an unguarded failure here (no native
    // plugin on Linux/Windows/web, or an engine already torn down) would
    // surface as an unhandled async error after the provider is gone.
    try {
      await _channel.invokeMethod('shutdown');
    } catch (e) {
      debugPrint('TTS shutdown failed: $e');
    }
  }
  
  void dispose() {
    _onStartController.close();
    _onFinishController.close();
    _onPauseController.close();
    _onResumeController.close();
    _onWordBoundaryController.close();
    _onErrorController.close();
    _onRemoteCommandController.close();
    _onInterruptionController.close();
    shutdown();
  }
}

/// Represents a TTS voice
class TtsVoice {
  final String id;
  final String name;
  final String language;
  final String locale;
  final bool isNetwork;
  final String gender;

  /// 'default' | 'enhanced' | 'premium' (iOS voice tiers).
  final String quality;

  TtsVoice({
    required this.id,
    required this.name,
    required this.language,
    required this.locale,
    this.isNetwork = false,
    this.gender = 'unknown',
    this.quality = 'default',
  });
  
  factory TtsVoice.fromMap(Map<dynamic, dynamic> map) {
    return TtsVoice(
      id: map['id'] as String,
      name: map['name'] as String,
      language: map['language'] as String,
      locale: map['locale'] as String,
      isNetwork: map['isNetwork'] as bool? ?? false,
      gender: map['gender'] as String? ?? 'unknown',
      quality: map['quality'] as String? ?? 'default',
    );
  }
  
  @override
  String toString() => '$name ($language)';
}

/// An audio-session interruption (phone call, Siri, another app's audio).
class TtsInterruption {
  const TtsInterruption({required this.began, this.shouldResume = false});

  /// True when the interruption started; false when it ended.
  final bool began;

  /// Only meaningful on end: iOS's hint that playback may resume.
  final bool shouldResume;
}

/// Word boundary event for highlighting
class TtsWordBoundary {
  final int start;
  final int end;
  final String text;
  final int? requestId;
  
  TtsWordBoundary({
    required this.start,
    required this.end,
    required this.text,
    this.requestId,
  });
  
  @override
  String toString() => 'TtsWordBoundary($start-$end request=$requestId: $text)';
}

/// Riverpod provider for TTS service
final ttsServiceProvider = Provider<TtsService>((ref) {
  final service = TtsService();
  ref.onDispose(() => service.dispose());
  return service;
});

/// TTS state for UI
class TtsState {
  final bool isInitialized;
  final bool isSpeaking;
  final double speechRate;
  final double pitch;
  final double volume;
  final String? currentLanguage;
  final String? currentVoiceId;
  final List<TtsVoice> availableVoices;
  final List<String> availableLanguages;
  
  TtsState({
    required this.isInitialized,
    required this.isSpeaking,
    required this.speechRate,
    required this.pitch,
    required this.volume,
    this.currentLanguage,
    this.currentVoiceId,
    required this.availableVoices,
    required this.availableLanguages,
  });
  
  TtsState copyWith({
    bool? isInitialized,
    bool? isSpeaking,
    double? speechRate,
    double? pitch,
    double? volume,
    String? currentLanguage,
    String? currentVoiceId,
    List<TtsVoice>? availableVoices,
    List<String>? availableLanguages,
  }) {
    return TtsState(
      isInitialized: isInitialized ?? this.isInitialized,
      isSpeaking: isSpeaking ?? this.isSpeaking,
      speechRate: speechRate ?? this.speechRate,
      pitch: pitch ?? this.pitch,
      volume: volume ?? this.volume,
      currentLanguage: currentLanguage ?? this.currentLanguage,
      currentVoiceId: currentVoiceId ?? this.currentVoiceId,
      availableVoices: availableVoices ?? this.availableVoices,
      availableLanguages: availableLanguages ?? this.availableLanguages,
    );
  }
}

/// Notifier for TTS state
class TtsNotifier extends Notifier<TtsState> {
  late final TtsService _service;
  StreamSubscription? _speakingSub;
  StreamSubscription? _finishSub;
  StreamSubscription? _errorSub;
  
  @override
  TtsState build() {
    _service = ref.watch(ttsServiceProvider);
    ref.onDispose(() {
      _speakingSub?.cancel();
      _finishSub?.cancel();
      _errorSub?.cancel();
      _service.dispose();
    });
    Future.microtask(_initialize);
    return TtsState(
      isInitialized: false,
      isSpeaking: false,
      speechRate: 1.0,
      pitch: 1.0,
      volume: 1.0,
      availableVoices: [],
      availableLanguages: [],
    );
  }
  
  Future<void> _initialize() async {
    final initialized = await _service.initialize();
    state = state.copyWith(
      isInitialized: initialized,
      availableVoices: _service.availableVoices,
      availableLanguages: _service.availableLanguages,
    );
    
    // Listen to events
    _speakingSub = _service.onStart.listen((_) {
      state = state.copyWith(isSpeaking: true);
    });
    
    _finishSub = _service.onFinish.listen((_) {
      state = state.copyWith(isSpeaking: false);
    });
    
    _errorSub = _service.onError.listen((error) {
      debugPrint('TTS Error: $error');
    });
  }
  
  Future<bool> speak({
    required String text,
    String? language,
    String? voiceId,
    double? rate,
    double? pitch,
    double? volume,
    int? requestId,
  }) async {
    final result = await _service.speak(
      text: text,
      language: language,
      voiceId: voiceId,
      rate: rate,
      pitch: pitch,
      volume: volume,
      requestId: requestId,
    );
    
    if (result) {
      state = state.copyWith(
        isSpeaking: true,
        currentLanguage: language ?? _service.currentLanguage,
        currentVoiceId: voiceId ?? _service.currentVoiceId,
        speechRate: rate ?? _service.speechRate,
        pitch: pitch ?? _service.pitch,
        volume: volume ?? _service.volume,
      );
    }
    return result;
  }
  
  Future<bool> stop() async {
    final result = await _service.stop();
    if (result) state = state.copyWith(isSpeaking: false);
    return result;
  }
  
  Future<bool> pause() async {
    return await _service.pause();
  }
  
  Future<bool> resume() async {
    return await _service.resume();
  }
  
  Future<bool> setLanguage(String language) async {
    final result = await _service.setLanguage(language);
    if (result) {
      state = state.copyWith(
        currentLanguage: language,
        availableVoices: _service.availableVoices,
      );
    }
    return result;
  }
  
  Future<bool> setVoice(String voiceId) async {
    final result = await _service.setVoice(voiceId);
    if (result) state = state.copyWith(currentVoiceId: voiceId);
    return result;
  }
  
  Future<bool> setSpeechRate(double rate) async {
    final result = await _service.setSpeechRate(rate);
    if (result) state = state.copyWith(speechRate: rate.clamp(0.1, 3.0));
    return result;
  }
  
  Future<bool> setPitch(double pitch) async {
    final result = await _service.setPitch(pitch);
    if (result) state = state.copyWith(pitch: pitch.clamp(0.1, 3.0));
    return result;
  }
  
  Future<bool> setVolume(double volume) async {
    final result = await _service.setVolume(volume);
    if (result) state = state.copyWith(volume: volume.clamp(0.0, 1.0));
    return result;
  }
  
  Future<void> loadVoices({String? language}) async {
    await _service.getVoices(language: language);
    state = state.copyWith(availableVoices: _service.availableVoices);
  }
  
  Future<void> loadLanguages() async {
    await _service.getAvailableLanguages();
    state = state.copyWith(availableLanguages: _service.availableLanguages);
  }
}

/// Riverpod provider for TTS state
final ttsNotifierProvider = NotifierProvider<TtsNotifier, TtsState>(TtsNotifier.new);