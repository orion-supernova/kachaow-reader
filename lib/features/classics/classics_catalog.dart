import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers.dart' show sharedPrefsProvider;
import '../library/import_service.dart';
import 'catalog_models.dart';
import 'gutenberg_catalog.dart';
import 'gutenberg_opds.dart';
import 'wikisource.dart';

/// The Free classics catalogs: Project Gutenberg for English and
/// Vikikaynak (MediaWiki API) for Turkish.
///
/// English is searched on the device in Gutenberg's offline catalog
/// ([GutenbergCatalog]), downloaded on the first English search and
/// refreshed at most weekly; browsing shows a built-in list and makes no
/// request. A download goes ahead only if Gutenberg's rights line for
/// the book says public domain; files come from its official file URLs.
///
/// Polite by design: a request is only made when the reader submits a
/// search or taps a book (no crawling, no prefetching, no paging behind
/// their back); Vikikaynak listings are cached in memory and on disk for
/// [cacheTtl]; every request carries the same generic app [userAgent]
/// and no personal data.
class ClassicsCatalog {
  ClassicsCatalog({
    http.Client? client,
    SharedPreferences? prefs,
    DateTime Function()? now,
    Future<Directory> Function()? cacheDir,
  }) : _client = client ?? http.Client(),
       _prefs = prefs,
       _now = now ?? DateTime.now,
       _cacheDir = cacheDir ?? getApplicationCacheDirectory {
    // Older versions cached Gutenberg searches made through
    // `/ebooks/search`; English is searched locally now.
    if (prefs?.containsKey(_legacyPrefsKey) ?? false) {
      unawaited(prefs!.remove(_legacyPrefsKey));
    }
  }

  final http.Client _client;
  final SharedPreferences? _prefs;
  final DateTime Function() _now;
  final Future<Directory> Function() _cacheDir;

  static const String userAgent = 'KaChaowReader/1.0 (+https://walhallaa.com)';
  static const Duration cacheTtl = Duration(hours: 24);
  static const Duration timeout = Duration(seconds: 25);
  static const int maxDownloadBytes = 40 << 20;
  static const String _prefsKey = 'classics.cache.v2';
  static const String _legacyPrefsKey = 'classics.cache.v1';

  /// The offline catalog's file name in the app's cache directory.
  static const String catalogFileName = 'pg_catalog.csv.gz';
  static const int _maxCachedListings = 24;

  final Map<String, (DateTime, List<CatalogBook>)> _memory = {};

  /// What to show before any search, with no request: well-loved
  /// Gutenberg books in English, the curated Vikikaynak collections in
  /// Turkish.
  Future<List<CatalogBook>> browse(CatalogLanguage language) async {
    if (language == CatalogLanguage.turkish) {
      return [for (final c in kWikisourceCollections) c.asBook];
    }
    return popularBooks();
  }

  /// [kGutenbergPopular] as catalog books.
  static List<CatalogBook> popularBooks() => [
    for (final (number, title, authors) in kGutenbergPopular)
      GutenbergEntry(
        number: number,
        title: title,
        author: GutenbergCatalog.displayAuthors(
          GutenbergPerson.parseAll(authors),
        ),
      ).asBook(CatalogLanguage.english),
  ];

  static final Set<String> _popularNumbers = {
    for (final (number, _, _) in kGutenbergPopular) number,
  };

  /// Books matching [query] in [language].
  Future<List<CatalogBook>> search(
    String query,
    CatalogLanguage language,
  ) async {
    final q = query.trim();
    if (q.isEmpty) return browse(language);
    if (language == CatalogLanguage.english) {
      final index = await _englishIndex();
      return [
        for (final e in GutenbergCatalog.search(
          index,
          q,
          popular: _popularNumbers,
        ))
          e.asBook(language),
      ];
    }
    return _cached(
      'search:${language.code}:${q.toLowerCase()}',
      () async => Wikisource.parseSearch(await _getText(Wikisource.search(q))),
    );
  }

  Future<List<GutenbergEntry>>? _index;
  DateTime? _indexAt;

