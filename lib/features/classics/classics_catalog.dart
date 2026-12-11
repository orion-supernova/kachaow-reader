import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers.dart' show sharedPrefsProvider;
import '../library/import_service.dart';
import 'catalog_models.dart';
import 'gutenberg_opds.dart';
import 'wikisource.dart';

/// The Free classics catalogs: Project Gutenberg (OPDS) for English and
/// Vikikaynak (MediaWiki API) for Turkish.
///
/// Polite by design: a request is only made when the reader opens a
/// language, submits a search or taps a book (no crawling, no prefetching,
/// no paging behind their back); listings are cached in memory and on disk
/// for [cacheTtl]; every request carries the same generic app
/// [userAgent] and no personal data.
class ClassicsCatalog {
  ClassicsCatalog({
    http.Client? client,
    SharedPreferences? prefs,
    DateTime Function()? now,
  }) : _client = client ?? http.Client(),
       _prefs = prefs,
       _now = now ?? DateTime.now;

  final http.Client _client;
  final SharedPreferences? _prefs;
  final DateTime Function() _now;

  static const String userAgent = 'KaChaowReader/1.0 (+https://walhallaa.com)';
  static const Duration cacheTtl = Duration(hours: 24);
  static const Duration timeout = Duration(seconds: 25);
  static const int maxDownloadBytes = 40 << 20;
  static const String _prefsKey = 'classics.cache.v1';
  static const int _maxCachedListings = 24;

  final Map<String, (DateTime, List<CatalogBook>)> _memory = {};

  /// What to show before any search: Gutenberg's most popular books in
  /// English, the curated Vikikaynak collections in Turkish (no request).
  Future<List<CatalogBook>> browse(CatalogLanguage language) async {
    if (language == CatalogLanguage.turkish) {
      return [for (final c in kWikisourceCollections) c.asBook];
    }
    return _cached(
      'browse:${language.code}',
      () async => GutenbergOpds.parseListing(
        await _getText(GutenbergOpds.popular(language)),
        language: language,
      ),
    );
  }

  /// Books matching [query] in [language].
  Future<List<CatalogBook>> search(
    String query,
    CatalogLanguage language,
  ) async {
    final q = query.trim();
    if (q.isEmpty) return browse(language);
    return _cached('search:${language.code}:${q.toLowerCase()}', () async {
      if (language == CatalogLanguage.turkish) {
        return Wikisource.parseSearch(await _getText(Wikisource.search(q)));
      }
      return GutenbergOpds.parseListing(
        await _getText(GutenbergOpds.search(q, language)),
        language: language,
      );
    });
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
