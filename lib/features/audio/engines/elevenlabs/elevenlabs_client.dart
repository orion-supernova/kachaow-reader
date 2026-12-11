import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'elevenlabs_alignment.dart';
import 'elevenlabs_auth.dart';
import 'elevenlabs_models.dart';
import '../../../../core/log/logger.dart';

/// Client of OUR cloud-voice proxy (server/tts-proxy), which fronts
/// ElevenLabs. The app never talks to ElevenLabs' API itself (only to its
/// public CDN for free voice preview clips).
///
///  * `GET  {base}/voices` — the curated voice list (no Pro needed);
///  * `POST {base}/tts`    — speech for one sentence, streamed as the same
///    `{audio_base64, alignment}` JSON chunks ElevenLabs'
///    `stream/with-timestamps` sends (24 kHz 16-bit PCM);
///  * `GET  {base}/quota`  — this month's allowance in credits (Pro);
///  * `GET  {base}/devices`, `POST {base}/devices/remove` — the purchase's
///    devices (soft device limit).
///
/// Transport and auth are injected: tests pass a `MockClient`. Every
/// failure surfaces as an [ElevenLabsException] with a UI-level kind, and
/// every `X-Quota-*` header seen is reported to [onQuota].
class ElevenLabsClient {
  ElevenLabsClient({
    required this.auth,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 20),
    this.onQuota,
  }) : _http = httpClient ?? http.Client();

  final ElevenLabsAuth auth;
  final http.Client _http;
  final Duration requestTimeout;

  /// Called with the allowance from every response that carries it.
  final void Function(TtsQuota quota)? onQuota;

  /// Narration audio format (the proxy always asks ElevenLabs for it): raw
  /// 16-bit PCM, mono, 24 kHz. Streams straight into the audio engine with
  /// no decoder.
  static const pcmFormat = 'pcm_24000';
  static const pcmSampleRate = 24000;

  /// The proxy's id for a synthesis, for request stitching (lower-case:
  /// `package:http` lower-cases response header names).
  static const requestIdHeader = 'x-tts-request-id';

  Future<Map<String, String>> _headers({bool json = false}) async {
    final h = await auth.headers();
    if (h == null) {
      throw const ElevenLabsException(
        ElevenLabsErrorKind.unavailable,
        message: 'no store customer id',
      );
    }
    return {
      ...h,
      'Accept': json ? 'application/json' : '*/*',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Uri _uri(String endpoint) {
    final base = auth.baseUrl.toString();
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return Uri.parse('$trimmed/$endpoint');
  }

  void _reportQuota(Map<String, String> headers) {
    final q = TtsQuota.fromHeaders(headers);
    if (q != null) onQuota?.call(q);
  }

  /// The voices we offer. Needs no customer id: it's the menu.
  Future<List<ElevenLabsVoice>> listVoices() async {
    final json = await _getJson('voices', authenticated: false);
    final voices = <ElevenLabsVoice>[];
    final list = json['voices'];
    if (list is List) {
      for (final v in list) {
        if (v is Map) {
          final voice = ElevenLabsVoice.fromJson(v.cast<String, Object?>());
          if (voice.id.isNotEmpty) voices.add(voice);
        }
      }
    }
    return voices;
  }

  /// This month's allowance (Pro customers only; else [ElevenLabsErrorKind.notPro]).
  Future<TtsQuota?> quota() async {
    final q = TtsQuota.fromJson(await _getJson('quota'));
    if (q != null) onQuota?.call(q);
    return q;
  }

  /// The purchase's devices. Works from a device that was refused too.
  Future<ProDevices> devices() async {
    final json = await _getJson('devices');
    return ProDevices(
      devices: ProDevice.listFrom(json['devices']),
      max: (json['max'] as num?)?.toInt() ?? 5,
    );
  }

  /// Removes device [id] from the purchase. Only an active device of the
  /// same purchase may (else [ElevenLabsErrorKind.unavailable] with code
  /// `device_not_allowed`).
  Future<ProDevices> removeDevice(String id) async {
    final headers = await _headers(json: true);
    http.Response res;
    try {
      res = await _http
          .post(
            _uri('devices/remove'),
            headers: headers,
            body: jsonEncode({'id': id}),
          )
          .timeout(requestTimeout);
    } catch (e) {
      throw _transportError(e);
    }
    if (res.statusCode != 200) {
      throw _errorFrom(res.statusCode, res.body);
    }
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is Map) {
        return ProDevices(
          devices: ProDevice.listFrom(json['devices']),
          max: (json['max'] as num?)?.toInt() ?? 5,
        );
      }
    } catch (_) {}
    throw const ElevenLabsException(
      ElevenLabsErrorKind.server,
      message: 'unexpected response',
    );
  }

  /// Downloads a voice's public preview clip (MP3 on ElevenLabs' CDN; free).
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

  /// Streams speech for [text] with character timestamps (`POST /tts`).
  ///
  /// The response is a sequence of JSON objects, one per chunk:
  /// `{"audio_base64": "...", "alignment": {...}}`. [previousText] and
  /// [nextText] give the model the surrounding sentences so intonation
  /// flows across sentence boundaries. Synthesis is always at natural
  /// speed: the reading rate is applied at playback. [tier] picks the
  /// quality (and the credits per character); the server picks the model.
  ///
  /// Request stitching: [onRequestId] receives the id of this generation
  /// (`X-Tts-Request-Id`); passing it back as [previousRequestIds] with the
  /// next utterance makes the voice carry on the same delivery instead of
  /// starting afresh. Unknown or expired ids are ignored upstream.
  Stream<ElevenLabsChunk> streamWithTimestamps({
    required String voiceId,
    required String text,
    StudioVoiceTier tier = StudioVoiceTier.standard,
    String? previousText,
    String? nextText,
    List<String>? previousRequestIds,
    String? languageCode,
    void Function(String requestId)? onRequestId,
  }) async* {
    final headers = await _headers(json: true);
    final request = http.Request('POST', _uri('tts'))
      ..headers.addAll(headers)
      ..body = jsonEncode({
        'voiceId': voiceId,
        'text': text,
        'tier': tier.id,
        if (previousText != null && previousText.isNotEmpty)
          'previousText': previousText,
        if (nextText != null && nextText.isNotEmpty) 'nextText': nextText,
        if (previousRequestIds != null && previousRequestIds.isNotEmpty)
          'previousRequestIds': previousRequestIds,
        'languageCode': ?languageCode,
      });

    http.StreamedResponse response;
    try {
      response = await _http.send(request).timeout(requestTimeout);
    } catch (e) {
      throw _transportError(e);
    }
    _reportQuota(response.headers);
    if (response.statusCode != 200) {
      String body;
      try {
        body = await response.stream.bytesToString().timeout(requestTimeout);
      } catch (_) {
        body = '';
      }
      throw _errorFrom(
        response.statusCode,
        body,
        retryAfter: response.headers['retry-after'],
      );
    }
    final requestId = response.headers[requestIdHeader];
    if (requestId != null && requestId.isNotEmpty) onRequestId?.call(requestId);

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
    String endpoint, {
    bool authenticated = true,
  }) async {
    final headers = authenticated
        ? await _headers()
        : const {'Accept': 'application/json'};
    http.Response res;
    try {
      res = await _http
          .get(_uri(endpoint), headers: headers)
          .timeout(requestTimeout);
    } catch (e) {
      throw _transportError(e);
    }
    _reportQuota(res.headers);
    if (res.statusCode != 200) {
      throw _errorFrom(
        res.statusCode,
        res.body,
        retryAfter: res.headers['retry-after'],
      );
    }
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
    Log.w('voices', 'request failed', {'error': e.runtimeType});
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

  /// Maps a proxy error response to a kind. The proxy answers
  /// `{"error": {"code": "quota_exceeded", "message": "...", "resetsAt":
  /// "..."}}`; the code decides, the status is the fallback.
  static ElevenLabsException errorFrom(
    int status,
    String body, {
    String? retryAfter,
  }) => _errorFrom(status, body, retryAfter: retryAfter);

  static ElevenLabsException _errorFrom(
    int status,
    String body, {
    String? retryAfter,
  }) {
    final error = _parseError(status, body, retryAfter: retryAfter);
    Log.w('voices', 'server error', {
      'status': status,
      'code': error.code,
      'kind': error.kind.name,
    });
    return error;
  }

  static ElevenLabsException _parseError(
    int status,
    String body, {
    String? retryAfter,
  }) {
    String? code;
    String? message;
    DateTime? resetsAt;
    DateTime? retryAt;
    List<ProDevice>? devices;
    int? maxDevices;
    try {
      final json = jsonDecode(body);
      final error = json is Map ? json['error'] : null;
      if (error is Map) {
        code = error['code']?.toString();
        message = error['message']?.toString();
        resetsAt = DateTime.tryParse(error['resetsAt']?.toString() ?? '');
        retryAt = DateTime.tryParse(error['retryAt']?.toString() ?? '');
        if (error['devices'] is List) {
          devices = ProDevice.listFrom(error['devices']);
        }
        maxDevices = (error['max'] as num?)?.toInt();
      }
    } catch (_) {}
    final kind = switch (code) {
      'not_pro' => ElevenLabsErrorKind.notPro,
      'quota_exceeded' => ElevenLabsErrorKind.quotaExceeded,
      'rate_limited' || 'upstream_busy' => ElevenLabsErrorKind.rateLimited,
      'voice_not_found' => ElevenLabsErrorKind.voiceNotFound,
      'device_limit' => ElevenLabsErrorKind.deviceLimit,
      'device_removed' => ElevenLabsErrorKind.deviceRemoved,
      'device_not_allowed' ||
      'device_not_found' ||
      'missing_device_id' ||
      'missing_app_user_id' ||
      'app_check_failed' ||
      'service_unavailable' => ElevenLabsErrorKind.unavailable,
      'entitlement_unavailable' ||
      'upstream_error' ||
      'internal' => ElevenLabsErrorKind.server,
      'invalid_request' || 'text_too_long' => ElevenLabsErrorKind.unknown,
      _ => switch (status) {
        401 || 403 => ElevenLabsErrorKind.unavailable,
        402 => ElevenLabsErrorKind.notPro,
        404 => ElevenLabsErrorKind.voiceNotFound,
        409 => ElevenLabsErrorKind.deviceLimit,
        429 => ElevenLabsErrorKind.rateLimited,
        >= 500 => ElevenLabsErrorKind.server,
        _ => ElevenLabsErrorKind.unknown,
      },
    };
    final seconds = int.tryParse(retryAfter ?? '');
    return ElevenLabsException(
      kind,
      status: status,
      code: code,
      message: message,
      resetsAt: resetsAt,
      retryAfter: seconds == null ? null : Duration(seconds: seconds),
      devices: devices,
      maxDevices: maxDevices,
      retryAt: retryAt,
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
