import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

/// Project Gutenberg's per-book OPDS 1.x (Atom) feed and file URLs: the
/// download side of Free classics. Searching uses the offline catalog
/// (`gutenberg_catalog.dart`), never `/ebooks/search`, which Gutenberg's
/// robots.txt disallows. Pure functions, tested against saved fixtures.
abstract final class GutenbergOpds {
  static const String host = 'www.gutenberg.org';

  /// One book's acquisition feed (download links, rights, cover).
  static Uri book(String ebookNumber) =>
      Uri.https(host, '/ebooks/$ebookNumber.opds');

  /// The cover Gutenberg generates or scans for every book.
  static Uri cover(String ebookNumber) => Uri.https(
    host,
    '/cache/epub/$ebookNumber/pg$ebookNumber.cover.medium.jpg',
  );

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
