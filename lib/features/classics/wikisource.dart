import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'catalog_models.dart';

/// A Vikikaynak (Turkish Wikisource) category we offer as a whole book.
/// Only anonymous folk literature and authors who died at least 70 years
/// before the current year are listed, so the texts are public domain in
/// Turkey (life + 70, Law No. 5846 art. 27). Vikikaynak also hosts newer
/// works, which is why search is limited to these categories too. Do not
/// add an author until the 70 years have passed: Nazım Hikmet (died 1963)
/// is out of copyright only from 2034.
@immutable
class WikisourceCollection {
  const WikisourceCollection({
    required this.category,
    required this.title,
    required this.author,
  });

  /// Category name without the "Kategori:" prefix.
  final String category;
  final String title;
  final String author;

  CatalogBook get asBook => CatalogBook(
    source: CatalogSource.wikisource,
    key: category,
    title: title,
    author: author,
    language: CatalogLanguage.turkish,
    collectionCategory: category,
  );
}

const List<WikisourceCollection> kWikisourceCollections = [
  WikisourceCollection(
    category: 'Ömer Seyfettin hikayeleri',
    title: 'Ömer Seyfettin Hikâyeleri',
    author: 'Ömer Seyfettin',
  ),
  WikisourceCollection(
    category: 'Dede Korkut hikâyeleri',
    title: 'Dede Korkut Hikâyeleri',
    author: 'Anonim',
  ),
  WikisourceCollection(
    category: 'Türk halk edebiyatında masallar',
    title: 'Halk Masalları',
    author: 'Anonim',
  ),
  WikisourceCollection(
    category: 'Tevfik Fikret şiirleri',
    title: 'Tevfik Fikret Şiirleri',
    author: 'Tevfik Fikret',
  ),
  WikisourceCollection(
    category: 'Ahmet Haşim şiirleri',
    title: 'Ahmet Haşim Şiirleri',
    author: 'Ahmet Haşim',
  ),
  // Died 1936.
  WikisourceCollection(
    category: 'Mehmet Âkif Ersoy şiirleri',
    title: 'Mehmet Âkif Ersoy Şiirleri',
    author: 'Mehmet Âkif Ersoy',
  ),
  // Died 1950.
  WikisourceCollection(
    category: 'Orhan Veli şiirleri',
    title: 'Orhan Veli Şiirleri',
    author: 'Orhan Veli Kanık',
  ),
];

/// MediaWiki API calls and wikitext → Markdown conversion for Vikikaynak.
abstract final class Wikisource {
  static const String host = 'tr.wikisource.org';

  /// Pages are fetched at most this many per request (the API's limit).
  static const int batch = 50;

  /// A collection never grows past this many pages.
  static const int maxPages = 200;

  static Uri api(Map<String, String> params) => Uri.https(host, '/w/api.php', {
    ...params,
    'format': 'json',
    'formatversion': '2',
  });

  /// Full-text search limited to the curated categories; each hit comes
  /// back with the category that names its author.
  static Uri search(String query) => api({
    'action': 'query',
    'generator': 'search',
    'gsrsearch':
        '${query.trim()} incategory:"${kWikisourceCollections.map((c) => c.category).join('|')}"',
    'gsrnamespace': '0',
    'gsrlimit': '25',
    'prop': 'categories',
    'clcategories': kWikisourceCollections
        .map((c) => 'Kategori:${c.category}')
        .join('|'),
    'cllimit': 'max',
  });

  /// The pages of [category], in category order.
  static Uri categoryMembers(String category) => api({
    'action': 'query',
    'list': 'categorymembers',
    'cmtitle': 'Kategori:$category',
    'cmnamespace': '0',
    'cmtype': 'page',
    'cmlimit': '$maxPages',
  });

  /// The current wikitext of up to [batch] [titles].
  static Uri pages(List<String> titles) => api({
    'action': 'query',
    'prop': 'revisions',
    'rvprop': 'content',
    'rvslots': 'main',
    'titles': titles.join('|'),
  });