  /// The searchable English catalog, loaded once per [refreshEvery]. A
  /// failed load is forgotten so "Try again" really tries again.
  Future<List<GutenbergEntry>> _englishIndex() {
    final now = _now();
    final at = _indexAt;
    final current = _index;
    if (current != null &&
        at != null &&
        now.difference(at) < GutenbergCatalog.refreshEvery) {
      return current;
    }
    final next = _loadIndex(now);
    _index = next;
    _indexAt = now;
    next.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_index, next)) _index = null;
      },
    );
    return next;
  }

  Future<List<GutenbergEntry>> _loadIndex(DateTime now) async {
    final dir = await _cacheDir();
    final file = File('${dir.path}/classics/$catalogFileName');
    final exists = await file.exists();
    final fresh =
        exists &&
        now.difference(await file.lastModified()) <
            GutenbergCatalog.refreshEvery;
    if (!fresh) {
      try {
        final bytes = await _downloadCatalog();
        await file.parent.create(recursive: true);
        final part = File('${file.path}.part');
        await part.writeAsBytes(bytes, flush: true);
        await part.rename(file.path);
      } on CatalogException {
        // A week-old catalog beats none (offline, Gutenberg busy).
        if (!exists) rethrow;
      }
    }
    final entries = await GutenbergCatalog.parseFileInBackground(
      file.path,
      language: CatalogLanguage.english.code,
    );
    if (entries.isEmpty) {
      throw const CatalogException(CatalogProblem.server, 'empty catalog');
    }
    return entries;
  }

  /// The gzipped CSV, or the plain one if that is ever missing.
  Future<Uint8List> _downloadCatalog() async {
    Uint8List bytes;
    try {
      bytes = await _getBytes(GutenbergCatalog.csvGzUrl);
    } on CatalogException catch (e) {
      if (e.problem != CatalogProblem.server) rethrow;
      bytes = await _getBytes(GutenbergCatalog.csvUrl);
    }
    if (!GutenbergCatalog.looksLikeCatalog(bytes)) {
      throw const CatalogException(CatalogProblem.server, 'not a catalog');
    }
    return bytes;
  }

  /// Downloads [book] as a file the import pipeline understands: the
  /// Gutenberg EPUB (after checking its rights line), or a Markdown book
  /// built from the Vikikaynak page(s). [onProgress] gets 0..1 when known.
  Future<PickedFile> download(
    CatalogBook book, {
    void Function(double? fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    switch (book.source) {
      case CatalogSource.gutenberg:
        final detail = GutenbergOpds.parseBook(
          await _getText(GutenbergOpds.book(book.key)),
        );
        if (detail == null) {
          throw const CatalogException(CatalogProblem.server, 'no epub');
        }
        if (!GutenbergOpds.isPublicDomain(detail.rights)) {
          throw CatalogException(CatalogProblem.notFree, detail.rights);
        }
        final bytes = await _getBytes(
          detail.epubUrl,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        return PickedFile(name: 'pg${book.key}.epub', bytes: bytes);
      case CatalogSource.wikisource:
        final titles = book.isCollection
            ? Wikisource.parseCategoryMembers(
                await _getText(
                  Wikisource.categoryMembers(book.collectionCategory!),
                ),
              )
            : [book.key];
        if (titles.isEmpty) {
          throw const CatalogException(CatalogProblem.server, 'empty');
        }
        final texts = <String, String>{};
        for (var i = 0; i < titles.length; i += Wikisource.batch) {
          if (isCancelled?.call() ?? false) throw const _Cancelled();
          final chunk = titles.sublist(
            i,
            (i + Wikisource.batch).clamp(0, titles.length),
          );
          texts.addAll(
            Wikisource.parsePages(await _getText(Wikisource.pages(chunk))),
          );
          onProgress?.call((i + chunk.length) / titles.length);
        }
        final pages = [
          for (final t in titles)
            if (texts[t] case final text?) (t, text),
        ];
        if (pages.isEmpty) {
          throw const CatalogException(CatalogProblem.server, 'no text');
        }
        final author = book.isCollection
            ? book.author
            : (Wikisource.authorOf(pages.first.$2) ?? book.author);
        final md = Wikisource.buildBook(
          title: book.title,
          author: author,
          pages: pages,
        );
        final safe = book.key.replaceAll(
          RegExp(r'[^\p{L}\p{N}]+', unicode: true),
          '-',
        );
        return PickedFile(
          name: 'vikikaynak-$safe.md',
          bytes: Uint8List.fromList(utf8.encode(md)),
        );
    }
  }

  Future<List<CatalogBook>> _cached(
    String key,
    Future<List<CatalogBook>> Function() load,
  ) async {
    final now = _now();
    final hit = _memory[key] ?? _readDisk(key);
    if (hit != null && now.difference(hit.$1) < cacheTtl) {
      _memory[key] = hit;
      return hit.$2;
    }
    final books = await load();
    _memory[key] = (now, books);
    _writeDisk(key, now, books);
    return books;
  }

  (DateTime, List<CatalogBook>)? _readDisk(String key) {
    final raw = _prefs?.getString(_prefsKey);
    if (raw == null) return null;
    try {
      final all = jsonDecode(raw) as Map<String, dynamic>;
      final e = all[key];
      if (e is! Map) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(e['at'] as int);
      final books = [
        for (final j in (e['books'] as List)) ?CatalogBook.fromJson(j),
      ];
      return (at, books);
    } catch (_) {
      return null;
    }
  }

  void _writeDisk(String key, DateTime at, List<CatalogBook> books) {
    final prefs = _prefs;
    if (prefs == null) return;
    Map<String, dynamic> all;
    try {
      all = (jsonDecode(prefs.getString(_prefsKey) ?? '{}') as Map)
          .cast<String, dynamic>();
    } catch (_) {
      all = {};
    }
    all[key] = {
      'at': at.millisecondsSinceEpoch,
      'books': [for (final b in books) b.toJson()],
    };
    // Keep the newest few listings.
    if (all.length > _maxCachedListings) {
      final keys = all.keys.toList()
        ..sort(
          (a, b) => ((all[a] as Map)['at'] as int).compareTo(
            (all[b] as Map)['at'] as int,
          ),
        );
      for (final k in keys.take(all.length - _maxCachedListings)) {
        all.remove(k);
      }
    }
    unawaited(prefs.setString(_prefsKey, jsonEncode(all)));
  }

  Map<String, String> get _headers => const {'User-Agent': userAgent};

  Future<String> _getText(Uri url) async {
    final bytes = await _getBytes(url, maxBytes: 8 << 20);
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<Uint8List> _getBytes(
    Uri url, {
    int maxBytes = maxDownloadBytes,
    void Function(double? fraction)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final request = http.Request('GET', url)
      ..followRedirects = true
      ..maxRedirects = 6
      ..headers.addAll(_headers);
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(timeout);
    } on TimeoutException {
      throw const CatalogException(CatalogProblem.offline, 'timeout');
    } on SocketException catch (e) {
      throw CatalogException(CatalogProblem.offline, e.message);
    } on HandshakeException catch (e) {
      throw CatalogException(CatalogProblem.offline, e.message);
    } on http.ClientException catch (e) {
      throw CatalogException(CatalogProblem.offline, e.message);
    }
    if (response.statusCode >= 400) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw CatalogException(
        CatalogProblem.server,
        'HTTP ${response.statusCode}',
      );
    }
    final total = response.contentLength;
    if (total != null && total > maxBytes) {
      unawaited(response.stream.drain<void>().catchError((_) {}));
      throw const CatalogException(CatalogProblem.tooLarge);
    }
    final builder = BytesBuilder(copy: false);
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        if (isCancelled?.call() ?? false) throw const _Cancelled();
        builder.add(chunk);
        if (builder.length > maxBytes) {
          throw const CatalogException(CatalogProblem.tooLarge);
        }
        if (total != null && total > 0) {
          onProgress?.call((builder.length / total).clamp(0.0, 1.0));
        } else {
          onProgress?.call(null);
        }
      }
    } on TimeoutException {
      throw const CatalogException(CatalogProblem.offline, 'timeout');
    } on CatalogException {
      rethrow;
    } on _Cancelled {
      rethrow;
    } catch (e) {
      throw CatalogException(CatalogProblem.offline, '$e');
    }
    return builder.takeBytes();
  }
}

/// Thrown when the reader cancels a download.
class _Cancelled implements Exception {
  const _Cancelled();
}

/// Whether [error] is a cancelled download.
bool isCatalogCancel(Object error) => error is _Cancelled;

final classicsCatalogProvider = Provider<ClassicsCatalog>((ref) {
  SharedPreferences? prefs;
  try {
    prefs = ref.read(sharedPrefsProvider);
  } catch (_) {}
  return ClassicsCatalog(prefs: prefs);
});
