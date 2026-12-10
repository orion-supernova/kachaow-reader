import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:xml/xml.dart';

import '../html/text_hygiene.dart';
import 'epub_archive.dart';

class ManifestItem {
  const ManifestItem({
    required this.id,
    required this.href,
    required this.path,
    required this.mediaType,
    required this.properties,
  });

  final String id;
  final String href;

  /// Archive path (resolved; the stored name when the file exists).
  final String path;
  final String mediaType;
  final Set<String> properties;

  bool get isDocument {
    final mt = mediaType.toLowerCase();
    if (mt.contains('html') || mt == 'application/x-dtbook+xml') return true;
    if (mt.startsWith('image/') || mt.contains('css') || mt.contains('font')) {
      return false;
    }
    // Missing or wrong media types are common; trust the extension.
    return RegExp(r'\.(x?html?|xml)$', caseSensitive: false).hasMatch(path);
  }

  bool get isImage =>
      mediaType.toLowerCase().startsWith('image/') ||
      RegExp(
        r'\.(jpe?g|png|gif|webp|bmp)$',
        caseSensitive: false,
      ).hasMatch(path);
}

class SpineRef {
  const SpineRef(this.idref, {this.linear = true, this.properties = const {}});
  final String idref;
  final bool linear;
  final Set<String> properties;
}

/// One table-of-contents entry, flattened, with its nesting depth (1 =
/// top level).
class TocEntry {
  const TocEntry({
    required this.label,
    required this.path,
    required this.depth,
    this.fragment,
  });

  final String label;
  final String path;
  final String? fragment;
  final int depth;

  @override
  String toString() => 'TocEntry($depth "$label" → $path#${fragment ?? ''})';
}

class EpubMetadata {
  const EpubMetadata({
    this.title,
    this.author,
    this.language,
    this.publisher,
    this.description,
  });

  final String? title;
  final String? author;
  final String? language;
  final String? publisher;
  final String? description;
}

/// The parsed package document (OPF): manifest, spine, metadata, guide.
class OpfPackage {
  OpfPackage({
    required this.opfPath,
    required this.manifest,
    required this.spine,
    required this.metadata,
    this.tocId,
    this.coverId,
    this.guide = const [],
    this.fixedLayout = false,
  });

  final String opfPath;
  final Map<String, ManifestItem> manifest;
  final List<SpineRef> spine;
  final EpubMetadata metadata;

  /// The NCX's manifest id (EPUB 2 `<spine toc="ncx">`).
  final String? tocId;

  /// Cover image manifest id (`<meta name="cover">` / `cover-image`).
  final String? coverId;

  /// `<guide>` references: (type, archive path).
  final List<(String, String)> guide;

  /// `rendition:layout` is `pre-paginated` (or Apple/Kindle equivalents).
  final bool fixedLayout;

  String get baseDir => EpubArchive.dirOf(opfPath);

  ManifestItem? get navItem {
    for (final item in manifest.values) {
      if (item.properties.contains('nav')) return item;
    }
    return null;
  }

  /// Locates the package document: `META-INF/container.xml` first, then
  /// any `.opf` in the archive (container missing, or pointing nowhere).
  static String? findOpfPath(EpubArchive archive) {
    final container = archive.text('META-INF/container.xml');
    if (container != null) {
      for (final m in RegExp(
        r'''full-path\s*=\s*["']([^"']+)["']''',
      ).allMatches(container)) {
        final found = archive.find(m.group(1)!);
        if (found != null && found.toLowerCase().endsWith('.opf')) return found;
      }
      for (final m in RegExp(
        r'''full-path\s*=\s*["']([^"']+)["']''',
      ).allMatches(container)) {
        final found = archive.find(m.group(1)!);
        if (found != null) return found;
      }
    }
    final candidates =
        archive.paths.where((p) => p.toLowerCase().endsWith('.opf')).toList()
          ..sort((a, b) => a.length.compareTo(b.length));
    return candidates.firstOrNull;
  }

