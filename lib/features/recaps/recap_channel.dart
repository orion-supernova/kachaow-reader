import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'recap_prompts.dart';

/// Where the on-device model stands on this phone.
enum RecapStatus {
  /// Ready to summarize.
  available,

  /// Apple Intelligence is supported but turned off in Settings.
  appleIntelligenceOff,

  /// Apple Intelligence is on but its model is still downloading.
  modelNotReady,

  /// The device can't run Apple Intelligence (hidden, like [unsupported]).
  deviceNotEligible,

  /// Not iOS, iOS older than 26, or no bridge at all (hidden).
  unsupported;

  /// Whether recaps show up at all: on devices that can run Apple
  /// Intelligence, even while it is off or downloading (so the reader can
  /// learn how to turn it on). Hidden everywhere else.
  bool get visible =>
      this == available ||
      this == appleIntelligenceOff ||
      this == modelNotReady;
}

/// What the bridge reports.
class RecapAvailability {
  const RecapAvailability({
    required this.status,
    this.contextSize = 0,
    this.languages = const [],
  });

  static const unsupported = RecapAvailability(status: RecapStatus.unsupported);

  final RecapStatus status;

  /// The model's context window, in tokens (4096 on iOS 26).
  final int contextSize;

  /// The languages the model writes, named in the app's language.
  final List<RecapLanguageOption> languages;
}

/// Why a request failed, in the bridge's stable codes.
enum RecapFailure {
  /// The prompt didn't fit the context window (the engine splits and retries).
  context,

  /// The model's safety filters stopped on this passage.
  guardrail,
  refusal,

  /// The language isn't supported on this device.
  language,

  /// The model went away (Apple Intelligence turned off, assets missing).
  unavailable,

  /// Too many requests at once, or the system is throttling.
  busy,
  cancelled,
  failed;

  static RecapFailure parse(String code) => RecapFailure.values.firstWhere(
    (f) => f.name == code,
    orElse: () => RecapFailure.failed,
  );
}

class RecapException implements Exception {
  const RecapException(this.failure, [this.message]);

  final RecapFailure failure;
  final String? message;

  @override
  String toString() => 'RecapException(${failure.name}: $message)';
}

/// The language model the engine talks to. The real one is [RecapChannel];
/// tests use a fake.
abstract class RecapModel {
  Future<RecapAvailability> availability({required String displayLanguage});

  /// One request in a fresh session. [onPartial] streams the text so far.
  /// Throws [RecapException].
  Future<String> generate({
    required String id,
    required String instructions,
    required String prompt,
    int? maxTokens,
    void Function(String text)? onPartial,
  });

  Future<void> cancel(String id);

  /// The dominant language of [text] (BCP-47), or null.
  Future<String?> detectLanguage(String text);
}

/// The iOS bridge (`ios/Runner/RecapsPlugin.swift`). Everywhere else it
/// reports [RecapStatus.unsupported] without touching the channel.
class RecapChannel implements RecapModel {
  RecapChannel({MethodChannel? channel, bool? isIOS})
    : _channel = channel ?? const MethodChannel(channelName),
      _isIOS = isIOS ?? (!kIsWeb && Platform.isIOS) {
    _channel.setMethodCallHandler(_onCall);
  }

  static const channelName = 'ka_chow_reader/recaps';

  final MethodChannel _channel;
  final bool _isIOS;
  final Map<String, void Function(String)> _partials = {};

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method != 'partial') return null;
    final args = (call.arguments as Map?)?.cast<String, Object?>() ?? const {};
    final id = args['id'] as String?;
    final text = args['text'] as String?;
    if (id != null && text != null) _partials[id]?.call(text);
    return null;
  }

  @override
  Future<RecapAvailability> availability({
    required String displayLanguage,
  }) async {
    if (!_isIOS) return RecapAvailability.unsupported;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'availability',
        {'displayLanguage': displayLanguage},
      );
      if (raw == null) return RecapAvailability.unsupported;
      return parseAvailability(raw);
    } on MissingPluginException {
      return RecapAvailability.unsupported;
    } on PlatformException {
      return RecapAvailability.unsupported;
    }
  }

  /// Reads the bridge's availability map (public for tests).
  static RecapAvailability parseAvailability(Map<String, Object?> raw) {
    final status = switch (raw['status']) {
      'available' => RecapStatus.available,
      'appleIntelligenceNotEnabled' => RecapStatus.appleIntelligenceOff,
      'modelNotReady' => RecapStatus.modelNotReady,
      'deviceNotEligible' => RecapStatus.deviceNotEligible,
      _ => RecapStatus.unsupported,
    };
    final languages = <RecapLanguageOption>[
      for (final l in (raw['languages'] as List?) ?? const [])
        if (l is Map && l['code'] is String)
          RecapLanguageOption(
            code: l['code'] as String,
            name: (l['name'] as String?) ?? l['code'] as String,
            englishName: (l['englishName'] as String?) ?? l['code'] as String,
          ),
    ];
    return RecapAvailability(
      status: status,
      contextSize: (raw['contextSize'] as num?)?.toInt() ?? 0,
      languages: languages,
    );
  }

  @override
  Future<String> generate({
    required String id,
    required String instructions,
    required String prompt,
    int? maxTokens,
    void Function(String text)? onPartial,
  }) async {
    if (!_isIOS) throw const RecapException(RecapFailure.unavailable);
    if (onPartial != null) _partials[id] = onPartial;
    try {
      final text = await _channel.invokeMethod<String>('generate', {
        'id': id,
        'instructions': instructions,
        'prompt': prompt,
        'maxTokens': ?maxTokens,
        'stream': onPartial != null,
      });
      return (text ?? '').trim();
    } on PlatformException catch (e) {
      throw RecapException(RecapFailure.parse(e.code), e.message);
    } on MissingPluginException {
      throw const RecapException(RecapFailure.unavailable);
    } finally {
      _partials.remove(id);
    }
  }

  @override
  Future<void> cancel(String id) async {
    if (!_isIOS) return;
    try {
      await _channel.invokeMethod<void>('cancel', {'id': id});
    } catch (_) {}
  }

  @override
  Future<String?> detectLanguage(String text) async {
    if (!_isIOS || text.trim().isEmpty) return null;
    try {
      return await _channel.invokeMethod<String>('detectLanguage', {
        'text': text,
      });
    } catch (_) {
      return null;
    }
  }
}
