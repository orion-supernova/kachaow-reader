import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'block_builder.dart';
import 'extractor.dart';
import 'raw_block.dart';
import 'text_decoding.dart';
import 'txt_extractor.dart' show PlainTextStructurer, titleFromFileName;

/// OpenDocument Text: `.odt` (zipped), `.ott` (template) and `.fodt`
/// (flat, single-file XML) — LibreOffice's native format.
///
/// The body is `office:text`: `text:h` headings carry their
/// `text:outline-level`, `text:p` paragraphs and `text:span`s take their
/// look from named styles (automatic styles in `content.xml`, common
/// styles in `styles.xml`, chained by `style:parent-style-name`), so bold,
/// italic, centring, hidden text and quotation styles are resolved there.
/// Lists get their bullet or computed number from the list style; tables
/// become one paragraph per row; `text:line-break` is a line break;
/// `text:s`/`text:tab` are spaces. Notes, annotations, tracked deletions
/// and generated indexes (table of contents, alphabetical index,
/// bibliography) are not reading text.
class OdtExtractor implements Extractor {
  const OdtExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    XmlDocument? content;
    XmlDocument? styles;
    XmlDocument? meta;
    if (bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      final Archive archive;
      try {
        archive = ZipDecoder().decodeBytes(bytes, verify: false);
      } catch (e) {
        throw ExtractionException('This document could not be opened. ($e)');
      }
      XmlDocument? part(String name) {
        final file = archive.files
            .where((f) => f.isFile && f.name == name)
            .firstOrNull;
        if (file == null) return null;
        try {
          return XmlDocument.parse(decodeXmlBytes(file.content));
        } on XmlException {
          if (name == 'content.xml') {
            throw const ExtractionException(
              'This document is damaged and could not be read.',
            );
          }
          return null;
        }
      }

      content = part('content.xml');
      styles = part('styles.xml');
      meta = part('meta.xml');
      if (content == null) {
        throw const ExtractionException(
          'This file is not a valid OpenDocument text (no content.xml).',
        );
      }
    } else {
      // Flat ODF: everything in one XML document.
      try {
        content = XmlDocument.parse(decodeXmlBytes(bytes));
      } on XmlException {
        throw const ExtractionException(
          'This document is damaged and could not be read.',
        );
      }
      styles = content;
      meta = content;
    }

    final ns = _OdfNs.fromRoot(content.rootElement);
    final styleSheet = _StyleSheet(ns)
      ..read(styles)
      ..read(content);
    final walker = _OdtWalker(ns, styleSheet);
    final body = content.rootElement.childElements
        .where((e) => ns.isOffice(e, 'body'))
        .firstOrNull;
    final text = body?.childElements
        .where((e) => ns.isOffice(e, 'text'))
        .firstOrNull;
    if (text != null) walker.blockContainer(text);
    final blocks = PlainTextStructurer.stripGutenbergBlocks(walker.blocks);
    if (blocks.isEmpty) {
      throw const ExtractionException(
        'No readable text was found in this document.',
      );
    }

    final info = _meta(meta);
    final firstHeading = blocks
        .where((b) => b.kind == BlockKind.heading)
        .firstOrNull
        ?.text
        .replaceAll('\n', ' ');
    return ExtractionResult(
      blocks: blocks,
      title: info.title ?? firstHeading ?? titleFromFileName(fileName),
      author: info.author,
      language: info.language,
      description: info.description,
    );
  }

  static ({
    String? title,
    String? author,
    String? language,
    String? description,
  })
  _meta(XmlDocument? meta) {
    XmlElement? officeMeta;
    if (meta != null) {
      final root = meta.rootElement;
      officeMeta =
          root.name.local == 'document-meta' || root.name.local == 'document'
          ? root.childElements.where((e) => e.name.local == 'meta').firstOrNull
          : null;
    }
    String? field(String local) {
      final value = officeMeta?.childElements
          .where((e) => e.name.local == local)
          .firstOrNull
          ?.innerText
          .trim();
      return value == null || value.isEmpty ? null : value;
    }

    return (
      title: field('title'),
      author: field('creator') ?? field('initial-creator'),
      language: field('language'),
      description: field('description'),
    );
  }
}

/// ODF namespaces by prefix, read from the root's declarations.
class _OdfNs {
  _OdfNs(this._prefixes);

