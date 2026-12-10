import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'elevenlabs_alignment.dart';
import 'elevenlabs_auth.dart';
import 'elevenlabs_models.dart';

/// Thin REST client for the parts of the ElevenLabs API narration needs.
///
/// Transport and auth are injected: tests pass a `MockClient`, and the
/// future backend proxy is just another [ElevenLabsAuth]. Every failure
/// surfaces as an [ElevenLabsException] with a UI-level kind.
class ElevenLabsClient {
  ElevenLabsClient({
    required this.auth,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  final ElevenLabsAuth auth;
  final http.Client _http;
  final Duration requestTimeout;

  /// Output format for narration: raw 16-bit PCM, mono, 24 kHz. Streams
  /// straight into the audio engine with no decoder, and every plan may
  /// request it (44.1 kHz PCM needs a Pro ElevenLabs plan).
  static const pcmFormat = 'pcm_24000';
  static const pcmSampleRate = 24000;

  Future<Map<String, String>> _headers({bool json = false}) async {
    final h = await auth.headers();
    if (h == null) {
      throw const ElevenLabsException(ElevenLabsErrorKind.noKey);
    }
    return {
      ...h,
      'Accept': json ? 'application/json' : '*/*',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Uri _uri(String path, [Map<String, String>? query]) =>
      auth.baseUrl.replace(path: path, queryParameters: query);

  /// Every voice in the user's library (premade + their own), all pages.
  Future<List<ElevenLabsVoice>> listVoices() async {
    final voices = <ElevenLabsVoice>[];
    String? token;
    for (var page = 0; page < 20; page++) {
      final json = await _getJson('/v2/voices', {
        'page_size': '100',
        'next_page_token': ?token,
      });
      final list = json['voices'];
      if (list is List) {
        for (final v in list) {
          if (v is Map) {
            final voice = ElevenLabsVoice.fromJson(v.cast<String, Object?>());
            if (voice.id.isNotEmpty) voices.add(voice);
          }
        }
      }
      token = json['next_page_token'] as String?;
      if (json['has_more'] != true || token == null || token.isEmpty) break;
    }
    return voices;
  }

  /// Usage for the current period. Scoped keys without `user_read` get
  /// [ElevenLabsErrorKind.missingPermission]; callers treat that as
  /// "unknown quota", not as a bad key.
  Future<ElevenLabsSubscription> subscription() async =>
      ElevenLabsSubscription.fromJson(await _getJson('/v1/user/subscription'));

  /// Checks a key end-to-end without spending credits (lists voices).
  Future<void> verify() async {
    await _getJson('/v2/voices', {'page_size': '1'});
  }

  /// Downloads a voice's public preview clip (MP3, free of credits).
  Future<Uint8List> fetchPreview(String url) async {
    try {
      final res = await _http.get(Uri.parse(url)).timeout(requestTimeout);
      if (res.statusCode != 200) throw _errorFrom(res.statusCode, res.body);
      return res.bodyBytes;
    } on ElevenLabsException {
      rethrow;
    } catch (e) {
      throw _transportError(e);
    }
  }

  /// Streams speech for [text] with character timestamps
  /// (`POST /v1/text-to-speech/{voice}/stream/with-timestamps`).
  ///
  /// Audio is [pcmFormat] unless [outputFormat] says otherwise. The response
  /// is a sequence of JSON objects, one per chunk:
  /// `{"audio_base64": "...", "alignment": {...}, "normalized_alignment":
  /// {...}}`. [previousText]/[nextText] give the model the surrounding
  /// sentences so intonation flows across sentence boundaries.
  Stream<ElevenLabsChunk> streamWithTimestamps({
    required String voiceId,
    required String text,
    String modelId = ElevenLabsModels.defaultModel,
    String outputFormat = pcmFormat,
    String? previousText,
    String? nextText,
    String? languageCode,
  }) async* {
    final headers = await _headers(json: true);
    final request =
        http.Request(
            'POST',
            _uri(
              '/v1/text-to-speech/${Uri.encodeComponent(voiceId)}/stream/with-timestamps',
              {'output_format': outputFormat},
            ),
          )
          ..headers.addAll(headers)
          ..body = jsonEncode({
            'text': text,
            'model_id': modelId,
            if (previousText != null && previousText.isNotEmpty)
              'previous_text': previousText,
            if (nextText != null && nextText.isNotEmpty) 'next_text': nextText,
            // Only the v2.5 models accept a language override; it helps Turkish
            // text that contains English names (and vice versa).
            if (languageCode != null && modelId.contains('v2_5'))
              'language_code': languageCode,
            // Flash skips number/date normalisation unless asked.
            if (modelId.contains('flash')) 'apply_text_normalization': 'on',
          });

    http.StreamedResponse response;
    try {
      response = await _http.send(request).timeout(requestTimeout);
    } catch (e) {
      throw _transportError(e);
    }
    if (response.statusCode != 200) {
      String body;
      try {
        body = await response.stream.bytesToString().timeout(requestTimeout);
      } catch (_) {
        body = '';
      }
      throw _errorFrom(response.statusCode, body);
    }

    final splitter = JsonObjectSplitter();
    try {
      await for (final text
          in response.stream.timeout(requestTimeout).transform(utf8.decoder)) {
        for (final obj in splitter.add(text)) {
          final chunk = _chunkFrom(obj);
          if (chunk != null) yield chunk;
        }
      }
    } on ElevenLabsException {
      rethrow;
    } catch (e) {
      throw _transportError(e);
    }
  }

  ElevenLabsChunk? _chunkFrom(String raw) {
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      throw const ElevenLabsException(
        ElevenLabsErrorKind.server,
        message: 'malformed stream chunk',
      );
    }
    if (decoded is! Map) return null;
    final b64 = decoded['audio_base64'];
    final audio = b64 is String && b64.isNotEmpty
        ? base64Decode(b64)
        : Uint8List(0);
    final alignment = CharAlignment.fromJson(decoded['alignment']);
    if (audio.isEmpty && alignment.isEmpty) return null;
    return ElevenLabsChunk(audio: audio, alignment: alignment);
  }

  Future<Map<String, Object?>> _getJson(
    String path, [
    Map<String, String>? query,
  ]) async {
    final headers = await _headers();
    http.Response res;
    try {
      res = await _http
          .get(_uri(path, query), headers: headers)
          .timeout(requestTimeout);
    } catch (e) {
      throw _transportError(e);
    }
    if (res.statusCode != 200) throw _errorFrom(res.statusCode, res.body);
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is Map) return json.cast<String, Object?>();
    } catch (_) {}
    throw ElevenLabsException(
      ElevenLabsErrorKind.server,
      status: res.statusCode,
      message: 'unexpected response',
    );
  }

  static ElevenLabsException _transportError(Object e) {
    if (e is ElevenLabsException) return e;
    if (e is SocketException ||
        e is TimeoutException ||
        e is HandshakeException ||
        e is http.ClientException ||
        e is HttpException) {
      return ElevenLabsException(
        ElevenLabsErrorKind.offline,
        message: e.runtimeType.toString(),
      );
    }
    return ElevenLabsException(
      ElevenLabsErrorKind.unknown,
      message: e.runtimeType.toString(),
    );
  }

  /// Maps an error response to a kind. ElevenLabs answers
  /// `{"detail": {"code": "insufficient_credits", "message": "..."}}`
  /// (older responses: `detail.status`, e.g. `quota_exceeded`) (or a
  /// list of validation errors for 422).
  static ElevenLabsException errorFrom(int status, String body) =>
      _errorFrom(status, body);

  static ElevenLabsException _errorFrom(int status, String body) {
    String? code;
    String? message;
    try {
      final json = jsonDecode(body);
      final detail = json is Map ? json['detail'] : null;
      if (detail is Map) {
        // `code` is current; `status` is the legacy field.
        code = (detail['code'] ?? detail['status'])?.toString();
        message = detail['message']?.toString();
      } else if (detail is String) {
        message = detail;
      }
    } catch (_) {}
    final c = code ?? '';
    final kind = switch (status) {
      _ when c.contains('quota') || c.contains('credit') =>
        ElevenLabsErrorKind.quotaExceeded,
      _ when c == 'missing_permissions' || c.contains('permission') =>
        ElevenLabsErrorKind.missingPermission,
      _ when c.contains('not_found') => ElevenLabsErrorKind.voiceNotFound,
      _ when c.contains('access_denied') || c == 'subscription_required' =>
        ElevenLabsErrorKind.missingPermission,
      _ when c == 'invalid_api_key' || c == 'missing_api_key' =>
        ElevenLabsErrorKind.invalidKey,
      401 => ElevenLabsErrorKind.invalidKey,
      402 => ElevenLabsErrorKind.quotaExceeded,
      403 => ElevenLabsErrorKind.missingPermission,
      404 => ElevenLabsErrorKind.voiceNotFound,
      429 => ElevenLabsErrorKind.rateLimited,
      >= 500 => ElevenLabsErrorKind.server,
      _ => ElevenLabsErrorKind.unknown,
    };
    return ElevenLabsException(
      kind,
      status: status,
      code: code,
      message: message,
    );
  }

  void close() => _http.close();
}

/// Splits a text stream into complete top-level JSON objects, whether the
/// server separates them with newlines or not, and whatever the chunking.
class JsonObjectSplitter {
  final StringBuffer _buf = StringBuffer();
  int _depth = 0;
  bool _inString = false;
  bool _escape = false;

  List<String> add(String text) {
    final out = <String>[];
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (_depth == 0) {
        if (ch == '{') {
          _depth = 1;
          _buf.write(ch);
        }
        continue; // whitespace / separators between objects
      }
      _buf.write(ch);
      if (_inString) {
        if (_escape) {
          _escape = false;
        } else if (ch == r'\') {
          _escape = true;
        } else if (ch == '"') {
          _inString = false;
        }
        continue;
      }
      if (ch == '"') {
        _inString = true;
      } else if (ch == '{') {
        _depth++;
      } else if (ch == '}') {
        _depth--;
        if (_depth == 0) {
          out.add(_buf.toString());
          _buf.clear();
        }
      }
    }
    return out;
  }
}
