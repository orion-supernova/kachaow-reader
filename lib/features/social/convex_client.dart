import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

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
class ConvexHttpClient {
  ConvexHttpClient({
    required Uri baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _base = baseUrl,
       _http = httpClient ?? http.Client();

  final Uri _base;
  final http.Client _http;
  final Duration timeout;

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
      throw const ConvexException(ConvexErrorKind.network, 'timeout');
    } on http.ClientException catch (e) {
      throw ConvexException(ConvexErrorKind.network, e.message);
    } catch (e) {
      // SocketException / HandshakeException and friends.
      throw ConvexException(ConvexErrorKind.network, e.runtimeType.toString());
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