  static const text = 'urn:oasis:names:tc:opendocument:xmlns:text:1.0';
  static const style = 'urn:oasis:names:tc:opendocument:xmlns:style:1.0';
  static const fo =
      'urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0';
  static const office = 'urn:oasis:names:tc:opendocument:xmlns:office:1.0';
  static const table = 'urn:oasis:names:tc:opendocument:xmlns:table:1.0';
  static const draw = 'urn:oasis:names:tc:opendocument:xmlns:drawing:1.0';

  /// prefix → namespace URI.
  final Map<String?, String> _prefixes;

  factory _OdfNs.fromRoot(XmlElement root) {
    final prefixes = <String?, String>{
      'text': text,
      'style': style,
      'fo': fo,
      'office': office,
      'table': table,
      'draw': draw,
    };
    for (final a in root.attributes) {
      if (a.name.prefix == 'xmlns') prefixes[a.name.local] = a.value;
      if (a.name.qualified == 'xmlns') prefixes[null] = a.value;
    }
    return _OdfNs(prefixes);
  }

  String? uriOf(XmlName name) => _prefixes[name.prefix];

  bool isIn(XmlElement e, String uri, [String? local]) =>
      uriOf(e.name) == uri && (local == null || e.name.local == local);

  bool isText(XmlElement e, [String? local]) => isIn(e, text, local);
  bool isOffice(XmlElement e, [String? local]) => isIn(e, office, local);

  String? attr(XmlElement? e, String uri, String local) {
    if (e == null) return null;
    for (final a in e.attributes) {
      if (a.name.local == local && uriOf(a.name) == uri) return a.value;
    }
    return null;
  }
}

class _OdfStyle {
  String? parent;
  String? displayName;
  String? align;
  bool? bold;
  bool? italic;
  bool? hidden;
  int? outlineLevel;
  double? marginLeft;
  double? marginRight;
}

/// A level of a list style.
class _ListLevel {
  _ListLevel({
    required this.bullet,
    this.format = '1',
    this.prefix = '',
    this.suffix = '',
    this.start = 1,
    this.displayLevels = 1,
  });

  final bool bullet;
  final String format;
  final String prefix;
  final String suffix;
  final int start;
  final int displayLevels;
}

class _StyleSheet {
  _StyleSheet(this.ns);

  final _OdfNs ns;
  final Map<String, _OdfStyle> styles = {};
  final Map<String, Map<int, _ListLevel>> lists = {};

  void read(XmlDocument? doc) {
    if (doc == null) return;
    final ns = _OdfNs.fromRoot(doc.rootElement);
    for (final container in doc.rootElement.childElements) {
      final local = container.name.local;
      if (local != 'styles' && local != 'automatic-styles') continue;
      for (final el in container.childElements) {
        if (ns.isIn(el, _OdfNs.style, 'style')) {
          _readStyle(ns, el);
        } else if (ns.isText(el, 'list-style')) {
          _readList(ns, el);
        }
      }
    }
  }

  static bool? _weightBold(String? weight) {
    if (weight == null) return null;
    if (weight == 'bold') return true;
    if (weight == 'normal') return false;
    final n = int.tryParse(weight);
    return n == null ? null : n >= 600;
  }

  /// A length ("1.5cm", "0.5in", "12pt", "10mm") in twips.
  static double? _length(String? v) {
    if (v == null) return null;
    final m = RegExp(r'^(-?[\d.]+)\s*(cm|mm|in|pt|pc|px)?$').firstMatch(v);
    if (m == null) return null;
    final value = double.tryParse(m.group(1)!) ?? 0;
    return switch (m.group(2)) {
      'cm' => value * 567,
      'mm' => value * 56.7,
      'in' => value * 1440,
      'pt' => value * 20,
      'pc' => value * 240,
      'px' => value * 15,
      _ => value,
    };
  }

