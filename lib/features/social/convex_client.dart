import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/log/logger.dart';

/// Why we talk to Convex over plain HTTP rather than a live-query socket:
/// the only Dart client (`convex_flutter`) wraps the Rust client through
/// FFI, which adds a native build step for every platform and is still
/// young. Friend activity changes every ~2 minutes per person, so polling
/// the feed while the Friends tab is on screen (and never otherwise) costs
/// a handful of small requests and keeps the app's native surface as it is.
///
/// This is the documented Convex HTTP API: `POST /api/query`,
/// `/api/mutation`, `/api/action` with `{path, args, format: "json"}` and
/// an optional `Authorization: Bearer <jwt>`.
///
/// The backend sits behind a tunnel that now and then reconnects. A pooled
/// keep-alive connection from before that point is dead, so a failed
/// attempt drops the pool and tries again on a fresh connection: queries up
/// to three times (they change nothing), mutations and actions once and
/// only when the request never reached the server (a refused or reset
/// connection, never a timeout, which may have been applied).
class ConvexHttpClient {
  ConvexHttpClient({
    required Uri baseUrl,
    http.Client? httpClient,
    http.Client Function()? clientFactory,
    this.timeout = const Duration(seconds: 10),
    this.retryDelays = const [
      Duration(milliseconds: 400),
      Duration(milliseconds: 1500),
    ],
  }) : _base = baseUrl,
       _newClient = httpClient != null
           ? null
           : (clientFactory ?? () => http.Client()),
       _http = httpClient ?? (clientFactory ?? () => http.Client())();

  final Uri _base;
  final http.Client Function()? _newClient;
  http.Client _http;

  /// How long one attempt may take.
  final Duration timeout;

  /// Waits before each retry (their count is the most retries a query gets).
  final List<Duration> retryDelays;

  Future<Object?> query(
    String path, [
    Map<String, Object?> args = const {},
    String? token,
  ]) => _call('query', path, args, token);

  Future<Object?> mutation(
    String path, [
    Map<String, Object?> args = const {},
    String? token,
  ]) => _call('mutation', path, args, token);

  Future<Object?> action(
    String path, [
    Map<String, Object?> args = const {},
    String? token,
  ]) => _call('action', path, args, token);

  Future<Object?> _call(
    String kind,
    String path,
    Map<String, Object?> args,
    String? token,
  ) async {
    try {
      return await _callWithRetries(kind, path, args, token);
    } on ConvexException catch (e) {
      // Method, function path and the kind of failure only: never the
      // arguments, the token or the server's message (it can quote input).
      Log.w('convex', 'failed', {
        'method': kind,
        'path': path,
        'kind': e.kind.name,
        'code': e.code,
        'cause': e.kind == ConvexErrorKind.network ? e.message : null,
      });
      rethrow;
    }
  }

  Future<Object?> _callWithRetries(
    String kind,
    String path,
    Map<String, Object?> args,
    String? token,
  ) async {
    final maxRetries = kind == 'query'
        ? retryDelays.length
        : (retryDelays.isEmpty ? 0 : 1);
    for (var attempt = 0; ; attempt++) {
      try {
        return await _attempt(kind, path, args, token);
      } on _Unsent catch (e) {
        if (attempt >= maxRetries) throw e.error;
        _freshConnection();
        await Future<void>.delayed(retryDelays[attempt]);
      } on _TimedOut catch (e) {
        // A timed-out write may have been applied: only queries retry.
        if (kind != 'query' || attempt >= maxRetries) throw e.error;
        _freshConnection();
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  /// Drops pooled connections that may have died with a tunnel reconnect.
  void _freshConnection() {
    final make = _newClient;
    if (make == null) return; // an injected client (tests) is kept
    _http.close();
    _http = make();
  }

  Future<Object?> _attempt(
    String kind,
    String path,
    Map<String, Object?> args,
    String? token,
  ) async {
    final uri = _base.replace(
      path: '${_base.path.replaceAll(RegExp(r'/$'), '')}/api/$kind',
    );
    final http.Response res;
    try {
      res = await _http
          .post(
            uri,
            headers: {
              'content-type': 'application/json',
              if (token != null) 'authorization': 'Bearer $token',
            },
            body: jsonEncode({'path': path, 'args': args, 'format': 'json'}),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const _TimedOut(
        ConvexException(ConvexErrorKind.network, 'timeout'),
      );
    } on http.ClientException catch (e) {
      throw _Unsent(ConvexException(ConvexErrorKind.network, e.message));
    } catch (e) {
      // SocketException / HandshakeException and friends.
      throw _Unsent(
        ConvexException(ConvexErrorKind.network, e.runtimeType.toString()),
      );
    }
    // The tunnel answers 502/503/504 while it reconnects, before the
    // backend sees anything.
    if (res.statusCode == 502 ||
        res.statusCode == 503 ||
        res.statusCode == 504) {
      throw _Unsent(
        ConvexException(ConvexErrorKind.network, 'HTTP ${res.statusCode}'),
      );
    }

    if (res.statusCode == 401 || res.statusCode == 403) {
      throw const ConvexException(
        ConvexErrorKind.unauthenticated,
        'unauthenticated',
      );
    }
    Object? body;
    try {
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      throw ConvexException(ConvexErrorKind.server, 'HTTP ${res.statusCode}');
    }
    if (body is! Map) {
      throw ConvexException(ConvexErrorKind.server, 'HTTP ${res.statusCode}');
    }
    if (body['status'] == 'success') return body['value'];
    final data = body['errorData'];
    final message = (body['errorMessage'] as String?) ?? 'error';
    if (data is Map && data['code'] is String) {
      throw ConvexException(
        ConvexErrorKind.app,
        message,
        code: data['code'] as String,
        data: data.cast<String, Object?>(),
      );
    }
    // The backend answers a bad / expired JWT with an error message rather
    // than a status code.
    final lower = message.toLowerCase();
    if (lower.contains('unauthenticated') ||
        lower.contains('token expired') ||
        lower.contains('could not verify oidc token') ||
        lower.contains('invalidauthheader')) {
      throw ConvexException(ConvexErrorKind.unauthenticated, message);
    }
    throw ConvexException(ConvexErrorKind.server, message);
  }

  void close() => _http.close();
}

/// A failed attempt the request never reached the backend with.
class _Unsent implements Exception {
  const _Unsent(this.error);
  final ConvexException error;
}

/// An attempt that ran out of time (the backend may have run it).
class _TimedOut implements Exception {
  const _TimedOut(this.error);
  final ConvexException error;
}

enum ConvexErrorKind {
  /// No connection, DNS, TLS or a timeout.
  network,

  /// The access token was missing, expired or not accepted.
  unauthenticated,

  /// A typed app error (`ConvexError({code})` on the server).
  app,

  /// Anything else the server said.
  server,
}

class ConvexException implements Exception {
  const ConvexException(this.kind, this.message, {this.code, this.data});

  final ConvexErrorKind kind;
  final String message;

  /// The server's error code for [ConvexErrorKind.app] (`username_taken`…).
  final String? code;
  final Map<String, Object?>? data;

  @override
  String toString() => 'ConvexException($kind, ${code ?? message})';
}