  static OpfPackage? parse(EpubArchive archive, String opfPath) {
    final source = archive.text(opfPath);
    if (source == null) return null;
    final doc = parseXmlLeniently(source);
    final pkg = doc != null
        ? _fromXml(archive, opfPath, doc)
        : _fromRegex(archive, opfPath, source);
    if (pkg == null || pkg.manifest.isEmpty) return null;
    return pkg;
  }

  static OpfPackage? _fromXml(
    EpubArchive archive,
    String opfPath,
    XmlDocument doc,
  ) {
    final baseDir = EpubArchive.dirOf(opfPath);
    final elements = doc.descendants.whereType<XmlElement>().toList();
    Iterable<XmlElement> named(String local) =>
        elements.where((e) => e.name.local == local);

    final manifest = <String, ManifestItem>{};
    for (final item in named('item')) {
      final id = _attr(item, 'id');
      final href = _attr(item, 'href');
      if (id == null || href == null || href.isEmpty) continue;
      manifest.putIfAbsent(
        id,
        () => _item(
          archive,
          baseDir,
          id,
          href,
          _attr(item, 'media-type'),
          _attr(item, 'properties'),
        ),
      );
    }

    final spineEl = named('spine').firstOrNull;
    final spine = <SpineRef>[
      for (final ref in named('itemref'))
        if (_attr(ref, 'idref') case final idref?)
          SpineRef(
            idref,
            linear:
                (_attr(ref, 'linear') ?? 'yes').trim().toLowerCase() != 'no',
            properties: _tokens(_attr(ref, 'properties')),
          ),
    ];

    // Metadata, with EPUB 3 `refines` resolved: <meta refines="#t1"
    // property="title-type">main</meta>.
    final refines = <String, Map<String, String>>{};
    String? coverId;
    var fixedLayout = false;
    for (final meta in named('meta')) {
      final property = _attr(meta, 'property');
      final refined = _attr(meta, 'refines');
      final value = meta.innerText.trim();
      if (refined != null && property != null) {
        final id = refined.startsWith('#') ? refined.substring(1) : refined;
        (refines[id] ??= {})[property.toLowerCase()] = value;
      }
      final name = _attr(meta, 'name')?.toLowerCase();
      final content = _attr(meta, 'content');
      if (name == 'cover' && content != null) coverId = content.trim();
      if (property == 'rendition:layout' && value == 'pre-paginated') {
        fixedLayout = true;
      }
      if (name == 'fixed-layout' && content?.toLowerCase() == 'true') {
        fixedLayout = true;
      }
    }
    if (spine.isNotEmpty &&
        spine.every(
          (s) => s.properties.contains('rendition:layout-pre-paginated'),
        )) {
      fixedLayout = true;
    }
    final apple = archive.text('META-INF/com.apple.ibooks.display-options.xml');
    if (apple != null &&
        RegExp(
          r'''name\s*=\s*["']fixed-layout["']\s*>\s*true''',
        ).hasMatch(apple)) {
      fixedLayout = true;
    }
    coverId ??= manifest.values
        .where((i) => i.properties.contains('cover-image'))
        .firstOrNull
        ?.id;

    final guide = <(String, String)>[];
    for (final ref in named('reference')) {
      final type = _attr(ref, 'type')?.toLowerCase();
      final href = _attr(ref, 'href');
      if (type == null || href == null) continue;
      final path =
          archive.resolve(baseDir, href) ??
          EpubArchive.resolveHref(baseDir, href);
      guide.add((type, path));
    }

    return OpfPackage(
      opfPath: opfPath,
      manifest: manifest,
      spine: spine,
      metadata: _metadata(named, refines),
      tocId: spineEl == null ? null : _attr(spineEl, 'toc'),
      coverId: coverId,
      guide: guide,
      fixedLayout: fixedLayout,
    );
  }

  static ManifestItem _item(
    EpubArchive archive,
    String baseDir,
    String id,
    String href,
    String? mediaType,
    String? properties,
  ) {
    final path =
        archive.resolve(baseDir, href) ??
        EpubArchive.resolveHref(baseDir, href);
    return ManifestItem(
      id: id,
      href: href,
      path: path,
      mediaType: mediaType ?? '',
      properties: _tokens(properties),
    );
  }

