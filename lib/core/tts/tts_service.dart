import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Platform-agnostic Text-to-Speech service.
/// Uses native platform channels for iOS (AVSpeechSynthesizer), 
/// Android (TextToSpeech), macOS (NSSpeechSynthesizer), and Web (SpeechSynthesis).
class TtsService {
  static const MethodChannel _channel = MethodChannel('com.kachaow.reader/tts');

  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();

  bool _isInitialized = false;
  bool _isSpeaking = false;
  String? _currentLanguage;
  double _speechRate = 1.0;
  double _pitch = 1.0;
  double _volume = 1.0;

  // Callbacks
  void Function()? onStart;
  void Function()? onStop;
  void Function()? onComplete;
  void Function(String)? onError;

  /// Initialize the TTS engine
  Future<bool> initialize() async {
    if (_isInitialized) return true;
    
    try {
      _channel.setMethodCallHandler(_handleMethodCall);
      final result = await _channel.invokeMethod<bool>('initialize');
      _isInitialized = result ?? false;
      return _isInitialized;
    } catch (e) {
      debugPrint('TTS initialization failed: $e');
      _isInitialized = false;
      return false;
    }
  }

  Future<void> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onStart':
        _isSpeaking = true;
        onStart?.call();
        break;
      case 'onStop':
        _isSpeaking = false;
        onStop?.call();
        break;
      case 'onComplete':
        _isSpeaking = false;
        onComplete?.call();
        break;
      case 'onError':
        onError?.call(call.arguments as String? ?? 'Unknown error');
        break;
    }
  }

  /// Speak the given text
  Future<bool> speak(String text, {String? language}) async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) return false;
    }

    if (_isSpeaking) {
      await stop();
    }

    try {
      final result = await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'language': language ?? _currentLanguage,
        'rate': _speechRate,
        'pitch': _pitch,
        'volume': _volume,
      });
      return result ?? false;
    } catch (e) {
      debugPrint('TTS speak failed: $e');
      return false;
    }
  }

  /// Stop current speech
  Future<void> stop() async {
    if (!_isSpeaking) return;
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      debugPrint('TTS stop failed: $e');
    }
  }

  /// Pause current speech (if supported)
  Future<void> pause() async {
    try {
      await _channel.invokeMethod('pause');
    } catch (e) {
      debugPrint('TTS pause failed: $e');
    }
  }

  /// Resume paused speech (if supported)
  Future<void> resume() async {
    try {
      await _channel.invokeMethod('resume');
    } catch (e) {
      debugPrint('TTS resume failed: $e');
    }
  }

  /// Set speech rate (0.5 - 2.0)
  Future<void> setSpeechRate(double rate) async {
    _speechRate = rate.clamp(0.5, 2.0);
    try {
      await _channel.invokeMethod('setSpeechRate', {'rate': _speechRate});
    } catch (e) {
      debugPrint('TTS setSpeechRate failed: $e');
    }
  }

  /// Set pitch (0.5 - 2.0)
  Future<void> setPitch(double pitch) async {
    _pitch = pitch.clamp(0.5, 2.0);
    try {
      await _channel.invokeMethod('setPitch', {'pitch': _pitch});
    } catch (e) {
      debugPrint('TTS setPitch failed: $e');
    }
  }

  /// Set volume (0.0 - 1.0)
  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
    try {
      await _channel.invokeMethod('setVolume', {'volume': _volume});
    } catch (e) {
      debugPrint('TTS setVolume failed: $e');
    }
  }

  /// Set language/locale (e.g., 'en-US', 'tr-TR')
  Future<bool> setLanguage(String languageCode) async {
    try {
      final result = await _channel.invokeMethod<bool>('setLanguage', {
        'language': languageCode,
      });
      if (result == true) {
        _currentLanguage = languageCode;
      }
      return result ?? false;
    } catch (e) {
      debugPrint('TTS setLanguage failed: $e');
      return false;
    }
  }

  /// Get available languages
  Future<List<String>> getAvailableLanguages() async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('getAvailableLanguages');
      return result?.cast<String>() ?? [];
    } catch (e) {
      debugPrint('TTS getAvailableLanguages failed: $e');
      return [];
    }
  }

  /// Get available voices for a language
  Future<List<TtsVoice>> getVoices({String? language}) async {
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('getVoices', {
        'language': language,
      });
      return result?.map((v) => TtsVoice.fromMap(v as Map<dynamic, dynamic>)).toList() ?? [];
    } catch (e) {
      debugPrint('TTS getVoices failed: $e');
      return [];
    }
  }

  /// Set voice by identifier
  Future<bool> setVoice(String voiceId) async {
    try {
      return await _channel.invokeMethod<bool>('setVoice', {'voiceId': voiceId}) ?? false;
    } catch (e) {
      debugPrint('TTS setVoice failed: $e');
      return false;
    }
  }

  bool get isSpeaking => _isSpeaking;
  bool get isInitialized => _isInitialized;
  double get speechRate => _speechRate;
  double get pitch => _pitch;
  double get volume => _volume;
  String? get currentLanguage => _currentLanguage;

  /// Shutdown the TTS engine
  Future<void> shutdown() async {
    await stop();
    try {
      await _channel.invokeMethod('shutdown');
    } catch (e) {
      debugPrint('TTS shutdown failed: $e');
    }
    _isInitialized = false;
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

  TtsVoice({
    required this.id,
    required this.name,
    required this.language,
    required this.locale,
    this.isNetwork = false,
    this.gender = 'unknown',
  });

  factory TtsVoice.fromMap(Map<dynamic, dynamic> map) {
    return TtsVoice(
      id: map['id'] as String,
      name: map['name'] as String,
      language: map['language'] as String,
      locale: map['locale'] as String,
      isNetwork: map['isNetwork'] as bool? ?? false,
      gender: map['gender'] as String? ?? 'unknown',
    );
  }
}