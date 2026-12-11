import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ask_engine.dart';
import 'ask_models.dart';

/// The native bridge `ka_chow_reader/ask`: ios/Runner/AskPlugin.swift
/// (Foundation Models, on device and Private Cloud Compute) and
/// android/.../AskPlugin.kt (Gemini Nano through ML Kit GenAI).
///
///  * `availability` → {platform, onDevice: {status, contextSize},
///    privateCloud: {status, contextSize}}
///  * `generate` {id, engine, instructions, prompt, maxTokens, stream} →
///    String, with `partial` {id, text} calls back while it streams.
///    Errors are FlutterError codes ([AskFailure] names).
///  * `cancel` {id}
///
/// Elsewhere (desktop, web) it reports nothing available without touching
/// the channel.
class AskChannel implements AskNativeModel {
  AskChannel({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel(channelName),
      _supported =
          supported ?? (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
    _channel.setMethodCallHandler(_onCall);
  }

  static const channelName = 'ka_chow_reader/ask';

  final MethodChannel _channel;
  final bool _supported;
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
  Future<AskNativeAvailability> availability() async {
    if (!_supported) return AskNativeAvailability.none;
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'availability',
      );
      return raw == null
          ? AskNativeAvailability.none
          : AskNativeAvailability.fromMap(raw);
    } on MissingPluginException {
      return AskNativeAvailability.none;
    } on PlatformException {
      return AskNativeAvailability.none;
    }
  }

  @override
  Future<String> generate({
    required String id,
    required AskEngineKind engine,
    required String instructions,
    required String prompt,
    required int maxTokens,
    void Function(String text)? onPartial,
  }) async {
    if (!_supported || engine == AskEngineKind.cloud) {
      throw const AskException(AskFailure.unavailable);
    }
    if (onPartial != null) _partials[id] = onPartial;
    try {
      final text = await _channel.invokeMethod<String>('generate', {
        'id': id,
        'engine': engine.name,
        'instructions': instructions,
        'prompt': prompt,
        'maxTokens': maxTokens,
        'stream': onPartial != null,
      });
      return (text ?? '').trim();
    } on PlatformException catch (e) {
      throw AskException(AskFailure.parse(e.code), e.message);
    } on MissingPluginException {
      throw const AskException(AskFailure.unavailable);
    } finally {
      _partials.remove(id);
    }
  }

  @override
  Future<void> cancel(String id) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<void>('cancel', {'id': id});
    } catch (_) {}
  }
}
