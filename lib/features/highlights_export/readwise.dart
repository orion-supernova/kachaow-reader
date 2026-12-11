import 'dart:async';
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'highlights_formats.dart';

/// Why a Readwise call didn't go through, for a friendly message.
enum ReadwiseFailure {
  /// No token saved yet.
  notConnected,

  /// The token was refused (401/403): revoked or mistyped.
  badToken,

  /// Readwise asked us to slow down (429).
  rateLimited,

  /// No connection, DNS, timeout.
  offline,

  /// Anything else on their side (5xx, unexpected reply).
  server,
}

class ReadwiseException implements Exception {
  const ReadwiseException(this.failure, {this.retryAfter, this.detail});

  final ReadwiseFailure failure;

  /// From a 429's `Retry-After`, when given.
  final Duration? retryAfter;
  final String? detail;

  @override
  String toString() =>
      'ReadwiseException($failure${detail == null ? '' : ': $detail'})';
}

/// What a send did.
class ReadwiseSendResult {
  const ReadwiseSendResult({required this.sent, required this.skipped});

  /// Highlights posted this time (new or edited since the last send).
  final int sent;

  /// Already in Readwise, unchanged: not sent again.
  final int skipped;
}

/// Where the access token lives: the platform keychain (iOS/macOS
/// Keychain, Android Keystore-backed storage), never plain preferences.
abstract interface class ReadwiseTokenStore {
  Future<String?> read();
  Future<void> write(String token);
  Future<void> delete();
}

