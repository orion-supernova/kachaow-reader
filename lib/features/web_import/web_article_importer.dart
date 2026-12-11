import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../ingestion/extractors/web/readability.dart';
import '../../ingestion/extractors/web/web_bundle.dart';
import '../library/import_service.dart';
import 'web_fetcher.dart';
import 'web_link.dart';

export '../../ingestion/extractors/web/readability.dart'
    show WebArticleException, WebArticleProblem;
export 'web_fetcher.dart' show WebFetchException, WebFetchProblem;

/// Where a web import is: fetching the page, reading it, then saving its
/// pictures ([done] of [total]).
@immutable
class WebImportProgress {
  const WebImportProgress.page() : pictures = false, done = 0, total = 0;
  const WebImportProgress.pictures(this.done, this.total) : pictures = true;

  final bool pictures;
  final int done;
  final int total;
}

/// Thrown when the user cancels a web import.
class WebImportCancelled implements Exception {
  const WebImportCancelled();
}

final webFetcherProvider = Provider<WebFetcher>((ref) {
  final f = WebFetcher();
  ref.onDispose(f.close);
  return f;
});

final webArticleImporterProvider = Provider<WebArticleImporter>(
  (ref) => WebArticleImporter(ref.watch(webFetcherProvider)),
);

/// Turns a link into something the ordinary import flow takes: a web
/// article becomes a [WebBundle] file (`.web`), and a link straight to a
/// book file (a PDF, an EPUB…) becomes that file.
class WebArticleImporter {
  WebArticleImporter(this._fetcher);

  final WebFetcher _fetcher;

  /// Pictures kept per article; a gallery can't stall the import.
  static const int maxPictures = 40;

  /// Time allowed for all pictures together; whatever hasn't arrived by
  /// then is left out and the article imports without it.
  static const Duration picturesBudget = Duration(seconds: 30);

  /// Fetches [url] and prepares it for import.
  ///
  /// Throws [WebFetchException] (network, HTTP, size, type),
  /// [WebArticleException] (no article, paywall, script-built page) or
  /// [WebImportCancelled].
  Future<PickedFile> prepare(
    Uri url, {
    void Function(WebImportProgress progress)? onProgress,
    bool Function()? isCancelled,
    String? acceptLanguage,
  }) async {
    void checkCancelled() {
      if (isCancelled?.call() ?? false) throw const WebImportCancelled();
    }

    onProgress?.call(const WebImportProgress.page());
    final page = await _fetcher.fetchPage(url, acceptLanguage: acceptLanguage);
    checkCancelled();

    if (!page.isHtml) {
      final book = bookFileFor(page);
      if (book == null) {
        throw WebFetchException(WebFetchProblem.unsupported, page.contentType);
      }
      return book;
    }

    final html = page.decodeText();
    final pageUrl = page.url;
    final article = kIsWeb
        ? extractWebArticle(html, pageUrl)
        : await Isolate.run(() => extractWebArticle(html, pageUrl));
    checkCancelled();

    final images = await _fetchPictures(
      article,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    checkCancelled();

    final bundle = WebBundle(
      url: pageUrl.toString(),
      title: article.title,
      html: article.html,
      byline: article.byline,
      siteName: article.siteName,
      language: article.language,
      excerpt: article.excerpt,
      published: article.published,
      images: images,
    );
    final bytes = kIsWeb
        ? bundle.encode()
        : await Isolate.run(bundle.encode);
    return PickedFile(
      name: webArticleFileName(article.title, kWebArticleFormat),
      bytes: bytes,
      // Keyed on the article's address, not the bytes (which change with
      // every fetch), so adding the same article again is recognised as
      // the same book before it is parsed.
      hash: webArticleHash(pageUrl),
    );
  }

  Future<Map<String, Uint8List>> _fetchPictures(
    WebArticle article, {
    void Function(WebImportProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final urls = [
      for (final u in article.imageUrls)
        if (u.startsWith('http://') || u.startsWith('https://')) u,
    ].take(maxPictures).toList();
    final out = <String, Uint8List>{};
    if (urls.isEmpty) return out;

    var done = 0;
    onProgress?.call(WebImportProgress.pictures(0, urls.length));
    final deadline = DateTime.now().add(picturesBudget);
    var next = 0;

    Future<void> worker() async {
      while (next < urls.length) {
        if (isCancelled?.call() ?? false) return;
        if (DateTime.now().isAfter(deadline)) return;
        final u = urls[next++];
        final uri = Uri.tryParse(u);
        final bytes = uri == null
            ? null
            : await _fetcher.fetchImage(uri, referer: article.url);
        if (bytes != null) out[u] = bytes;
        done++;
        onProgress?.call(WebImportProgress.pictures(done, urls.length));
      }
    }

    await Future.wait([for (var i = 0; i < 4; i++) worker()]).timeout(
      picturesBudget + const Duration(seconds: 2),
      onTimeout: () => const [],
    );
    // Keep reading order (the map's insertion order follows arrival).
    return {
      for (final u in urls) u: ?out[u],
    };
  }
}

/// The duplicate-check key for an article at [url]: the same article
/// shared twice (with different tracking tags, `www.` or `amp`) matches.
String webArticleHash(Uri url) => ImportService.sha256Hex(
  Uint8List.fromList(utf8.encode('web:${canonicalArticleUrl(url)}')),
);

/// MIME types of book files a link may point straight at.
const Map<String, String> _bookMimeTypes = {
  'application/pdf': 'pdf',
  'application/epub+zip': 'epub',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
      'docx',
  'application/rtf': 'rtf',
  'text/rtf': 'rtf',
  'application/vnd.oasis.opendocument.text': 'odt',
  'application/x-fictionbook+xml': 'fb2',
  'application/x-mobipocket-ebook': 'mobi',
  'text/markdown': 'md',
  'text/plain': 'txt',
};

/// A link that points at a book file rather than a page: that file, named
/// so the importer knows its format. Null if it isn't one.
@visibleForTesting
PickedFile? bookFileFor(FetchedResource r) {
  final segments = r.url.pathSegments.where((s) => s.isNotEmpty).toList();
  final last = segments.isEmpty ? '' : Uri.decodeComponent(segments.last);
  final dot = last.lastIndexOf('.');
  final ext = dot < 0 ? '' : last.substring(dot + 1).toLowerCase();
  String? format;
  if (kSupportedExtensions.contains(ext) &&
      ext != 'html' &&
      ext != 'htm' &&
      ext != 'xhtml') {
    format = ext;
  } else {
    format = _bookMimeTypes[r.contentType];
  }
  if (format == null) return null;
  final name = (dot > 0 && ext == format)
      ? last
      : '${dot > 0 ? last.substring(0, dot) : (last.isEmpty ? r.url.host : last)}.$format';
  return PickedFile(name: name, bytes: r.bytes);
}
