import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// Why a web page could not be turned into an article.
enum WebArticleProblem {
  /// Not enough prose on the page (a home page, a search page, a gallery).
  notArticle,

  /// The page says it is for subscribers and only a teaser came through.
  paywalled,

  /// The page's text is built by scripts in the browser; the HTML that
  /// arrives is an empty shell.
  needsJavascript,
}

class WebArticleException implements Exception {
  const WebArticleException(this.problem);
  final WebArticleProblem problem;

  @override
  String toString() => 'WebArticleException(${problem.name})';
}

/// An article recovered from a web page: its metadata plus a clean,
/// self-contained HTML document (title heading, optional lead picture,
/// body) that the book pipeline's HTML walker reads like any other page.
class WebArticle {
  const WebArticle({
    required this.url,
    required this.title,
    required this.html,
    required this.imageUrls,
    required this.textLength,
    this.byline,
    this.siteName,
    this.language,
    this.excerpt,
    this.leadImage,
    this.published,
  });

  /// Where the page was fetched from (after redirects).
  final Uri url;
  final String title;
  final String? byline;
  final String? siteName;
  final String? language;
  final String? excerpt;

  /// Absolute URL of the page's social / lead picture, if it declares one.
  final String? leadImage;

  /// Publication date as the page declares it (ISO 8601 usually).
  final String? published;

  /// The article as a full HTML document. Every `<img src>` is absolute.
  final String html;

  /// Absolute picture URLs in [html], in reading order, without repeats.
  final List<String> imageUrls;

  /// Characters of article text (whitespace squashed).
  final int textLength;
}

/// Shortest text that still counts as an article. Short blog posts are
/// welcome; a page of headlines is not.
const int kMinArticleChars = 400;
const int kMinArticleWords = 70;

/// Below this many words a page flagged as subscriber-only is treated as
/// a teaser, not the article.
const int _paywallTeaserWords = 260;

/// Extracts the readable article from a web page — a port of the ideas in
/// Mozilla's Readability: drop page furniture (navigation, sidebars,
/// comments, share bars, ads), score paragraph containers by the prose
/// they hold (commas, length, few links, telling class names in English
/// and Turkish), take the best one plus related siblings, then tidy it.
///
/// Metadata comes from JSON-LD, Open Graph / Twitter / Dublin Core meta
/// tags and the document itself. Pure Dart, no I/O: safe in an isolate.
///
/// Throws [WebArticleException] when there is no article to read.
WebArticle extractWebArticle(String source, Uri url) {
  final doc = html_parser.parse(source);
  final root = doc.documentElement;
  if (root == null) {
    throw const WebArticleException(WebArticleProblem.notArticle);
  }
  final base = _baseUri(doc, url);
  final meta = _Metadata.read(doc, base);

  final rawBodyText = _squash(_visibleText(doc.body ?? root));
  final paywallSignals = meta.notFree || _hasPaywallMarkup(doc);
  final jsSignals = _looksScriptBuilt(doc, rawBodyText);

  _fixLazyImages(doc, base);

  // Attempts from strict to lenient, as Readability does: a page whose
  // article sits in an element with an unlucky class name ("comment-body"
  // on a forum, "sidebar-layout" on a blog) still comes through.
  _Grab? best;
  for (final flags in const [
    _Flags(stripUnlikely: true, weighClasses: true, cleanConditionally: true),
    _Flags(stripUnlikely: false, weighClasses: true, cleanConditionally: true),
    _Flags(stripUnlikely: false, weighClasses: false, cleanConditionally: true),
    _Flags(
      stripUnlikely: false,
      weighClasses: false,
      cleanConditionally: false,
    ),
  ]) {
    final copy = html_parser.parse(source);
    _fixLazyImages(copy, base);
    final grab = _grab(copy, flags, meta);
    if (grab == null) continue;
    if (best == null || grab.textLength > best.textLength) best = grab;
    if (grab.textLength >= 1200 || grab.words >= kMinArticleWords * 3) break;
  }

  final words = best?.words ?? 0;
  final chars = best?.textLength ?? 0;
  if (best == null || chars < kMinArticleChars || words < kMinArticleWords) {
    if (paywallSignals) {
      throw const WebArticleException(WebArticleProblem.paywalled);
    }
    if (jsSignals) {
      throw const WebArticleException(WebArticleProblem.needsJavascript);
    }
    throw const WebArticleException(WebArticleProblem.notArticle);
  }
  if (meta.notFree && words < _paywallTeaserWords) {
    throw const WebArticleException(WebArticleProblem.paywalled);
  }
  if (best.linkDensity > 0.5) {
    throw const WebArticleException(WebArticleProblem.notArticle);
  }

  final title = meta.title ?? best.firstHeading ?? url.host;
  final content = best.element;
  _dropTitleRepeat(content, title);

  final images = <String>[];
  for (final img in content.getElementsByTagName('img')) {
    final src = img.attributes['src'];
    if (src != null && !images.contains(src)) images.add(src);
  }
  final lead = meta.image;
  final addLead =
      images.isEmpty && lead != null && lead.startsWith(RegExp('https?:'));
  if (addLead) images.add(lead);

  final lang = meta.language;
  final out = StringBuffer()
    ..write('<!DOCTYPE html><html')
    ..write(lang == null ? '' : ' lang="${_attr(lang)}"')
    ..write('><head><meta charset="utf-8"><title>')
    ..write(const HtmlEscape(HtmlEscapeMode.element).convert(title))
    ..write('</title></head><body><h1>')
    ..write(const HtmlEscape(HtmlEscapeMode.element).convert(title))
    ..write('</h1>');
  if (addLead) out.write('<figure><img src="${_attr(lead)}" alt=""></figure>');
  out
    ..write(content.outerHtml)
    ..write('</body></html>');

  return WebArticle(
    url: url,
    title: title,
    byline: meta.byline ?? best.byline,
    siteName: meta.siteName ?? _hostName(url),
    language: lang,
    excerpt: meta.excerpt,
    leadImage: lead,
    published: meta.published,
    html: out.toString(),
    imageUrls: images,
    textLength: chars,
  );
}