  void _readStyle(_OdfNs ns, XmlElement el) {
    final name = ns.attr(el, _OdfNs.style, 'name');
    if (name == null) return;
    final s = _OdfStyle()
      ..parent = ns.attr(el, _OdfNs.style, 'parent-style-name')
      ..displayName =
          (ns.attr(el, _OdfNs.style, 'display-name') ??
                  name.replaceAll('_20_', ' '))
              .toLowerCase();
    final level = ns.attr(el, _OdfNs.style, 'default-outline-level');
    if (level != null) s.outlineLevel = int.tryParse(level);
    for (final props in el.childElements) {
      switch (props.name.local) {
        case 'paragraph-properties':
          s.align = ns.attr(props, _OdfNs.fo, 'text-align');
          s.marginLeft = _length(ns.attr(props, _OdfNs.fo, 'margin-left'));
          s.marginRight = _length(ns.attr(props, _OdfNs.fo, 'margin-right'));
        case 'text-properties':
          s.bold = _weightBold(ns.attr(props, _OdfNs.fo, 'font-weight'));
          final fontStyle = ns.attr(props, _OdfNs.fo, 'font-style');
          if (fontStyle != null) {
            s.italic = fontStyle == 'italic' || fontStyle == 'oblique';
          }
          final display = ns.attr(props, _OdfNs.text, 'display');
          if (display != null) s.hidden = display == 'none';
      }
    }
    styles[name] = s;
  }

  void _readList(_OdfNs ns, XmlElement el) {
    final name = ns.attr(el, _OdfNs.style, 'name');
    if (name == null) return;
    final levels = <int, _ListLevel>{};
    for (final level in el.childElements) {
      final n = int.tryParse(ns.attr(level, _OdfNs.text, 'level') ?? '') ?? 1;
      if (level.name.local == 'list-level-style-number') {
        levels[n] = _ListLevel(
          bullet: false,
          format: ns.attr(level, _OdfNs.style, 'num-format') ?? '1',
          prefix: ns.attr(level, _OdfNs.style, 'num-prefix') ?? '',
          suffix: ns.attr(level, _OdfNs.style, 'num-suffix') ?? '',
          start:
              int.tryParse(ns.attr(level, _OdfNs.text, 'start-value') ?? '') ??
              1,
          displayLevels:
              int.tryParse(
                ns.attr(level, _OdfNs.text, 'display-levels') ?? '',
              ) ??
              1,
        );
      } else {
        levels[n] = _ListLevel(bullet: level.name.local.contains('bullet'));
      }
    }
    lists[name] = levels;
  }

  /// [name] resolved through its parent chain: properties, and the
  /// lowercased display names (own first).
  (_OdfStyle, List<String>) resolve(String? name) {
    final out = _OdfStyle();
    final names = <String>[];
    final seen = <String>{};
    var current = name;
    while (current != null && seen.add(current) && seen.length < 32) {
      final s = styles[current];
      if (s == null) {
        names.add(current.replaceAll('_20_', ' ').toLowerCase());
        break;
      }
      names.add(s.displayName ?? '');
      out
        ..align ??= s.align
        ..bold ??= s.bold
        ..italic ??= s.italic
        ..hidden ??= s.hidden
        ..outlineLevel ??= s.outlineLevel
        ..marginLeft ??= s.marginLeft
        ..marginRight ??= s.marginRight;
      current = s.parent;
    }
    return (out, names);
  }
}

/// List state while walking a `text:list`.
class _ListContext {
  _ListContext(this.styleName, this.depth, this.counters);

  final String? styleName;
  final int depth;

  /// Counters per level (1-based), shared down the nesting.
  final List<int?> counters;
}

class _OdtWalker {
  _OdtWalker(this.ns, this.sheet);

  final _OdfNs ns;
  final _StyleSheet sheet;
  final List<RawBlock> blocks = [];
  bool _pendingBreak = false;

  /// Last counters per list style, for `text:continue-numbering`.
  final Map<String?, List<int?>> _lastCounters = {};

  static final RegExp _quoteName = RegExp(
    r'^(?:quotations?|quote|intense quote|block text|block quotation|'
    r'epigraph|zitat|alıntı|citation|cita|citazione|цитата|cytat)$',
  );
  static final RegExp _titleName = RegExp(r'^(?:title|titel|titre|título)$');
  static final RegExp _subtitleName = RegExp(
    r'^(?:subtitle|untertitel|sous-titre|subtítulo)$',
  );
  static final RegExp _headingName = RegExp(r'^heading\s*([1-9])$');

  /// Generated or non-flow containers.
  static const _skipped = {
    'table-of-content',
    'alphabetical-index',
    'bibliography',
    'illustration-index',
    'table-index',
    'object-index',
    'user-index',
    'tracked-changes',
    'sequence-decls',
    'variable-decls',
    'user-field-decls',
    'note',
    'annotation',
  };

