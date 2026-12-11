import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import 'catalog_models.dart';

/// Project Gutenberg's official OPDS 1.x (Atom) feeds: URLs and parsers.
/// Pure functions, tested against saved fixtures.
abstract final class GutenbergOpds {
  static const String host = 'www.gutenberg.org';

  /// The most downloaded books in [language].
  static Uri popular(CatalogLanguage language) => Uri.https(
    host,
    '/ebooks/search.opds/',
    {'query': 'l.${language.code}', 'sort_order': 'downloads'},
  );

  /// A search for [query] in [language] (Gutenberg's `l.xx` filter).
  static Uri search(String query, CatalogLanguage language) => Uri.https(
    host,
    '/ebooks/search.opds/',
    {'query': '${query.trim()} l.${language.code}'},
  );

  /// One book's acquisition feed (download links, rights, cover).
  static Uri book(String ebookNumber) =>
      Uri.https(host, '/ebooks/$ebookNumber.opds');

  /// The cover Gutenberg generates or scans for every book.
  static Uri cover(String ebookNumber) => Uri.https(
    host,
    '/cache/epub/$ebookNumber/pg$ebookNumber.cover.medium.jpg',
  );

  static final RegExp _bookId = RegExp(r'/ebooks/(\d+)(?:\.opds)?$');

  /// The books in a search / listing feed. Navigation entries ("Authors",
  /// "Subjects", "Bookshelves" matches) are skipped; generic data-URI
  /// thumbnails are replaced by the book's real cover URL.
  static List<CatalogBook> parseListing(
    String xml, {
    required CatalogLanguage language,
  }) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xml);
    } on XmlException {
      return const [];
    }
    final out = <CatalogBook>[];
    final seen = <String>{};
    for (final entry in doc.findAllElements('entry')) {
      final id = _text(entry, 'id');
      final m = id == null ? null : _bookId.firstMatch(id);
      if (m == null) continue;
      final number = m.group(1)!;
      if (!seen.add(number)) continue;
      final title = _clean(_text(entry, 'title'));
      if (title.isEmpty) continue;
      var author = _clean(_text(entry, 'content'));
      if (author.isEmpty) {
        author = _clean(
          entry
              .findElements('author')
              .firstOrNull
              ?.findElements('name')
              .firstOrNull
              ?.innerText,
        );
        author = displayAuthor(author);
      }
      out.add(
        CatalogBook(
          source: CatalogSource.gutenberg,
          key: number,
          title: title,
          author: author,
          language: language,
          coverUrl: cover(number),
        ),
      );
    }
    return out;
  }

  /// "Dickens, Charles" → "Charles Dickens"; leaves other forms alone.
  static String displayAuthor(String name) {
    final parts = name.split(', ');
    if (parts.length != 2 || parts[1].contains(RegExp(r'\d'))) return name;
    return '${parts[1]} ${parts[0]}';
  }

  /// Download details from a book's acquisition feed.
  static GutenbergBookDetail? parseBook(String xml) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xml);
    } on XmlException {
      return null;
    }
    Uri? epub;
    var epubHasImages = false;
    Uri? coverUrl;
    String? rights;
    String? language;
    String? title;
    String? author;
    for (final entry in doc.findAllElements('entry')) {
      rights ??= _text(entry, 'rights');
      title ??= _text(entry, 'title');
      language ??= _text(entry, 'dcterms:language');
      author ??= entry
          .findElements('author')
          .firstOrNull
          ?.findElements('name')
          .firstOrNull
          ?.innerText;
      for (final link in entry.findElements('link')) {
        final rel = link.getAttribute('rel') ?? '';
        final type = link.getAttribute('type') ?? '';
        final href = link.getAttribute('href');
        if (href == null || href.startsWith('data:')) continue;
        final url = Uri.parse('https://$host').resolve(href);
        if (rel == 'http://opds-spec.org/acquisition' &&
            type == 'application/epub+zip') {
          final label = (link.getAttribute('title') ?? '').toLowerCase();
          final images =
              href.contains('.images') ||
              (label.contains('image') && !label.contains('no image'));
          // Prefer the edition with pictures; otherwise the first EPUB.
          if (epub == null || (images && !epubHasImages)) {
            epub = url;
            epubHasImages = images;
          }
        } else if (rel == 'http://opds-spec.org/image') {
          coverUrl ??= url;
        }
      }
    }
    if (epub == null) return null;
    return GutenbergBookDetail(
      epubUrl: epub,
      coverUrl: coverUrl,
      rights: rights?.trim(),
      languageCode: language?.trim(),
      title: _clean(title),
      author: displayAuthor(_clean(author)),
    );
  }

  /// Whether Gutenberg's rights line allows us to offer the book.
  static bool isPublicDomain(String? rights) =>
      rights != null && rights.toLowerCase().contains('public domain');

  static String? _text(XmlElement e, String name) =>
      e.findElements(name).firstOrNull?.innerText;

  static String _clean(String? s) =>
      (s ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// What a book's acquisition feed says.
@immutable
class GutenbergBookDetail {
  const GutenbergBookDetail({
    required this.epubUrl,
    required this.title,
    required this.author,
    this.coverUrl,
    this.rights,
    this.languageCode,
  });

  final Uri epubUrl;
  final Uri? coverUrl;

  /// E.g. "Public domain in the USA."
  final String? rights;
  final String? languageCode;
  final String title;
  final String author;
}