String _attr(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(s);

String _hostName(Uri url) {
  final h = url.host.toLowerCase();
  return h.startsWith('www.') ? h.substring(4) : h;
}

Uri _baseUri(dom.Document doc, Uri url) {
  final href = doc.querySelector('base[href]')?.attributes['href'];
  if (href == null || href.trim().isEmpty) return url;
  try {
    return url.resolve(href.trim());
  } catch (_) {
    return url;
  }
}

// --------------------------------------------------------------------------
// Metadata
// --------------------------------------------------------------------------

class _Metadata {
  String? title;
  String? byline;
  String? siteName;
  String? language;
  String? excerpt;
  String? image;
  String? published;

  /// JSON-LD says `isAccessibleForFree: false`.
  bool notFree = false;

  static _Metadata read(dom.Document doc, Uri base) {
    final m = _Metadata();
    final metas = <String, String>{};
    for (final el in doc.getElementsByTagName('meta')) {
      final key =
          (el.attributes['property'] ??
                  el.attributes['name'] ??
                  el.attributes['itemprop'] ??
                  el.attributes['http-equiv'] ??
                  '')
              .trim()
              .toLowerCase();
      final value = _squash(el.attributes['content'] ?? '');
      if (key.isEmpty || value.isEmpty) continue;
      metas.putIfAbsent(key, () => value);
    }

    final ld = _JsonLd.read(doc);
    m.notFree = ld.notFree;

    m.siteName = _first([
      metas['og:site_name'],
      ld.publisher,
      metas['application-name'],
      metas['twitter:site']?.replaceFirst(RegExp(r'^@'), ''),
    ]);

    final docTitle = _squash(
      doc.getElementsByTagName('title').firstOrNull?.text ?? '',
    );
    m.title = _first([
      ld.headline,
      _stripSite(metas['og:title'], m.siteName),
      _stripSite(metas['twitter:title'], m.siteName),
      _stripSite(metas['dc.title'], m.siteName),
      _cleanDocTitle(docTitle, m.siteName),
    ]);

    m.byline = _first([
      ld.author,
      _bylineText(metas['author']),
      _bylineText(metas['article:author']),
      _bylineText(metas['parsely-author']),
      _bylineText(metas['dc.creator']),
      _bylineText(metas['twitter:creator']?.replaceFirst(RegExp(r'^@'), '')),
    ]);

    final htmlLang = doc.documentElement?.attributes['lang'];
    final ogLocale = metas['og:locale'];
    m.language = _langTag(
      _first([
        htmlLang,
        ld.language,
        ogLocale,
        metas['content-language'],
        metas['language'],
      ]),
    );

    m.excerpt = _first([
      metas['og:description'],
      metas['description'],
      ld.description,
      metas['twitter:description'],
    ]);

    final img = _first([
      metas['og:image:secure_url'],
      metas['og:image'],
      metas['og:image:url'],
      metas['twitter:image'],
      metas['twitter:image:src'],
      ld.image,
    ]);
    if (img != null) m.image = _absolute(base, img);

    m.published = _first([
      ld.datePublished,
      metas['article:published_time'],
      metas['date'],
      metas['dc.date'],
      metas['pubdate'],
    ]);
    return m;
  }
}

/// The first non-empty value.
String? _first(List<String?> values) {
  for (final v in values) {
    final t = v?.trim();
    if (t != null && t.isNotEmpty) return t;
  }
  return null;
}

/// `tr_TR` / `tr-TR` / `TR` → `tr`; keeps a region (`en-GB`).
String? _langTag(String? raw) {
  if (raw == null) return null;
  final t = raw.trim().replaceAll('_', '-');
  if (!RegExp(r'^[A-Za-z]{2,3}(-[A-Za-z0-9]{2,8})*$').hasMatch(t)) return null;
  final parts = t.split('-');
  return [
    parts.first.toLowerCase(),
    if (parts.length > 1) parts[1].toUpperCase(),
  ].join('-');
}

final RegExp _titleSeparator = RegExp(r'\s+[|\-–—·•:»/]\s+|\s+::\s+');

/// A `<title>` minus the site's name ("Headline | Site").
String? _cleanDocTitle(String title, String? site) {
  if (title.isEmpty) return null;
  final stripped = _stripSite(title, site);
  if (stripped != null && stripped != title) return stripped;
  final parts = title.split(_titleSeparator);
  if (parts.length < 2) return title;
  // Without a known site name: keep the longest part, as the site's name
  // is almost always the shorter one.
  final first = parts.first.trim();
  final rest = parts.sublist(1).join(' – ').trim();
  final longest = first.split(' ').length >= rest.split(' ').length
      ? first
      : rest;
  return longest.split(' ').length >= 3 ? longest : title;
}

/// [title] without a leading or trailing "| Site Name".
String? _stripSite(String? title, String? site) {
  if (title == null) return null;
  final t = _squash(title);
  if (site == null || site.isEmpty) return t;
  final s = normalizeText(site);
  final parts = t.split(_titleSeparator);
  if (parts.length < 2) return t;
  if (normalizeText(parts.last) == s ||
      normalizeText(parts.last).contains(s)) {
    return parts.sublist(0, parts.length - 1).join(' – ').trim();
  }
  if (normalizeText(parts.first) == s) {
    return parts.sublist(1).join(' – ').trim();
  }
  return t;
}

/// A byline as people write it, without "By " / "Yazan:" and never a URL.
String? _bylineText(String? raw) {
  if (raw == null) return null;
  var t = _squash(raw);
  if (t.isEmpty || t.startsWith(RegExp('https?:')) || t.contains('/')) {
    return null;
  }
  t = t.replaceFirst(
    RegExp(r'^(by|from|written by|yazan|yazar|haber)\s*:?\s+', caseSensitive: false),
    '',
  );
  if (t.length > 120) return null;
  return t.isEmpty ? null : t;
}

String _absolute(Uri base, String href) {
  final t = href.trim();
  if (t.startsWith('data:')) return t;
  try {
    final u = base.resolve(t);
    return u.toString();
  } catch (_) {
    return t;
  }
}

/// What the page's JSON-LD (schema.org) says about the article.
class _JsonLd {
  String? headline;
  String? author;
  String? publisher;
  String? image;
  String? datePublished;
  String? description;
  String? language;
  bool notFree = false;

  static const _articleTypes = {
    'article',
    'newsarticle',
    'blogposting',
    'reportagenewsarticle',
    'analysisnewsarticle',
    'opinionnewsarticle',
    'backgroundnewsarticle',
    'reviewnewsarticle',
    'liveblogposting',
    'scholarlyarticle',
    'techarticle',
    'report',
    'socialmediaposting',
    'medicalwebpage',
  };

  static _JsonLd read(dom.Document doc) {
    final out = _JsonLd();
    for (final s in doc.getElementsByTagName('script')) {
      final type = (s.attributes['type'] ?? '').toLowerCase();
      if (!type.contains('ld+json')) continue;
      Object? data;
      try {
        data = jsonDecode(s.text.trim());
      } catch (_) {
        continue;
      }
      for (final node in _flatten(data)) {
        final types = _types(node);
        if (!types.any(_articleTypes.contains)) continue;
        out.headline ??= _str(node['headline']) ?? _str(node['name']);
        out.author ??= _names(node['author']);
        out.publisher ??= _names(node['publisher']);
        out.image ??= _imageUrl(node['image']);
        out.datePublished ??= _str(node['datePublished']);
        out.description ??= _str(node['description']);
        out.language ??= _str(node['inLanguage']);
        final free = node['isAccessibleForFree'];
        if (free == false ||
            (free is String && free.trim().toLowerCase() == 'false')) {
          out.notFree = true;
        }
      }
    }
    if (out.headline != null) out.headline = _squash(out.headline!);
    return out;
  }

  static Iterable<Map<String, Object?>> _flatten(Object? data) sync* {
    if (data is List) {
      for (final d in data) {
        yield* _flatten(d);
      }
    } else if (data is Map) {
      final m = data.cast<String, Object?>();
      yield m;
      if (m['@graph'] case final g?) yield* _flatten(g);
    }
  }

  static Iterable<String> _types(Map<String, Object?> node) {
    final t = node['@type'];
    if (t is String) return [t.toLowerCase()];
    if (t is List) return [for (final x in t) '$x'.toLowerCase()];
    return const [];
  }

  static String? _str(Object? v) {
    if (v is String) {
      final t = _squash(v);
      return t.isEmpty ? null : t;
    }
    return null;
  }

  static String? _names(Object? v) {
    final names = <String>[];
    void add(Object? x) {
      if (x is String) {
        final b = _bylineText(x);
        if (b != null) names.add(b);
      } else if (x is Map) {
        add(x['name']);
      } else if (x is List) {
        x.forEach(add);
      }
    }

    add(v);
    final unique = <String>[];
    for (final n in names) {
      if (!unique.contains(n)) unique.add(n);
    }
    return unique.isEmpty ? null : unique.take(4).join(', ');
  }

  static String? _imageUrl(Object? v) {
    if (v is String) return v;
    if (v is Map) return _str(v['url']) ?? _str(v['contentUrl']);
    if (v is List && v.isNotEmpty) return _imageUrl(v.first);
    return null;
  }
}

// --------------------------------------------------------------------------
// Page signals
// --------------------------------------------------------------------------

final RegExp _paywallClass = RegExp(
  r'paywall|regwall|piano|tp-modal|tp-container|subscriber-only|subscribers-only|'
  r'premium-content|premium-article|meteredContent|metered-content|'
  r'article-locked|locked-content|abone-ol|abonelik',
  caseSensitive: false,
);

bool _hasPaywallMarkup(dom.Document doc) {
  final body = doc.body;
  if (body == null) return false;
  for (final el in body.getElementsByTagName('*')) {
    final key = '${el.className} ${el.id}';
    if (key.trim().isNotEmpty && _paywallClass.hasMatch(key)) return true;
  }
  return false;
}

/// The page is an empty shell filled in by scripts: little text, an app
/// root element, or a `<noscript>` asking for JavaScript.
bool _looksScriptBuilt(dom.Document doc, String bodyText) {
  if (bodyText.length > 1500) return false;
  for (final n in doc.getElementsByTagName('noscript')) {
    if (RegExp(r'javascript', caseSensitive: false).hasMatch(n.text)) {
      return true;
    }
  }
  for (final id in const ['root', 'app', '__next', '__nuxt', 'svelte']) {
    final el = doc.getElementById(id);
    if (el != null && _squash(el.text).length < 200) return true;
  }
  final scripts = doc.getElementsByTagName('script').length;
  return scripts >= 5 && bodyText.length < 400;
}

/// Text of [el] without scripts and styles.
String _visibleText(dom.Element el) {
  final b = StringBuffer();
  void walk(dom.Node n) {
    if (n is dom.Text) {
      b
        ..write(n.data)
        ..write(' ');
    } else if (n is dom.Element) {
      final t = n.localName;
      if (t == 'script' || t == 'style' || t == 'noscript' || t == 'template') {
        return;
      }
      n.nodes.forEach(walk);
    }
  }

  walk(el);
  return b.toString();
}

// --------------------------------------------------------------------------
// Pictures
// --------------------------------------------------------------------------

final RegExp _srcsetEntry = RegExp(r'(\S+)(?:\s+(\d+(?:\.\d+)?)([wx]))?');

/// The largest candidate of a `srcset`.
String? _bestFromSrcset(String srcset) {
  String? best;
  var bestSize = -1.0;
  for (final part in srcset.split(RegExp(r',\s+'))) {
    final m = _srcsetEntry.firstMatch(part.trim());
    if (m == null) continue;
    final url = m.group(1)!;
    final size = double.tryParse(m.group(2) ?? '') ?? 1;
    final weighted = m.group(3) == 'x' ? size * 1000 : size;
    if (weighted > bestSize) {
      bestSize = weighted;
      best = url;
    }
  }
  return best;
}

bool _isPlaceholderSrc(String? src) {
  if (src == null) return true;
  final s = src.trim();
  if (s.isEmpty || s == '#' || s == 'about:blank') return true;
  if (s.startsWith('data:')) {
    // Tiny inline GIF/SVG stand-ins; a real inline picture is long.
    return s.length < 600 || s.startsWith('data:image/svg');
  }
  return RegExp(
    r'(blank|spacer|placeholder|transparent|lazy|pixel|loading)\.(gif|png|svg)',
    caseSensitive: false,
  ).hasMatch(s);
}

const _lazyAttrs = [
  'data-src',
  'data-lazy-src',
  'data-original',
  'data-orig-src',
  'data-hi-res-src',
  'data-full-src',
  'data-url',
  'data-lazyload',
  'data-echo',
  'data-image',
];

/// Gives every `<img>` its real, absolute source: lazy-loading attributes,
/// `srcset`/`<picture>` candidates, and `<noscript>` fallbacks.
void _fixLazyImages(dom.Document doc, Uri base) {
  // <noscript><img …></noscript> next to a placeholder: use the real one.
  for (final ns in doc.getElementsByTagName('noscript').toList()) {
    var imgs = ns.getElementsByTagName('img');
    if (imgs.isEmpty && ns.text.contains('<img')) {
      imgs = html_parser.parseFragment(ns.text).querySelectorAll('img');
    }
    if (imgs.length != 1) continue;
    final real = imgs.single;
    final prev = ns.previousElementSibling;
    final prevImg = prev == null
        ? null
        : prev.localName == 'img'
        ? prev
        : prev.getElementsByTagName('img').firstOrNull;
    if (prevImg != null && _isPlaceholderSrc(_realSrc(prevImg))) {
      prevImg.attributes['src'] = real.attributes['src'] ?? '';
      if (real.attributes['srcset'] case final s?) {
        prevImg.attributes['srcset'] = s;
      }
      ns.remove();
    } else if (prevImg == null) {
      ns.replaceWith(real.clone(true));
    }
  }

  for (final img in doc.getElementsByTagName('img')) {
    var src = img.attributes['src'];
    if (_isPlaceholderSrc(src)) {
      for (final a in _lazyAttrs) {
        final v = img.attributes[a];
        if (v != null && !_isPlaceholderSrc(v)) {
          src = v;
          break;
        }
      }
    }
    final srcset =
        img.attributes['data-srcset'] ??
        img.attributes['data-lazy-srcset'] ??
        img.attributes['srcset'];
    if (_isPlaceholderSrc(src) && srcset != null) src = _bestFromSrcset(srcset);
    if (_isPlaceholderSrc(src)) {
      final picture = img.parent;
      if (picture?.localName == 'picture') {
        for (final s in picture!.getElementsByTagName('source')) {
          final ss = s.attributes['srcset'] ?? s.attributes['data-srcset'];
          final cand = ss == null ? null : _bestFromSrcset(ss);
          if (!_isPlaceholderSrc(cand)) {
            src = cand;
            break;
          }
        }
      }
    }
    if (_isPlaceholderSrc(src)) {
      img.remove();
      continue;
    }
    img.attributes['src'] = _absolute(base, src!);
  }
}

String? _realSrc(dom.Element img) => img.attributes['src'];

// --------------------------------------------------------------------------
// Grabbing the article
// --------------------------------------------------------------------------

class _Flags {
  const _Flags({
    required this.stripUnlikely,
    required this.weighClasses,
    required this.cleanConditionally,
  });
  final bool stripUnlikely;
  final bool weighClasses;
  final bool cleanConditionally;
}

class _Grab {
  _Grab(this.element, this.textLength, this.words, this.linkDensity);
  final dom.Element element;
  final int textLength;
  final int words;
  final double linkDensity;
  String? firstHeading;
  String? byline;
}

const _alwaysRemove = {
  'script', 'style', 'noscript', 'template', 'iframe', 'object', 'embed', //
  'link', 'meta', 'svg', 'canvas', 'button', 'input', 'select', 'textarea',
  'dialog', 'nav', 'aside', 'audio', 'video', 'map',
  'amp-ad', 'amp-analytics', 'amp-social-share',
};

const _boilerplateRoles = {
  'navigation', 'complementary', 'contentinfo', 'dialog', 'alertdialog', //
  'menu', 'menubar', 'search', 'banner', 'toolbar', 'tablist',
};

final RegExp _unlikely = RegExp(
  r'-ad-|ai2html|banner|breadcrumb|combx|comment|community|cover-wrap|disqus|'
  r'extra|footer|gdpr|header|legends|menu|related|remark|replies|rss|'
  r'shoutbox|sidebar|skyscraper|social|sponsor|supplemental|ad-break|agegate|'
  r'pagination|pager|popup|yom-remote|newsletter|share|sharing|subscribe|'
  r'cookie|consent|promo|outbrain|taboola|recommend|trending|most-read|'
  r'mostread|toolbar|tags|signup|login|modal|overlay|'
  r'yorum|paylas|ilgili|reklam|etiket|abone|bulten|sosyal',
  caseSensitive: false,
);

final RegExp _maybeCandidate = RegExp(
  r'and|article|body|column|content|main|shadow|story|entry|post|'
  r'haber|icerik|makale|yazi|metin',
  caseSensitive: false,
);

final RegExp _positive = RegExp(
  r'article|body|content|entry|hentry|h-entry|main|page|post|text|blog|'
  r'story|prose|haber|icerik|makale|yazi|metin|detay',
  caseSensitive: false,
);

final RegExp _negative = RegExp(
  r'-ad-|hidden|^hid$| hid$| hid |^hid |banner|combx|comment|com-|contact|'
  r'foot|footer|footnote|gdpr|masthead|meta|outbrain|promo|related|'
  r'scroll|share|shoutbox|sidebar|skyscraper|sponsor|shopping|tags|tool|'
  r'widget|newsletter|subscribe|cookie|'
  r'yorum|paylas|ilgili|reklam|etiket',
  caseSensitive: false,
);

final RegExp _bylineClass = RegExp(
  r'byline|author|writtenby|p-author|yazar',
  caseSensitive: false,
);

const _blockTags = {
  'p', 'div', 'section', 'article', 'main', 'ul', 'ol', 'dl', 'table', //
  'blockquote', 'pre', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'figure', 'hr',
  'header', 'footer', 'form', 'li', 'aside', 'nav', 'address',
};

_Grab? _grab(dom.Document doc, _Flags flags, _Metadata meta) {
  final body = doc.body;
  if (body == null) return null;

  String? byline;
  String? firstHeading;

  // 1. Strip furniture.
  for (final el in body.getElementsByTagName('*').toList()) {
    if (el.parent == null && el != body) continue; // removed with an ancestor
    if (!_attached(el, body)) continue;
    final tag = el.localName ?? '';
    if (_alwaysRemove.contains(tag)) {
      el.remove();
      continue;
    }
    if (_isHidden(el)) {
      el.remove();
      continue;
    }
    final role = (el.attributes['role'] ?? '').toLowerCase();
    if (_boilerplateRoles.contains(role)) {
      el.remove();
      continue;
    }
    if ((tag == 'header' || tag == 'footer') && _longParagraphs(el) < 3) {
      // Byline often lives in the article header.
      byline ??= _findByline(el);
      el.remove();
      continue;
    }
    if (firstHeading == null && tag == 'h1') {
      final t = _squash(el.text);
      if (t.isNotEmpty) firstHeading = t;
    }
    final key = '${el.className} ${el.id}';
    if (byline == null &&
        meta.byline == null &&
        _bylineClass.hasMatch(key) &&
        _isBylineText(el)) {
      byline = _bylineText(_squash(el.text));
      el.remove();
      continue;
    }
    if (flags.stripUnlikely &&
        tag != 'body' &&
        tag != 'article' &&
        tag != 'main' &&
        key.trim().isNotEmpty &&
        _unlikely.hasMatch(key) &&
        !_maybeCandidate.hasMatch(key) &&
        !_hasAncestor(el, const {'table', 'code', 'pre'}) &&
        !_hasAncestor(el, const {'article'}, maxDepth: 1)) {
      el.remove();
      continue;
    }
  }

  // 2. A declared article body wins outright when it holds real prose.
  dom.Element? top;
  final declared = body.querySelector('[itemprop="articleBody"]');
  if (declared != null && _squash(declared.text).length >= kMinArticleChars) {
    top = declared;
  }

  final scores = <dom.Element, double>{};
  if (top == null) {
    double initial(dom.Element el) {
      var s = switch (el.localName) {
        'div' || 'article' || 'main' => 5.0,
        'pre' || 'td' || 'blockquote' || 'section' => 3.0,
        'address' || 'ol' || 'ul' || 'dl' || 'dd' || 'dt' || 'li' || 'form' =>
          -3.0,
        'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' || 'th' => -5.0,
        _ => 0.0,
      };
      if (flags.weighClasses) s += _classWeight(el);
      return s;
    }

    for (final el in body.getElementsByTagName('*')) {
      final tag = el.localName;
      final scorable =
          tag == 'p' ||
          tag == 'pre' ||
          tag == 'td' ||
          ((tag == 'div' || tag == 'section') &&
              !el.children.any((c) => _blockTags.contains(c.localName)));
      if (!scorable) continue;
      final text = _squash(el.text);
      if (text.length < 25) continue;
      final commas = RegExp('[,،，、]').allMatches(text).length;
      final score = 1 + commas + (text.length / 100).floorToDouble().clamp(0, 3);
      var ancestor = el.parent;
      for (var level = 0; ancestor != null && level < 5; level++) {
        if (ancestor.localName == 'html') break;
        final a = ancestor;
        scores.putIfAbsent(a, () => initial(a));
        final divider = level == 0
            ? 1
            : level == 1
            ? 2
            : level * 3;
        scores[a] = scores[a]! + score / divider;
        ancestor = ancestor.parent;
      }
    }
    if (scores.isEmpty) return null;
    final ranked = scores.entries.toList();
    for (final e in ranked) {
      scores[e.key] = e.value * (1 - _linkDensity(e.key));
    }
    ranked
      ..clear()
      ..addAll(scores.entries)
      ..sort((a, b) => b.value.compareTo(a.value));
    top = ranked.first.key;
    final topScore = ranked.first.value;

    // Several strong candidates under one ancestor: the article is that
    // ancestor (a story split into sibling blocks by ads).
    final alternatives = [
      for (final e in ranked.skip(1).take(4))
        if (e.value >= topScore * 0.75) e.key,
    ];
    if (alternatives.length >= 3) {
      var parent = top.parent;
      while (parent != null && parent != body) {
        final p = parent;
        final contained = alternatives.where((a) => _isAncestor(p, a)).length;
        if (contained >= 3) {
          top = p;
          break;
        }
        parent = parent.parent;
      }
    }
    // An only child adds nothing: climb to the wrapper that holds it.
    while (top!.parent != null &&
        top.parent != body &&
        top.parent!.children.length == 1) {
      top = top.parent;
    }
  }

  // 3. Siblings that belong to the story (a lead paragraph outside the
  // main block, a continuation after an ad slot).
  final container = dom.Element.tag('div');
  final topScore = scores[top] ?? 0;
  final parent = top.parent;
  if (parent == null || top == body || scores.isEmpty) {
    container.append(top.clone(true));
  } else {
    final threshold = topScore * 0.2 < 10 ? 10.0 : topScore * 0.2;
    for (final sib in parent.children.toList()) {
      var append = sib == top;
      if (!append) {
        var bonus = 0.0;
        if (top.className.isNotEmpty && sib.className == top.className) {
          bonus = topScore * 0.2;
        }
        final s = scores[sib];
        if (s != null && s + bonus >= threshold) {
          append = true;
        } else if (sib.localName == 'p') {
          final text = _squash(sib.text);
          final ld = _linkDensity(sib);
          if (text.length > 80 && ld < 0.25) {
            append = true;
          } else if (text.isNotEmpty &&
              text.length <= 80 &&
              ld == 0 &&
              RegExp(r'\.( |$)').hasMatch(text)) {
            append = true;
          }
        }
      }
      if (append) container.append(sib.clone(true));
    }
  }

  // 4. Tidy.
  _prepArticle(container, flags);

  final text = _squash(container.text);
  if (text.isEmpty) return null;
  return _Grab(
      container,
      text.length,
      RegExp(r'[\p{L}\p{N}]+', unicode: true).allMatches(text).length,
      _linkDensity(container),
    )
    ..firstHeading = firstHeading
    ..byline = byline;
}

bool _attached(dom.Element el, dom.Element body) {
  dom.Node? n = el;
  while (n != null) {
    if (n == body) return true;
    n = n.parentNode;
  }
  return false;
}

bool _isHidden(dom.Element el) {
  if (el.attributes.containsKey('hidden')) return true;
  if (el.attributes['aria-hidden'] == 'true' && el.localName != 'img') {
    // Decorative icons; never a whole article.
    return _squash(el.text).length < 200;
  }
  final style = (el.attributes['style'] ?? '').toLowerCase().replaceAll(' ', '');
  return style.contains('display:none') || style.contains('visibility:hidden');
}

int _longParagraphs(dom.Element el) => el
    .getElementsByTagName('p')
    .where((p) => _squash(p.text).length >= 100)
    .length;

bool _isBylineText(dom.Element el) {
  final t = _squash(el.text);
  return t.isNotEmpty && t.length < 100;
}

String? _findByline(dom.Element el) {
  for (final c in el.getElementsByTagName('*')) {
    final key = '${c.className} ${c.id} ${c.attributes['rel'] ?? ''} '
        '${c.attributes['itemprop'] ?? ''}';
    if (_bylineClass.hasMatch(key) && _isBylineText(c)) {
      return _bylineText(_squash(c.text));
    }
  }
  return null;
}

bool _hasAncestor(dom.Element el, Set<String> tags, {int maxDepth = 3}) {
  var p = el.parent;
  for (var i = 0; p != null && i < maxDepth; i++) {
    if (tags.contains(p.localName)) return true;
    p = p.parent;
  }
  return false;
}

bool _isAncestor(dom.Element ancestor, dom.Element el) {
  var p = el.parent;
  while (p != null) {
    if (p == ancestor) return true;
    p = p.parent;
  }
  return false;
}

double _classWeight(dom.Element el) {
  var w = 0.0;
  final cls = el.className;
  if (cls.isNotEmpty) {
    if (_negative.hasMatch(cls)) w -= 25;
    if (_positive.hasMatch(cls)) w += 25;
  }
  final id = el.id;
  if (id.isNotEmpty) {
    if (_negative.hasMatch(id)) w -= 25;
    if (_positive.hasMatch(id)) w += 25;
  }
  return w;
}

double _linkDensity(dom.Element el) {
  final total = _squash(el.text).length;
  if (total == 0) return 0;
  var links = 0;
  for (final a in el.getElementsByTagName('a')) {
    final href = a.attributes['href'] ?? '';
    // In-page anchors (footnotes, table of contents) weigh less.
    final weight = href.startsWith('#') ? 0.3 : 1.0;
    links += (_squash(a.text).length * weight).round();
  }
  return links / total;
}

/// Conditional cleaning, attribute stripping and empty-element removal on
/// the chosen content.
void _prepArticle(dom.Element article, _Flags flags) {
  // Headings with negative weight (e.g. "Related stories") go.
  for (final h in article.querySelectorAll('h1, h2, h3, h4, h5, h6').toList()) {
    if (_classWeight(h) < 0 || _linkDensity(h) > 0.5) h.remove();
  }

  if (flags.cleanConditionally) {
    for (final tag in const ['table', 'ul', 'ol', 'div', 'section', 'figure']) {
      // Deepest first, so a wrapper is judged on what survives inside it.
      final els = article.getElementsByTagName(tag).reversed.toList();
      for (final el in els) {
        if (!_attached(el, article)) continue;
        if (_shouldDrop(el, flags)) el.remove();
      }
    }
  }

  // Short link-only paragraphs: "Read more: …", "İlgili haber: …".
  for (final p in article.getElementsByTagName('p').toList()) {
    final text = _squash(p.text);
    if (text.isEmpty && p.getElementsByTagName('img').isEmpty) {
      p.remove();
    } else if (text.length < 160 && _linkDensity(p) > 0.8) {
      p.remove();
    }
  }

  // Strip presentation and site-specific attributes; the book's own walker
  // reads tags, not a site's classes.
  const keep = {
    'href', 'src', 'alt', 'title', 'width', 'height', 'colspan', 'rowspan', //
    'lang', 'dir', 'start', 'type', 'reversed', 'value',
  };
  for (final el in [article, ...article.getElementsByTagName('*')]) {
    el.attributes.removeWhere((k, _) => !keep.contains('$k'.toLowerCase()));
  }

  // Empty wrappers left behind.
  for (final el in article.getElementsByTagName('*').reversed.toList()) {
    const voids = {'img', 'br', 'hr', 'td', 'th'};
    if (voids.contains(el.localName)) continue;
    if (_squash(el.text).isEmpty &&
        el.getElementsByTagName('img').isEmpty &&
        el.getElementsByTagName('br').isEmpty) {
      el.remove();
    }
  }
}

bool _shouldDrop(dom.Element el, _Flags flags) {
  // Captioned pictures stay.
  if (el.localName == 'figure') {
    return el.getElementsByTagName('img').isEmpty &&
        _squash(el.text).length < 25;
  }
  final isList = el.localName == 'ul' || el.localName == 'ol';
  final weight = flags.weighClasses ? _classWeight(el) : 0.0;
  if (weight < 0) return true;
  final text = _squash(el.text);
  final commas = RegExp('[,،，、]').allMatches(text).length;
  if (commas >= 10) return false;

  final p = el.getElementsByTagName('p').length;
  final img = el.getElementsByTagName('img').length;
  final li = el.getElementsByTagName('li').length;
  final inputs = el.getElementsByTagName('input').length;
  final ld = _linkDensity(el);
  final len = text.length;
  final headingChars = el
      .querySelectorAll('h1, h2, h3, h4, h5, h6')
      .fold<int>(0, (n, h) => n + _squash(h.text).length);
  final headingDensity = len == 0 ? 0 : headingChars / len;

  if (isList) {
    // A list of links is navigation ("Most read", tag clouds).
    return ld > 0.5;
  }
  if (img > 1 && p / img < 0.5 && !_hasAncestor(el, const {'figure'})) {
    return true;
  }
  if (li > p && li > 3 && ld > 0.3) return true;
  if (inputs > (p / 3).floor()) return true;
  if (headingDensity < 0.9 && len < 25 && (img == 0 || img > 2) && ld > 0) {
    return true;
  }
  if (weight < 25 && ld > 0.2 && len < 600) return true;
  if (weight >= 25 && ld > 0.5) return true;
  return false;
}

/// Removes a heading at the very start that repeats the title (the
/// article's own `<h1>`), since the document opens with the title.
void _dropTitleRepeat(dom.Element content, String title) {
  final want = normalizeText(title);
  for (final h in content.querySelectorAll('h1, h2, h3').take(3)) {
    final t = normalizeText(h.text);
    if (t == want || (t.isNotEmpty && want.contains(t) && t.length > 12)) {
      h.remove();
      return;
    }
  }
  // Any other h1 is a section of this article, not a second title.
  for (final h in content.getElementsByTagName('h1').toList()) {
    final h2 = dom.Element.tag('h2');
    h.reparentChildren(h2);
    h.replaceWith(h2);
  }
}

final RegExp _ws = RegExp(r'\s+');
String _squash(String s) => s.replaceAll(_ws, ' ').trim();

/// Lowercase letters and digits only, for loose comparisons.
String normalizeText(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');