  void _emit(RawBlock? block) {
    if (block == null) return;
    if (_pendingBreak) {
      if (block.kind != BlockKind.heading) {
        block = block.withStructure(breakBefore: true);
      }
      _pendingBreak = false;
    }
    blocks.add(block);
  }

  void blockContainer(XmlElement el, [_ListContext? list]) {
    for (final child in el.childElements) {
      final local = child.name.local;
      if (_skipped.contains(local)) continue;
      if (ns.isText(child)) {
        switch (local) {
          case 'p' || 'h':
            _paragraph(child, list: list);
          case 'list':
            _list(child, list);
          case 'soft-page-break' || 'deletion':
            break;
          default:
            // section, index bodies we keep, changed regions' insertions…
            blockContainer(child, list);
        }
      } else if (ns.isIn(child, _OdfNs.table, 'table')) {
        _table(child);
      } else if (local == 'frame' || local == 'text-box') {
        blockContainer(child, list);
      }
    }
  }

  void _list(XmlElement el, _ListContext? parent) {
    final styleName =
        ns.attr(el, _OdfNs.text, 'style-name') ?? parent?.styleName;
    final depth = (parent?.depth ?? 0) + 1;
    final continues =
        ns.attr(el, _OdfNs.text, 'continue-numbering') == 'true' ||
        ns.attr(el, _OdfNs.text, 'continue-list') != null;
    final counters =
        parent?.counters ??
        (continues ? _lastCounters[styleName] : null) ??
        List<int?>.filled(11, null);
    if (parent == null) _lastCounters[styleName] = counters;
    final ctx = _ListContext(styleName, depth, counters);
    for (final item in el.childElements) {
      if (!ns.isText(item)) continue;
      if (item.name.local == 'list-item') {
        final override = int.tryParse(
          ns.attr(item, _OdfNs.text, 'start-value') ?? '',
        );
        _listItem(item, ctx, numbered: true, startOverride: override);
      } else if (item.name.local == 'list-header') {
        _listItem(item, ctx, numbered: false);
      }
    }
  }

  void _listItem(
    XmlElement item,
    _ListContext ctx, {
    required bool numbered,
    int? startOverride,
  }) {
    String? label = numbered ? _label(ctx, startOverride) : null;
    for (final child in item.childElements) {
      if (!ns.isText(child)) continue;
      switch (child.name.local) {
        case 'p' || 'h':
          _paragraph(child, list: ctx, label: label ?? '');
          label = null;
        case 'list':
          _list(child, ctx);
      }
    }
  }

  String _label(_ListContext ctx, int? startOverride) {
    final levels = sheet.lists[ctx.styleName] ?? const <int, _ListLevel>{};
    final level = levels[ctx.depth];
    final d = ctx.depth.clamp(1, 10);
    final c = ctx.counters;
    final start = level?.start ?? 1;
    c[d] = startOverride ?? (c[d] == null ? start : c[d]! + 1);
    for (var i = d + 1; i < c.length; i++) {
      c[i] = null;
    }
    if (level == null || level.bullet) return '• ';
    if (level.format.isEmpty) return '';
    final parts = <String>[];
    for (var i = (d - level.displayLevels + 1).clamp(1, d); i <= d; i++) {
      final l = levels[i];
      parts.add(_format(c[i] ?? l?.start ?? 1, l?.format ?? '1'));
    }
    return '${level.prefix}${parts.join('.')}${level.suffix} ';
  }

  static String _format(int n, String format) =>
      formatListNumber(n, format.isEmpty ? '1' : format);

