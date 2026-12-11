import 'dart:async';
import 'dart:io' show SocketException, HandshakeException, HttpException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../ingestion/extractors/text_decoding.dart';

/// Why a link could not be fetched.
enum WebFetchProblem {
  /// No connection, DNS failure, timeout.
  offline,

  /// 404 / 410.
  notFound,

  /// 401 / 403 / 429 / 451: the site turns automated readers away.
  blocked,

  /// 5xx.
  serverError,

  /// Larger than [WebFetcher.maxPageBytes].
  tooLarge,

  /// Not HTML, and not a book format the importer reads.
  unsupported,
}

class WebFetchException implements Exception {
  const WebFetchException(this.problem, [this.detail]);
  final WebFetchProblem problem;
  final String? detail;

  @override
  String toString() => 'WebFetchException(${problem.name}, $detail)';
}

/// A fetched resource: its final address (after redirects), bytes, and
/// declared content type.
class FetchedResource {
  const FetchedResource({
    required this.url,
    required this.bytes,
    this.contentType = '',
    this.charset,
  });

  final Uri url;
  final Uint8List bytes;

  /// Lowercase media type without parameters (`text/html`), or ''.
  final String contentType;

  /// The `charset` parameter of the Content-Type header, if any.
  final String? charset;

  bool get isHtml =>
      contentType.isEmpty ||
      contentType == 'text/html' ||
      contentType == 'application/xhtml+xml' ||
      // Some servers say text/plain for pages; sniff those.
      (contentType == 'text/plain' && _looksLikeHtml(bytes));

  /// The page as text: the HTTP charset when it names one we can decode
  /// (and the bytes aren't plainly UTF-8), else the page's own `<meta
  /// charset>` and detection (Turkish legacy code pages included).
  String decodeText() {
    final cs = charset;
    if (cs != null) {
      final name = normalizeCharsetName(cs);
      if (name != null && name != 'utf8' && !_isValidUtf8(bytes)) {
        final decoded = decodeWithCharset(bytes, cs);
        if (decoded != null) return decoded;
      } else if (name == 'utf8') {
        final decoded = decodeWithCharset(bytes, cs);
        if (decoded != null) return decoded;
      }
    }
    return decodeHtmlBytes(bytes);
  }
}

bool _looksLikeHtml(Uint8List b) {
  final head = String.fromCharCodes(
    b.length > 512 ? Uint8List.sublistView(b, 0, 512) : b,
  ).toLowerCase();
  return head.contains('<html') || head.contains('<!doctype html');
}

bool _isValidUtf8(Uint8List b) {
  var i = 0;
  while (i < b.length) {
    final c = b[i];
    int n;
    if (c < 0x80) {
      n = 0;
    } else if (c >= 0xC2 && c <= 0xDF) {
      n = 1;
    } else if (c >= 0xE0 && c <= 0xEF) {
      n = 2;
    } else if (c >= 0xF0 && c <= 0xF4) {
      n = 3;
    } else {
      return false;
    }
    if (i + n >= b.length && n > 0) return false;
    for (var k = 1; k <= n; k++) {
      if (b[i + k] & 0xC0 != 0x80) return false;
    }
    i += n + 1;
  }
  return true;
}

/// Fetches web pages and their pictures for the article importer.
///
/// Sends an ordinary browser's headers (many sites refuse anything else),
/// follows redirects, caps sizes and time, and turns HTTP and network
/// failures into [WebFetchException]s the UI words kindly.
class WebFetcher {
  WebFetcher({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const int maxPageBytes = 12 << 20;
  static const int maxImageBytes = 12 << 20;
  static const Duration pageTimeout = Duration(seconds: 25);
  static const Duration imageTimeout = Duration(seconds: 15);

  /// A current mobile Safari's identity: sites serve it their normal,
  /// server-rendered article page.
  static const String userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 '
      'Mobile/15E148 Safari/604.1';

  Future<FetchedResource> fetchPage(Uri url, {String? acceptLanguage}) =>
      _get(
        url,
        accept:
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        acceptLanguage: acceptLanguage,
        maxBytes: maxPageBytes,
        timeout: pageTimeout,
      );

  /// A picture, or null on any failure (pictures are optional).
  Future<Uint8List?> fetchImage(Uri url, {Uri? referer}) async {
    try {
      final r = await _get(
        url,
        accept: 'image/avif,image/webp,image/png,image/jpeg,image/*;q=0.8',
        maxBytes: maxImageBytes,
        timeout: imageTimeout,
        referer: referer,
      );
      if (r.contentType.isNotEmpty &&
          !r.contentType.startsWith('image/') &&
          r.contentType != 'application/octet-stream') {
        return null;
      }
      return r.bytes;
    } catch (_) {
      return null;
    }
  }

  Future<FetchedResource> _get(
    Uri url, {
    required String accept,
    required int maxBytes,
    required Duration timeout,
    String? acceptLanguage,
    Uri? referer,
  }) async {
    final request = http.Request('GET', url)
      ..followRedirects = true
      ..maxRedirects = 8
      ..headers.addAll({
        'User-Agent': userAgent,
        'Accept': accept,
        'Accept-Language': acceptLanguage ?? 'en-US,en;q=0.9,tr;q=0.8',
        'Referer': ?referer?.toString(),
      });
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw const WebFetchException(WebFetchProblem.offline, 'timeout');
    } on SocketException catch (e) {
      throw WebFetchException(WebFetchProblem.offline, e.message);
    } on HandshakeException catch (e) {
      throw WebFetchException(WebFetchProblem.offline, e.message);
    } on HttpException catch (e) {
      throw WebFetchException(WebFetchProblem.offline, e.message);
    } on http.ClientException catch (e) {
      throw WebFetchException(WebFetchProblem.offline, e.message);
    }

    final status = response.statusCode;
    if (status >= 400) {
      // Drain so the connection can be reused.
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw WebFetchException(switch (status) {
        404 || 410 => WebFetchProblem.notFound,
        401 || 402 || 403 || 429 || 451 => WebFetchProblem.blocked,
        >= 500 => WebFetchProblem.serverError,
        _ => WebFetchProblem.notFound,
      }, 'HTTP $status');
    }
    final declared = response.contentLength;
    if (declared != null && declared > maxBytes) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw const WebFetchException(WebFetchProblem.tooLarge);
    }

    final builder = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        builder.add(chunk);
        if (builder.length > maxBytes) {
          throw const WebFetchException(WebFetchProblem.tooLarge);
        }
      }
    } on TimeoutException {
      throw const WebFetchException(WebFetchProblem.offline, 'timeout');
    } on WebFetchException {
      rethrow;
    } catch (e) {
      throw WebFetchException(WebFetchProblem.offline, '$e');
    }

    final header = response.headers['content-type'] ?? '';
    final parts = header.split(';');
    final type = parts.first.trim().toLowerCase();
    String? charset;
    for (final p in parts.skip(1)) {
      final kv = p.split('=');
      if (kv.length == 2 && kv[0].trim().toLowerCase() == 'charset') {
        charset = kv[1].trim().replaceAll('"', '').replaceAll("'", '');
      }
    }
    final finalUrl = response is http.BaseResponseWithUrl
        ? (response as http.BaseResponseWithUrl).url
        : url;
    return FetchedResource(
      url: finalUrl,
      bytes: builder.takeBytes(),
      contentType: type,
      charset: (charset == null || charset.isEmpty) ? null : charset,
    );
  }

  void close() => _client.close();
}