  /// The human page URL, for attribution.
  static Uri pageUrl(String title) =>
      Uri.https(host, '/wiki/${title.replaceAll(' ', '_')}');

  /// Search hits as books, best first. Hits outside the curated
  /// categories (which the query should not return) are dropped.
  static List<CatalogBook> parseSearch(String json) {
    final pages = _pagesOf(json);
    final hits = <(int, CatalogBook)>[];
    for (final p in pages) {
      final title = p['title'];
      if (title is! String) continue;
      final cats = [
        for (final c in (p['categories'] as List? ?? const []))
          if (c is Map && c['title'] is String)
            (c['title'] as String).replaceFirst('Kategori:', ''),
      ];
      final collection = kWikisourceCollections
          .where((c) => cats.contains(c.category))
          .firstOrNull;
      if (collection == null) continue;
      final index = (p['index'] as num?)?.toInt() ?? 1 << 20;
      hits.add((
        index,
        CatalogBook(
          source: CatalogSource.wikisource,
          key: title,
          title: shortTitle(title),
          author: collection.author,
          language: CatalogLanguage.turkish,
        ),
      ));
    }
    hits.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final (_, b) in hits) b];
  }

  /// Page titles of a category listing.
  static List<String> parseCategoryMembers(String json) {
    final query = _query(json);
    final members = query?['categorymembers'];
    if (members is! List) return const [];
    return [
      for (final m in members)
        if (m is Map && m['title'] is String) m['title'] as String,
    ];
  }

  /// title → wikitext for a revisions response (missing pages skipped).
  static Map<String, String> parsePages(String json) {
    final out = <String, String>{};
    for (final p in _pagesOf(json)) {
      final title = p['title'];
      final revs = p['revisions'];
      if (title is! String || revs is! List || revs.isEmpty) continue;
      final rev = revs.first;
      if (rev is! Map) continue;
      final slots = rev['slots'];
      final content = slots is Map
          ? (slots['main'] is Map ? slots['main']['content'] : null)
          : rev['content'];
      if (content is String) out[title] = content;
    }
    return out;
  }

  /// "Kitâb-ı Dedem Korkut/Bamsı Beyrek boyu" → "Bamsı Beyrek boyu";
  /// "Balkon (hikâye)" → "Balkon", "Bülbül (Ahmet Haşim)" → "Bülbül".
  static String shortTitle(String title) {
    var t = title.split('/').last.trim();
    t = t.replaceFirst(RegExp(r'\s*\([^()]*\)$'), '');
    return t;
  }

  /// The author a page's header template names (`eser sahibi`/`yazar`).
  static String? authorOf(String wikitext) {
    final m = RegExp(
      r'\|\s*(?:eser sahibi|yazar)\s*=[ \t]*([^\n|}]*)',
    ).firstMatch(wikitext);
    final name = m?.group(1)?.replaceAll(RegExp(r'\[\[|\]\]'), '').trim();
    return (name == null || name.isEmpty) ? null : name;
  }

  /// The story's text as Markdown paragraphs: templates, references,
  /// categories and wiki markup removed, dialogue indents dropped.
  static List<String> toParagraphs(String wikitext, {String? title}) {
    var t = wikitext;
    t = t.replaceAll(RegExp(r'<ref[^>]*/>'), '');
    t = t.replaceAll(RegExp(r'<ref[^>]*>.*?</ref>', dotAll: true), '');
    t = t.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    t = _stripTemplates(t);
    t = t.replaceAll(
      RegExp(r'\[\[(?:Kategori|Category|Dosya|File|Resim):[^\]]*\]\]'),
      '',
    );
    t = t.replaceAllMapped(
      RegExp(r'\[\[(?:[^|\]]*\|)?([^\]]*)\]\]'),
      (m) => m.group(1)!,
    );
    t = t.replaceAllMapped(
      RegExp(r'\[https?://\S+\s+([^\]]+)\]'),
      (m) => m.group(1)!,
    );
    t = t.replaceAll(RegExp(r'<center>\s*</center>'), '\n\n* * *\n\n');
    t = t.replaceAll(RegExp(r'<br\s*/?>'), '\n');
    t = t.replaceAll(RegExp(r'</?[a-zA-Z][^>]*>'), '');
    t = t.replaceAll(RegExp(r'^=+[^=\n]+=+\s*$', multiLine: true), '');
    t = _unescape(t);
    t = t.replaceAll(
      RegExp(r'^\s*[\u{1F650}-\u{1F67F}]+\s*$', multiLine: true, unicode: true),
      '* * *',
    );
    t = t.replaceAllMapped(RegExp(r"'''(.*?)'''"), (m) => '**${m.group(1)}**');
    t = t.replaceAllMapped(RegExp(r"''(.*?)''"), (m) => '*${m.group(1)}*');
    final paras = <String>[];
    for (var line in t.split('\n')) {
      line = line.replaceFirst(RegExp(r'^[:*#;]+\s*'), '').trim();
      if (line.isEmpty || line == '__NOTOC__' || line == '__TOC__') continue;
      paras.add(line);
    }
    if (title != null && paras.isNotEmpty) {
      final first = paras.first.replaceAll('*', '').trim();
      if (first == title || first == shortTitle(title)) paras.removeAt(0);
    }
    return paras;
  }

  /// One Markdown book: front matter, a chapter per page, and an
  /// attribution to Vikikaynak (its pages are offered under CC BY-SA).
  static String buildBook({
    required String title,
    required String author,
    required List<(String pageTitle, String wikitext)> pages,
  }) {
    final b = StringBuffer()
      ..writeln('---')
      ..writeln('title: ${_yaml(title)}')
      ..writeln('author: ${_yaml(author)}')
      ..writeln('lang: tr')
      ..writeln('---')
      ..writeln();
    final single = pages.length == 1;
    if (!single) b.writeln('# $title\n');
    for (final (pageTitle, text) in pages) {
      final paras = toParagraphs(text, title: pageTitle);
      if (paras.isEmpty) continue;
      b.writeln(
        single
            ? '# ${shortTitle(pageTitle)}\n'
            : '## ${shortTitle(pageTitle)}\n',
      );
      for (final p in paras) {
        b.writeln('$p\n');
      }
    }
    b
      ..writeln('## Kaynak\n')
      ..writeln(
        'Bu metin Vikikaynak\'tan (tr.wikisource.org) alındı. '
        'Eser kamu malıdır. Metni yazıya geçiren Vikikaynak gönüllülerine '
        'teşekkür ederiz.\n',
      );
    for (final (pageTitle, _) in pages.take(single ? 1 : 0)) {
      b.writeln('${pageUrl(pageTitle)}\n');
    }
    return b.toString();
  }

  static String _yaml(String s) => '"${s.replaceAll('"', "'")}"';

  static String _stripTemplates(String t) {
    final out = StringBuffer();
    var depth = 0;
    for (var i = 0; i < t.length; i++) {
      if (t.startsWith('{{', i)) {
        depth++;
        i++;
        continue;
      }
      if (depth > 0 && t.startsWith('}}', i)) {
        depth--;
        i++;
        continue;
      }
      if (depth == 0) out.write(t[i]);
    }
    return out.toString();
  }

  static String _unescape(String s) => s
      .replaceAll('&mdash;', '—')
      .replaceAll('&ndash;', '–')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');

  static Map<String, Object?>? _query(String json) {
    try {
      final d = jsonDecode(json);
      if (d is Map && d['query'] is Map) {
        return (d['query'] as Map).cast<String, Object?>();
      }
    } catch (_) {}
    return null;
  }

  static List<Map> _pagesOf(String json) {
    final pages = _query(json)?['pages'];
    final Iterable<Object?> all = switch (pages) {
      final List l => l,
      final Map m => m.values,
      _ => const [],
    };
    return [
      for (final p in all)
        if (p is Map) p,
    ];
  }
}