  static EpubMetadata _metadata(
    Iterable<XmlElement> Function(String) named,
    Map<String, Map<String, String>> refines,
  ) {
    String? clean(String? s) {
      if (s == null) return null;
      final t = decodeLeftoverEntities(
        s,
      ).replaceAll(RegExp(r'\s+'), ' ').trim();
      return t.isEmpty ? null : t;
    }

    // Title: the one refined as title-type "main"; else the lowest
    // display-seq; else the first that isn't a subtitle/collection.
    final titles = <({String text, String? type, int seq})>[];
    for (final t in named('title')) {
      if (t.parent is XmlElement &&
          (t.parent! as XmlElement).name.local != 'metadata' &&
          (t.parent! as XmlElement).name.local != 'dc-metadata') {
        continue;
      }
      final text = clean(t.innerText);
      if (text == null) continue;
      final id = _attr(t, 'id');
      final r = id == null ? null : refines[id];
      titles.add((
        text: text,
        type: r?['title-type']?.toLowerCase(),
        seq: int.tryParse(r?['display-seq'] ?? '') ?? 1 << 20,
      ));
    }
    String? title = titles.where((t) => t.type == 'main').firstOrNull?.text;
    if (title == null) {
      final plain =
          titles
              .where(
                (t) =>
                    t.type != 'subtitle' &&
                    t.type != 'collection' &&
                    t.type != 'short' &&
                    t.type != 'edition',
              )
              .toList()
            ..sort((a, b) => a.seq.compareTo(b.seq));
      title = (plain.isNotEmpty ? plain.first : titles.firstOrNull)?.text;
    }

    // Authors: creators with role "aut" (or no role); illustrators,
    // translators and editors only when nobody else is credited.
    final creators = <({String name, String? role})>[];
    for (final c in named('creator')) {
      final id = _attr(c, 'id');
      final r = id == null ? null : refines[id];
      var name = clean(c.innerText);
      final fileAs = clean(_attr(c, 'file-as') ?? r?['file-as']);
      if (name == null && fileAs != null) name = _unFileAs(fileAs);
      if (name == null) continue;
      final role = (_attr(c, 'role') ?? r?['role'])?.trim().toLowerCase();
      creators.add((name: name, role: role));
    }
    var authors = creators
        .where((c) => c.role == null || c.role == 'aut' || c.role!.isEmpty)
        .map((c) => c.name)
        .toList();
    if (authors.isEmpty) authors = creators.map((c) => c.name).toList();
    final unique = <String>[];
    for (final a in authors) {
      if (!unique.contains(a)) unique.add(a);
    }

    String? first(String local) => named(
      local,
    ).map((e) => clean(e.innerText)).whereType<String>().firstOrNull;

    final description = first('description');
    return EpubMetadata(
      title: title,
      author: unique.isEmpty ? null : unique.join(', '),
      language: first('language'),
      publisher: first('publisher'),
      description: description == null ? null : _stripTags(description),
    );
  }

  /// "Austen, Jane" → "Jane Austen".
  static String _unFileAs(String fileAs) {
    final comma = fileAs.indexOf(',');
    if (comma < 0) return fileAs;
    final last = fileAs.substring(0, comma).trim();
    final rest = fileAs.substring(comma + 1).trim();
    return rest.isEmpty ? last : '$rest $last';
  }