  void _paragraph(XmlElement p, {_ListContext? list, String label = ''}) {
    final styleName = ns.attr(p, _OdfNs.text, 'style-name');
    final (style, names) = sheet.resolve(styleName);
    final builder = BlockBuilder();
    final boxes = <XmlElement>[];
    _inline(
      p,
      builder,
      boxes,
      italic: style.italic ?? false,
      bold: style.bold ?? false,
    );

    int? level;
    if (p.name.local == 'h') {
      level =
          int.tryParse(ns.attr(p, _OdfNs.text, 'outline-level') ?? '') ??
          style.outlineLevel ??
          1;
    } else if (style.outlineLevel != null && style.outlineLevel! > 0) {
      level = style.outlineLevel;
    } else {
      for (final name in names) {
        final m = _headingName.firstMatch(name);
        if (m != null) {
          level = int.parse(m.group(1)!);
          break;
        }
        if (_titleName.hasMatch(name)) {
          level = 1;
          break;
        }
        if (_subtitleName.hasMatch(name)) {
          level = 2;
          break;
        }
      }
    }
    final centered = style.align == 'center';
    final quote =
        level == null &&
        list == null &&
        !centered &&
        (names.any(_quoteName.hasMatch) ||
            ((style.marginLeft ?? 0) >= 567 &&
                (style.marginRight ?? 0) >= 567));

    final normalized = builder.normalized();
    if (normalized != null && sceneBreakOrnament.hasMatch(normalized.$1)) {
      if (blocks.isNotEmpty) _pendingBreak = true;
    } else if (!(style.hidden ?? false)) {
      _emit(
        builder.build(
          kind: level == null ? BlockKind.paragraph : BlockKind.heading,
          level: level?.clamp(1, 6),
          quote: quote,
          centered: centered,
          prefix: label,
        ),
      );
    }
    for (final box in boxes) {
      blockContainer(box);
    }
  }

  void _inline(
    XmlElement el,
    BlockBuilder out,
    List<XmlElement> boxes, {
    required bool italic,
    required bool bold,
  }) {
    for (final node in el.children) {
      if (node is XmlText || node is XmlCDATA) {
        out.write(node.value ?? '', italic: italic, bold: bold);
        continue;
      }
      if (node is! XmlElement) continue;
      final local = node.name.local;
      if (_skipped.contains(local)) continue;
      switch (local) {
        case 'span':
          final (style, _) = sheet.resolve(
            ns.attr(node, _OdfNs.text, 'style-name'),
          );
          if (style.hidden ?? false) continue;
          _inline(
            node,
            out,
            boxes,
            italic: style.italic ?? italic,
            bold: style.bold ?? bold,
          );
        case 'line-break':
          out.lineBreak();
        case 'tab':
          out.write(' ');
        case 's':
          final count =
              int.tryParse(ns.attr(node, _OdfNs.text, 'c') ?? '') ?? 1;
          out.write(' ' * count.clamp(1, 100));
        case 'frame':
          // Text boxes follow their anchor paragraph; images are skipped.
          for (final c in node.childElements) {
            if (c.name.local == 'text-box') boxes.add(c);
          }
        case 'ruby':
          for (final c in node.childElements) {
            if (c.name.local == 'ruby-base') {
              _inline(c, out, boxes, italic: italic, bold: bold);
            }
          }
        case 'hidden-text' ||
            'hidden-paragraph' ||
            'page-number' ||
            'page-count' ||
            'soft-page-break' ||
            'bookmark' ||
            'bookmark-start' ||
            'bookmark-end' ||
            'change' ||
            'change-start' ||
            'change-end' ||
            'annotation-end' ||
            'image':
          continue;
        default:
          // a, meta, sequence, date, title… : their text is visible.
          _inline(node, out, boxes, italic: italic, bold: bold);
      }
    }
  }

  void _table(XmlElement table) {
    final rows = <XmlElement>[];
    void collect(XmlElement el) {
      for (final c in el.childElements) {
        if (c.name.local == 'table-row') {
          rows.add(c);
        } else if (c.name.local == 'table-header-rows' ||
            c.name.local == 'table-rows' ||
            c.name.local == 'table-row-group') {
          collect(c);
        }
      }
    }

    collect(table);
    for (final row in rows) {
      RawBlock? joined;
      for (final cell in row.childElements) {
        if (cell.name.local != 'table-cell') continue;
        final saved = blocks.length;
        final savedBreak = _pendingBreak;
        _pendingBreak = false;
        blockContainer(cell);
        final cellBlocks = blocks.sublist(saved);
        blocks.removeRange(saved, blocks.length);
        _pendingBreak = savedBreak;
        RawBlock? cellBlock;
        for (final b in cellBlocks) {
          cellBlock = cellBlock == null ? b : cellBlock.join(b, ' ');
        }
        if (cellBlock == null) continue;
        joined = joined == null
            ? RawBlock(cellBlock.text, spans: cellBlock.spans)
            : joined.join(cellBlock, ' — ');
      }
      _emit(joined);
    }
  }
}
