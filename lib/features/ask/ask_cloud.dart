import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../audio/engines/elevenlabs/elevenlabs_auth.dart';
import 'ask_engine.dart';
import 'ask_models.dart';
import '../../core/log/logger.dart';

/// The cloud fallback: `GET|POST /v1/ask` on our server (the same base URL
/// and customer header as Studio Voices). The server answers in NDJSON:
/// `{"type":"text","text"}` lines, then `{"type":"done"}` or
/// `{"type":"error","code"}`.
class AskCloudClient implements AskCloud {
  AskCloudClient({required this.auth, required http.Client httpClient})
    : _http = httpClient;

  final ElevenLabsAuth auth;
  final http.Client _http;
  Completer<void>? _abort;
  bool? _available;
  DateTime? _checkedAt;

  static const _timeout = Duration(seconds: 60);

  Uri _uri() {
    final base = auth.baseUrl.toString();
    final trimmed = base.endsWith('/')
        ? base.substring(0, base.length - 1)
        : base;
    return Uri.parse('$trimmed/ask');
  }

  @override
  Future<bool> available() async {
    final at = _checkedAt;
    if (_available != null &&
        at != null &&
        DateTime.now().difference(at) < const Duration(minutes: 30)) {
      return _available!;
    }
    try {
      final res = await _http
          .get(_uri(), headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 8));
      _available = res.statusCode == 200;
    } catch (_) {
      _available = false;
    }
    _checkedAt = DateTime.now();
    return _available!;
  }

  @override
  Future<String> ask(
    AskCloudRequest request, {
    void Function(String text)? onPartial,
  }) async {
    try {
      return await _ask(request, onPartial: onPartial);
    } on AskException catch (e) {
      if (e.failure != AskFailure.cancelled) {
        // The failure only: never the question or the book text.
        Log.w('ask', 'cloud failed', {
          'failure': e.failure.name,
          'status': e.message?.startsWith('HTTP ') == true ? e.message : null,
        });
      }
      rethrow;
    }
  }

  Future<String> _ask(
    AskCloudRequest request, {
    void Function(String text)? onPartial,
  }) async {
    final headers = await auth.headers();
    if (headers == null) throw const AskException(AskFailure.notEntitled);
    final abort = _abort = Completer<void>();
    final req =
        http.AbortableRequest('POST', _uri(), abortTrigger: abort.future)
          ..headers.addAll({
            ...headers,
            'Content-Type': 'application/json',
            'Accept': 'application/x-ndjson',
          })
          ..body = jsonEncode(request.toJson());
    final http.StreamedResponse res;
    try {
      res = await _http.send(req).timeout(_timeout);
    } on http.RequestAbortedException {
      throw const AskException(AskFailure.cancelled);
    } catch (e) {
      throw AskException(AskFailure.network, '$e');
    }
    if (res.statusCode != 200) {
      final body = await res.stream.bytesToString().catchError((_) => '');
      String? code;
      try {
        code = ((jsonDecode(body) as Map)['error'] as Map)['code'] as String?;
      } catch (_) {}
      throw AskException(
        res.statusCode == 402 ? AskFailure.notEntitled : AskFailure.parse(code),
        'HTTP ${res.statusCode}',
      );
    }
    final text = StringBuffer();
    try {
      await for (final line
          in res.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (line.trim().isEmpty) continue;
        final Map<String, Object?> event;
        try {
          event = (jsonDecode(line) as Map).cast<String, Object?>();
        } catch (_) {
          continue;
        }
        switch (event['type']) {
          case 'text':
            text.write(event['text'] as String? ?? '');
            onPartial?.call(text.toString());
          case 'done':
            return text.toString().trim();
          case 'error':
            throw AskException(AskFailure.parse(event['code'] as String?));
        }
      }
    } on http.RequestAbortedException {
      throw const AskException(AskFailure.cancelled);
    } on AskException {
      rethrow;
    } catch (e) {
      if (abort.isCompleted) throw const AskException(AskFailure.cancelled);
      throw AskException(AskFailure.network, '$e');
    }
    if (abort.isCompleted) throw const AskException(AskFailure.cancelled);
    // The stream ended without a closing line.
    throw const AskException(AskFailure.network, 'stream ended early');
  }

  @override
  void cancel() {
    final a = _abort;
    if (a != null && !a.isCompleted) a.complete();
  }
}