  /// Descriptions in the wild often arrive as raw (X)HTML — strip tags
  /// and collapse whitespace so the details sheet gets plain prose.
  static String? _stripTags(String raw) {
    final text = decodeLeftoverEntities(
      raw.replaceAll(RegExp(r'<[^>]+>'), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
    return text.isEmpty ? null : text;
  }

  /// Last resort for an OPF that no XML repair can parse: pull the
  /// manifest, spine and basic metadata with patterns.
  static OpfPackage? _fromRegex(
    EpubArchive archive,
    String opfPath,
    String source,
  ) {
    final baseDir = EpubArchive.dirOf(opfPath);
    Map<String, String> attrs(String tag) {
      final out = <String, String>{};
      for (final m in RegExp(
        r'''([\w:\-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
      ).allMatches(tag)) {
        var name = m.group(1)!.toLowerCase();
        final colon = name.indexOf(':');
        if (colon >= 0) name = name.substring(colon + 1);
        out[name] = m.group(2) ?? m.group(3) ?? '';
      }
      return out;
    }

    final manifest = <String, ManifestItem>{};
    for (final m in RegExp(r'<(?:\w+:)?item\b([^>]*)>').allMatches(source)) {
      final a = attrs(m.group(1)!);
      final id = a['id'];
      final href = a['href'];
      if (id == null || href == null) continue;
      manifest.putIfAbsent(
        id,
        () =>
            _item(archive, baseDir, id, href, a['media-type'], a['properties']),
      );
    }
    final spine = <SpineRef>[
      for (final m in RegExp(r'<(?:\w+:)?itemref\b([^>]*)>').allMatches(source))
        if (attrs(m.group(1)!)['idref'] case final idref?)
          SpineRef(idref, linear: attrs(m.group(1)!)['linear'] != 'no'),
    ];
    String? tag(String name) {
      final m = RegExp(
        '<(?:\\w+:)?$name\\b[^>]*>([\\s\\S]*?)</(?:\\w+:)?$name>',
      ).firstMatch(source);
      final t = m == null ? null : _stripTags(m.group(1)!);
      return t;
    }

    return OpfPackage(
      opfPath: opfPath,
      manifest: manifest,
      spine: spine,
      metadata: EpubMetadata(
        title: tag('title'),
        author: tag('creator'),
        language: tag('language'),
        publisher: tag('publisher'),
        description: tag('description'),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Table of contents

  /// The book's TOC, flattened in reading order with depths: the EPUB 3
  /// navigation document when it has entries, else the EPUB 2 NCX.
  List<TocEntry> readToc(EpubArchive archive) {
    final nav = navItem;
    if (nav != null) {
      final source = archive.text(nav.path);
      if (source != null) {
        final entries = _navEntries(
          source,
          EpubArchive.dirOf(nav.path),
          archive,
        );
        if (entries.isNotEmpty) return entries;
      }
    }
    ManifestItem? ncx = tocId == null ? null : manifest[tocId];
    ncx ??= manifest.values
        .where(
          (i) =>
              i.mediaType.toLowerCase().contains('dtbncx') ||
              i.path.toLowerCase().endsWith('.ncx'),
        )
        .firstOrNull;
    if (ncx == null) return const [];
    final source = archive.text(ncx.path);
    if (source == null) return const [];
    return _ncxEntries(source, EpubArchive.dirOf(ncx.path), archive);
  }

  /// Landmark / guide targets that are front matter by declaration
  /// (cover, title page, copyright, contents) — candidates to skip.
  Set<String> frontMatterPaths(EpubArchive archive) {
    const types = {
      'cover', 'title-page', 'titlepage', 'toc', 'copyright-page', //
      'copyright', 'imprint', 'colophon', 'halftitlepage', 'loi', 'lot',
    };
    final out = <String>{};
    for (final (type, path) in guide) {
      if (types.contains(type)) out.add(path);
    }
    final nav = navItem;
    if (nav != null) {
      final source = archive.text(nav.path);
      if (source != null) {
        final document = html_parser.parse(prepareMarkup(source));
        for (final navEl in document.getElementsByTagName('nav')) {
          if (!(navEl.attributes['epub:type'] ?? '').contains('landmarks')) {
            continue;
          }
          for (final a in navEl.getElementsByTagName('a')) {
            final type = (a.attributes['epub:type'] ?? '').toLowerCase();
            final href = a.attributes['href'];
            if (href == null) continue;
            if (type.split(RegExp(r'\s+')).any(types.contains)) {
              out.add(
                archive.resolve(EpubArchive.dirOf(nav.path), href) ??
                    EpubArchive.resolveHref(EpubArchive.dirOf(nav.path), href),
              );
            }
          }
        }
      }
    }
    return out;
  }

  static List<TocEntry> _navEntries(
    String source,
    String dir,
    EpubArchive archive,
  ) {
    final document = html_parser.parse(prepareMarkup(source));
    final navs = document.getElementsByTagName('nav');
    dom.Element? toc;
    for (final n in navs) {
      final type = n.attributes['epub:type'] ?? n.attributes['role'] ?? '';
      if (type.contains('toc')) {
        toc = n;
        break;
      }
    }
    toc ??= navs.firstOrNull;
    if (toc == null) return const [];
    final list =
        toc.children
            .where((c) => c.localName == 'ol' || c.localName == 'ul')
            .firstOrNull ??
        toc.getElementsByTagName('ol').firstOrNull;
    if (list == null) return const [];
    final out = <TocEntry>[];
    void walk(dom.Element ol, int depth) {
      for (final li in ol.children.where((c) => c.localName == 'li')) {
        final a = li.children.where((c) => c.localName == 'a').firstOrNull;
        final label = _squash(
          (a ?? li.children.where((c) => c.localName == 'span').firstOrNull)
                  ?.text ??
              '',
        );
        final href = a?.attributes['href'];
        if (href != null && href.isNotEmpty && label.isNotEmpty) {
          out.add(_entry(archive, dir, href, label, depth));
        }
        for (final sub in li.children.where(
          (c) => c.localName == 'ol' || c.localName == 'ul',
        )) {
          walk(sub, depth + 1);
        }
      }
    }

    walk(list, 1);
    return out;
  }

  static List<TocEntry> _ncxEntries(
    String source,
    String dir,
    EpubArchive archive,
  ) {
    final doc = parseXmlLeniently(source);
    if (doc == null) return const [];
    final navMap = doc.descendants
        .whereType<XmlElement>()
        .where((e) => e.name.local == 'navMap')
        .firstOrNull;
    if (navMap == null) return const [];
    final out = <TocEntry>[];
    void walk(XmlElement parent, int depth) {
      for (final point in parent.childElements.where(
        (e) => e.name.local == 'navPoint',
      )) {
        final label = _squash(
          point.childElements
                  .where((e) => e.name.local == 'navLabel')
                  .firstOrNull
                  ?.innerText ??
              '',
        );
        final src = point.childElements
            .where((e) => e.name.local == 'content')
            .firstOrNull
            ?.getAttribute('src');
        if (src != null && src.isNotEmpty && label.isNotEmpty) {
          out.add(_entry(archive, dir, src, label, depth));
        }
        walk(point, depth + 1);
      }
    }

    walk(navMap, 1);
    return out;
  }

  static TocEntry _entry(
    EpubArchive archive,
    String dir,
    String href,
    String label,
    int depth,
  ) {
    final hash = href.indexOf('#');
    String? fragment;
    if (hash >= 0 && hash < href.length - 1) {
      fragment = href.substring(hash + 1);
      try {
        fragment = Uri.decodeComponent(fragment);
      } catch (_) {}
    }
    return TocEntry(
      label: label,
      path: archive.resolve(dir, href) ?? EpubArchive.resolveHref(dir, href),
      fragment: fragment,
      depth: depth,
    );
  }

  static String _squash(String s) =>
      cleanTextNode(s).replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? _attr(XmlElement e, String local) {
  for (final a in e.attributes) {
    if (a.name.local == local) return a.value;
  }
  return null;
}

Set<String> _tokens(String? s) => s == null || s.trim().isEmpty
    ? const {}
    : s.trim().split(RegExp(r'\s+')).toSet();

/// Parses XML, repairing the faults real OPF/NCX files have: a BOM or
/// whitespace before the declaration, bare `&`, and HTML entities
/// (`&nbsp;`) XML doesn't define. Null when it still won't parse.
XmlDocument? parseXmlLeniently(String source) {
  var s = source;
  if (s.startsWith('\uFEFF')) s = s.substring(1);
  s = s.trimLeft();
  try {
    return XmlDocument.parse(s);
  } on XmlException {
    // fall through to repair
  } catch (_) {
    return null;
  }
  final repaired = s.replaceAllMapped(
    RegExp(r'&(?!(?:amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)([A-Za-z]\w*;)?'),
    (m) {
      final named = m.group(1);
      if (named != null) {
        final decoded = decodeLeftoverEntities('&$named');
        if (decoded != '&$named') {
          return decoded.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
        }
      }
      return '&amp;${named ?? ''}';
    },
  );
  try {
    return XmlDocument.parse(repaired);
  } catch (_) {
    return null;
  }
}
