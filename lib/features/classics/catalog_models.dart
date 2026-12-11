import 'package:flutter/foundation.dart';

/// Where a free book comes from.
enum CatalogSource {
  /// Project Gutenberg, through its official OPDS feeds.
  gutenberg,

  /// Turkish Wikisource (Vikikaynak), through the MediaWiki API.
  wikisource,
}

/// The catalog languages the Free classics screen filters by.
enum CatalogLanguage {
  english('en'),
  turkish('tr');

  const CatalogLanguage(this.code);

  /// ISO 639-1.
  final String code;

  static CatalogLanguage forLocale(String? languageCode) =>
      languageCode == 'tr' ? turkish : english;
}

/// One downloadable book in a catalog listing.
@immutable
class CatalogBook {
  const CatalogBook({
    required this.source,
    required this.key,
    required this.title,
    required this.author,
    required this.language,
    this.coverUrl,
    this.subtitle,
    this.collectionCategory,
  });

  final CatalogSource source;

  /// Gutenberg: the ebook number ("46"). Wikisource: the page title, or
  /// for a collection the category name.
  final String key;
  final String title;
  final String author;
  final CatalogLanguage language;

  /// A cover picture, when the catalog has one.
  final Uri? coverUrl;

  /// A short second line (e.g. "73 stories").
  final String? subtitle;

  /// Wikisource only: the curated category whose pages make up this book
  /// (a whole collection rather than a single page).
  final String? collectionCategory;

  bool get isCollection => collectionCategory != null;

  /// A stable id across sources.
  String get id => '${source.name}:$key';

  Map<String, Object?> toJson() => {
    'source': source.name,
    'key': key,
    'title': title,
    'author': author,
    'language': language.code,
    'cover': coverUrl?.toString(),
    'subtitle': subtitle,
    'category': collectionCategory,
  };

  static CatalogBook? fromJson(Object? json) {
    if (json is! Map) return null;
    final source = CatalogSource.values
        .where((s) => s.name == json['source'])
        .firstOrNull;
    final key = json['key'];
    final title = json['title'];
    if (source == null || key is! String || title is! String) return null;
    final cover = json['cover'];
    return CatalogBook(
      source: source,
      key: key,
      title: title,
      author: (json['author'] as String?) ?? '',
      language: CatalogLanguage.forLocale(json['language'] as String?),
      coverUrl: cover is String ? Uri.tryParse(cover) : null,
      subtitle: json['subtitle'] as String?,
      collectionCategory: json['category'] as String?,
    );
  }

  @override
  bool operator ==(Object other) => other is CatalogBook && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Why a catalog call failed, worded kindly by the UI.
enum CatalogProblem {
  /// No connection, DNS failure or timeout.
  offline,

  /// The catalog answered with an error or something unreadable.
  server,

  /// The book is not marked public domain / free to download.
  notFree,

  /// The download is larger than we accept.
  tooLarge,
}

class CatalogException implements Exception {
  const CatalogException(this.problem, [this.detail]);

  final CatalogProblem problem;
  final String? detail;

  @override
  String toString() =>
      'CatalogException($problem${detail == null ? '' : ': $detail'})';
}