class SecureReadwiseTokenStore implements ReadwiseTokenStore {
  const SecureReadwiseTokenStore([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;
  static const _key = 'kachaow.readwise.token';

  @override
  Future<String?> read() async {
    try {
      final v = await _storage.read(key: _key);
      return (v == null || v.trim().isEmpty) ? null : v.trim();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String token) =>
      _storage.write(key: _key, value: token.trim());

  @override
  Future<void> delete() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
  }
}

/// Remembers which highlights already went to Readwise, per book, as
/// `highlight id → updatedAt (ms)`. A highlight is sent again only when it
/// is new or was edited (recoloured, note changed) since.
class ReadwiseSentLedger {
  ReadwiseSentLedger(this._prefs);

  final SharedPreferences _prefs;
  static const _prefix = 'hx.readwise.sent.';

  Map<int, int> _load(String bookId) {
    final raw = _prefs.getString('$_prefix$bookId');
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final out = <int, int>{};
      for (final e in decoded.entries) {
        final id = int.tryParse(e.key);
        if (id != null) out[id] = (e.value as num).toInt();
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  /// The highlights of [bookId] not yet sent in their current form.
  List<ExportHighlight> pending(String bookId, List<ExportHighlight> all) {
    final sent = _load(bookId);
    return [
      for (final h in all)
        if (sent[h.id] != h.updatedAt.millisecondsSinceEpoch) h,
    ];
  }

  /// Records [highlights] as sent; forgets ids no longer in [current] (the
  /// highlight was deleted) so the ledger never grows past the book.
  Future<void> markSent(
    String bookId,
    List<ExportHighlight> highlights, {
    required Iterable<int> current,
  }) async {
    final sent = _load(bookId);
    for (final h in highlights) {
      sent[h.id] = h.updatedAt.millisecondsSinceEpoch;
    }
    final keep = current.toSet();
    sent.removeWhere((id, _) => !keep.contains(id));
    await _prefs.setString(
      '$_prefix$bookId',
      jsonEncode({for (final e in sent.entries) '${e.key}': e.value}),
    );
  }

  /// Forgets everything (the account was disconnected: a new account
  /// should get every highlight).
  Future<void> clearAll() async {
    for (final k in _prefs.getKeys().where((k) => k.startsWith(_prefix))) {
      await _prefs.remove(k);
    }
  }
}

/// Readwise API v2: token check and highlight upload.
/// https://readwise.io/api_deets
class ReadwiseClient {
  ReadwiseClient({http.Client? client, Uri? base})
    : _client = client ?? http.Client(),
      _base = base ?? Uri.parse('https://readwise.io/api/v2/');

  final http.Client _client;
  final Uri _base;

  /// Highlights per request: well under the API's payload limits.
  static const int chunkSize = 100;

  /// The API's field limits (characters).
  static const int maxText = 8191;
  static const int maxNote = 8191;
  static const int maxTitle = 511;
  static const int maxAuthor = 1024;

  static const Duration _timeout = Duration(seconds: 20);

  Map<String, String> _headers(String token) => {
    'Authorization': 'Token ${token.trim()}',
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };

  /// True when [token] is a valid access token (204 from `auth/`).
  /// Throws [ReadwiseException] for anything but a clear yes or no.
  Future<bool> verify(String token) async {
    final res = await _send(
      () => _client.get(_base.resolve('auth/'), headers: _headers(token)),
    );
    if (res.statusCode == 204 || res.statusCode == 200) return true;
    if (res.statusCode == 401 || res.statusCode == 403) return false;
    throw _failureFor(res);
  }

  /// Posts [highlights] of [book] in chunks of [chunkSize]. [onChunkSent]
  /// fires after each accepted chunk with the highlights it carried, so a
  /// failure part-way still records what made it.
  Future<void> post(
    String token, {
    required ExportBook book,
    required List<ExportHighlight> highlights,
    Future<void> Function(List<ExportHighlight> chunk)? onChunkSent,
  }) async {
    for (var i = 0; i < highlights.length; i += chunkSize) {
      final chunk = highlights.sublist(
        i,
        (i + chunkSize).clamp(0, highlights.length),
      );
      final body = jsonEncode(readwisePayload(book: book, highlights: chunk));
      final res = await _send(
        () => _client.post(
          _base.resolve('highlights/'),
          headers: _headers(token),
          body: body,
        ),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw _failureFor(res);
      }
      await onChunkSent?.call(chunk);
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() call) async {
    try {
      return await call().timeout(_timeout);
    } on TimeoutException {
      throw const ReadwiseException(ReadwiseFailure.offline);
    } on SocketException catch (e) {
      throw ReadwiseException(ReadwiseFailure.offline, detail: e.message);
    } on http.ClientException catch (e) {
      throw ReadwiseException(ReadwiseFailure.offline, detail: e.message);
    }
  }

  ReadwiseException _failureFor(http.Response res) {
    switch (res.statusCode) {
      case 401 || 403:
        return const ReadwiseException(ReadwiseFailure.badToken);
      case 429:
        final after = int.tryParse(res.headers['retry-after'] ?? '');
        return ReadwiseException(
          ReadwiseFailure.rateLimited,
          retryAfter: after == null ? null : Duration(seconds: after),
        );
      default:
        return ReadwiseException(
          ReadwiseFailure.server,
          detail: 'HTTP ${res.statusCode}',
        );
    }
  }

  void close() => _client.close();
}

/// The `POST highlights/` body for [highlights] of [book]: category
/// `books`, located by their position in the text (`location_type`
/// `order`, the token index — stable as highlights come and go), stamped
/// with when they were made. Readwise itself also merges exact repeats.
Map<String, Object?> readwisePayload({
  required ExportBook book,
  required List<ExportHighlight> highlights,
}) {
  String cap(String s, int n) => s.length <= n ? s : s.substring(0, n);
  return {
    'highlights': [
      for (final h in highlights)
        {
          'text': cap(h.text, ReadwiseClient.maxText),
          'title': cap(book.title, ReadwiseClient.maxTitle),
          if (book.author.trim().isNotEmpty)
            'author': cap(book.author.trim(), ReadwiseClient.maxAuthor),
          'source_type': 'kachaow_reader',
          'category': book.source != null && book.source!.isNotEmpty
              ? 'articles'
              : 'books',
          if (book.source case final s? when s.isNotEmpty) 'source_url': s,
          if (h.hasNote) 'note': cap(h.note!, ReadwiseClient.maxNote),
          'location': h.startToken + 1,
          'location_type': 'order',
          'highlighted_at': h.createdAt.toUtc().toIso8601String(),
        },
    ],
  };
}

/// Sends a book's highlights that Readwise doesn't have yet (per
/// [ReadwiseSentLedger]) and records them. Throws [ReadwiseException].
Future<ReadwiseSendResult> sendBookToReadwise({
  required ReadwiseClient client,
  required ReadwiseTokenStore tokens,
  required ReadwiseSentLedger ledger,
  required String bookId,
  required ExportBook book,
  required List<ExportHighlight> highlights,
}) async {
  final token = await tokens.read();
  if (token == null) {
    throw const ReadwiseException(ReadwiseFailure.notConnected);
  }
  final todo = ledger.pending(bookId, highlights);
  final ids = [for (final h in highlights) h.id];
  if (todo.isEmpty) {
    return ReadwiseSendResult(sent: 0, skipped: highlights.length);
  }
  await client.post(
    token,
    book: book,
    highlights: todo,
    onChunkSent: (chunk) => ledger.markSent(bookId, chunk, current: ids),
  );
  return ReadwiseSendResult(
    sent: todo.length,
    skipped: highlights.length - todo.length,
  );
}
