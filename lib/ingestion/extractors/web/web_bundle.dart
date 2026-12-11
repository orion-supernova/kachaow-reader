import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// File extension (and stored book format) of a saved web article.
const String kWebArticleFormat = 'web';

/// A fetched web article packed into one file, so it travels through the
/// ordinary import flow (duplicate check, ingest isolate, preview, commit)
/// exactly like a book picked from disk.
///
/// It is a small zip: `article.json` (metadata and the picture map),
/// `article.html` (the cleaned article) and `img/<n>` (the pictures it
/// shows, as downloaded). Never written to disk by the app; it only lives
/// in memory between fetching and importing.
class WebBundle {
  const WebBundle({
    required this.url,
    required this.title,
    required this.html,
    this.byline,
    this.siteName,
    this.language,
    this.excerpt,
    this.published,
    this.images = const {},
  });

  final String url;
  final String title;
  final String html;
  final String? byline;
  final String? siteName;
  final String? language;
  final String? excerpt;
  final String? published;

  /// Absolute picture URL (as written in [html]) → its bytes.
  final Map<String, Uint8List> images;

  Uint8List encode() {
    final archive = Archive();
    final names = <String, String>{};
    var i = 0;
    for (final e in images.entries) {
      final name = 'img/${i++}';
      names[e.key] = name;
      // Pictures are already compressed; storing them is faster.
      archive.addFile(ArchiveFile.noCompress(name, e.value.length, e.value));
    }
    archive
      ..addFile(
        ArchiveFile.string(
          'article.json',
          jsonEncode({
            'v': 1,
            'url': url,
            'title': title,
            'byline': ?byline,
            'siteName': ?siteName,
            'language': ?language,
            'excerpt': ?excerpt,
            'published': ?published,
            'images': names,
          }),
        ),
      )
      ..addFile(ArchiveFile.string('article.html', html));
    return ZipEncoder().encodeBytes(archive);
  }

  /// Null when [bytes] is not a web bundle.
  static WebBundle? decode(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: false);
      final metaBytes = archive.find('article.json')?.readBytes();
      final htmlBytes = archive.find('article.html')?.readBytes();
      if (metaBytes == null || htmlBytes == null) return null;
      final meta = jsonDecode(utf8.decode(metaBytes)) as Map<String, Object?>;
      final images = <String, Uint8List>{};
      final map = meta['images'];
      if (map is Map) {
        map.forEach((url, name) {
          final b = archive.find('$name')?.readBytes();
          if (b != null) images['$url'] = b;
        });
      }
      String? s(String k) => meta[k] is String ? meta[k] as String : null;
      return WebBundle(
        url: s('url') ?? '',
        title: s('title') ?? '',
        html: utf8.decode(htmlBytes, allowMalformed: true),
        byline: s('byline'),
        siteName: s('siteName'),
        language: s('language'),
        excerpt: s('excerpt'),
        published: s('published'),
        images: images,
      );
    } catch (_) {
      return null;
    }
  }
}
