import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../reader/tts_service.dart';

/// Personal Voice authorization (iOS 17+ / macOS 14+).
enum PersonalVoiceStatus { unsupported, notDetermined, denied, authorized }

PersonalVoiceStatus _parseStatus(Object? raw) => switch (raw) {
  'authorized' => PersonalVoiceStatus.authorized,
  'denied' => PersonalVoiceStatus.denied,
  'notDetermined' => PersonalVoiceStatus.notDetermined,
  _ => PersonalVoiceStatus.unsupported,
};

/// A device voice with what the voice list needs to rank and label it.
@immutable
class SystemVoiceInfo {
  const SystemVoiceInfo({
    required this.id,
    required this.name,
    required this.language,
    this.quality = 'default',
    this.isPersonal = false,
  });

  final String id;
  final String name;
  final String language;

  /// 'default' | 'enhanced' | 'premium'.
  final String quality;

  /// The user's own Personal Voice.
  final bool isPersonal;

  int get rank => isPersonal
      ? 3
      : switch (quality) {
          'premium' => 2,
          'enhanced' => 1,
          _ => 0,
        };

  bool get isHighQuality => rank > 0;

  factory SystemVoiceInfo.fromTts(TtsVoice v) => SystemVoiceInfo(
    id: v.id,
    name: v.name,
    language: v.language,
    quality: v.quality,
  );
}

/// The device's voice catalog: real quality tiers, Personal Voice, and the
/// way to Settings to download better voices.
///
/// Uses the `ka_chow_reader/voices` channel where the platform has it
/// (iOS, Android) and falls back to the speaking plugin's list elsewhere.
class SystemVoiceCatalog extends ChangeNotifier {
  SystemVoiceCatalog({required this.tts, MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('ka_chow_reader/voices') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'voicesChanged') notifyListeners();
      return null;
    });
  }

  final TtsService tts;
  final MethodChannel _channel;

  /// Voices for [language] (a code like 'en'), best first: Personal Voice,
  /// then Premium, Enhanced, Default; by name within a tier.
  Future<List<SystemVoiceInfo>> voices(String language) async {
    List<SystemVoiceInfo> list;
    try {
      final raw = await _channel.invokeMethod<List<Object?>>('listVoices', {
        'language': language,
      });
      list = [
        for (final m in raw ?? const [])
          if (m is Map)
            SystemVoiceInfo(
              id: m['id'] as String,
              name: m['name'] as String? ?? '',
              language: m['language'] as String? ?? language,
              quality: m['quality'] as String? ?? 'default',
              isPersonal: m['isPersonal'] as bool? ?? false,
            ),
      ];
    } on MissingPluginException {
      list = [
        for (final v in await tts.getVoices(language: language))
          SystemVoiceInfo.fromTts(v),
      ];
    } on PlatformException {
      list = [
        for (final v in await tts.getVoices(language: language))
          SystemVoiceInfo.fromTts(v),
      ];
    }
    list.sort((a, b) {
      final byRank = b.rank - a.rank;
      return byRank != 0 ? byRank : a.name.compareTo(b.name);
    });
    return list;
  }

  Future<PersonalVoiceStatus> personalVoiceStatus() async {
    try {
      return _parseStatus(await _channel.invokeMethod('personalVoiceStatus'));
    } catch (_) {
      return PersonalVoiceStatus.unsupported;
    }
  }

  /// Shows the system prompt (once); afterwards the Personal Voice appears
  /// in [voices]. Listeners are notified so lists refresh.
  Future<PersonalVoiceStatus> requestPersonalVoice() async {
    PersonalVoiceStatus status;
    try {
      status = _parseStatus(
        await _channel.invokeMethod('requestPersonalVoice'),
      );
    } catch (_) {
      status = PersonalVoiceStatus.unsupported;
    }
    notifyListeners();
    return status;
  }

  /// Opens the Settings app (iOS: the app's page — Apple has no public link
  /// to Spoken Content; Android: Text-to-speech settings).
  Future<bool> openVoiceSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openVoiceSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}

final systemVoiceCatalogProvider = ChangeNotifierProvider<SystemVoiceCatalog>(
  (ref) => SystemVoiceCatalog(tts: ref.watch(ttsServiceProvider)),
);
