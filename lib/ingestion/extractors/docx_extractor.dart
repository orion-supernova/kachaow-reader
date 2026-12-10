import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'block_builder.dart';
import 'extractor.dart';
import 'math/omml_to_text.dart';
import 'raw_block.dart';
import 'text_decoding.dart';
import 'txt_extractor.dart' show PlainTextStructurer, titleFromFileName;

/// Word documents: `.docx`, `.docm` (macro-enabled), `.dotx`/`.dotm`
/// (templates), in Transitional or Strict OOXML.
///
/// The prose lives in the main document part as `<w:p>` paragraphs of
/// `<w:r>` runs, but what a reader *sees* depends on a lot around them,
/// all resolved here rather than flattened away:
///
///  * **Styles** (`styles.xml`, following `w:basedOn` chains): heading
///    levels (outline level, "heading N"/"Title", localized names), quote
///    styles, centring, list numbering and run formatting inherited from
///    the paragraph or character style.
///  * **Numbering** (`numbering.xml`): list labels computed the way Word
///    does — counters per abstract list, restarts on `startOverride`,
///    multi-level templates like "%1.%2.".
///  * **Fields**: a field's *code* (`instrText`) is never text; the
///    *results* of TOC/INDEX/BIBLIOGRAPHY fields are generated
///    furniture and are skipped even when they span many paragraphs.
///  * **Invisible content**: tracked deletions, hidden text (`w:vanish`),
///    comments and footnote/endnote reference marks are excluded.
///  * **Layout tricks**: a drop cap (a framed paragraph holding the
///    initial) rejoins its word; a centred "* * *" becomes a scene break;
///    text boxes are read once (not again from the VML fallback) right
///    after their anchor paragraph; tables become one paragraph per row
///    (a one-column "layout" table is read as ordinary paragraphs).
class DocxExtractor implements Extractor {
  const DocxExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw ExtractionException(ImportIssueCode.docxOpenFailed, detail: '$e');
    }
    final package = _Package(archive);

    final docPath = package.mainDocumentPath();
    final docBytes = docPath == null ? null : package.bytes(docPath);
    if (docBytes == null) {
      throw const ExtractionException(ImportIssueCode.notDocx);
    }

    final XmlDocument document;
    try {
      document = XmlDocument.parse(decodeXmlBytes(docBytes));
    } on XmlException {
      throw const ExtractionException(ImportIssueCode.docxDamaged);
    }
    final root = document.rootElement;
    final ns = _Ns.fromRoot(root);

    final related = package.relatedParts(docPath!);
    final styles = _Styles.parse(
      package.xml(related['styles'] ?? 'word/styles.xml'),
    );
    final numbering = _Numbering.parse(
      package.xml(related['numbering'] ?? 'word/numbering.xml'),
    );

    final body = root.childElements
        .where((e) => e.name.local == 'body')
        .firstOrNull;
    final walker = _Walker(ns, styles, numbering);
    if (body != null) walker.blockContainer(body);
    // A Gutenberg text saved as Word keeps its licence wrapper.
    final blocks = PlainTextStructurer.stripGutenbergBlocks(walker.finish());

    if (blocks.isEmpty) {
      throw const ExtractionException(ImportIssueCode.noTextInDocument);
    }

    final core = _coreProperties(package.xml('docProps/core.xml'));
    final firstHeading = blocks
        .where((b) => b.kind == BlockKind.heading)
        .firstOrNull
        ?.text
        .replaceAll('\n', ' ');
    return ExtractionResult(
      blocks: blocks,
      title: core.title ?? firstHeading ?? titleFromFileName(fileName),
      author: core.author,
      language: core.language,
      description: core.description,
    );
  }

  /// `docProps/core.xml` (Dublin Core): title, creator, language. Word
  /// often leaves junk like "Microsoft Word - draft3.doc" as the title.
  static ({
    String? title,
    String? author,
    String? language,
    String? description,
  })
  _coreProperties(XmlDocument? core) {
    String? field(String local) {
      if (core == null) return null;
      final value = core.rootElement.childElements
          .where((e) => e.name.local == local)
          .firstOrNull
          ?.innerText
          .trim();
      return value == null || value.isEmpty ? null : value;
    }

    var title = field('title');
    if (title != null) {
      title = title.replaceFirst(RegExp(r'^Microsoft Word - '), '');
      if (RegExp(
        r'\.(docx?|rtf|dotx?)$',
        caseSensitive: false,
      ).hasMatch(title)) {
        title = null;
      }
    }
    return (
      title: title,
      author: field('creator'),
      language: field('language'),
      description: field('description'),
    );
  }
}

/// The zip package: part lookup (case-insensitive fallback, since some
/// generators disagree on case) and relationship resolution.
class _Package {
  _Package(Archive archive) {
    for (final f in archive.files) {
      if (!f.isFile) continue;
      _files[f.name] = f;
      _lower[f.name.toLowerCase()] = f;
    }
  }

  final Map<String, ArchiveFile> _files = {};
  final Map<String, ArchiveFile> _lower = {};

  Uint8List? bytes(String path) {
    final clean = path.startsWith('/') ? path.substring(1) : path;
    final file = _files[clean] ?? _lower[clean.toLowerCase()];
    if (file == null) return null;
    return file.content;
  }

  XmlDocument? xml(String path) {
    final data = bytes(path);
    if (data == null) return null;
    try {
      return XmlDocument.parse(decodeXmlBytes(data));
    } on XmlException {
      return null;
    }
  }

  /// The main document part, from the package relationships (it is not
  /// always `word/document.xml` — some generators write `document2.xml`).
  String? mainDocumentPath() {
    final rels = xml('_rels/.rels');
    if (rels != null) {
      for (final rel in rels.rootElement.childElements) {
        final type = rel.getAttribute('Type') ?? '';
        final target = rel.getAttribute('Target');
        if (target != null && type.endsWith('/officeDocument')) {
          final path = target.startsWith('/') ? target.substring(1) : target;
          if (bytes(path) != null) return path;
        }
      }
    }
    return bytes('word/document.xml') != null ? 'word/document.xml' : null;
  }

  /// Relationship targets of [partPath] by short type ("styles",
  /// "numbering"), resolved to package paths.
  Map<String, String> relatedParts(String partPath) {
    final slash = partPath.lastIndexOf('/');
    final dir = slash < 0 ? '' : partPath.substring(0, slash + 1);
    final name = partPath.substring(slash + 1);
    final rels = xml('${dir}_rels/$name.rels');
    if (rels == null) return const {};
    final out = <String, String>{};
    for (final rel in rels.rootElement.childElements) {
      final type = rel.getAttribute('Type') ?? '';
      final target = rel.getAttribute('Target');
      if (target == null || rel.getAttribute('TargetMode') == 'External') {
        continue;
      }
      final short = type.substring(type.lastIndexOf('/') + 1);
      out.putIfAbsent(
        short,
        () => target.startsWith('/') ? target.substring(1) : '$dir$target',
      );
    }
    return out;
  }
}

/// WordprocessingML namespace check by prefix, computed once from the
/// root's declarations, so both Transitional
/// (`schemas.openxmlformats.org`) and Strict (`purl.oclc.org`) documents
/// match without a namespace lookup per element.
class _Ns {
  _Ns(this.prefixes);

  static const _uris = {
    'http://schemas.openxmlformats.org/wordprocessingml/2006/main',
    'http://purl.oclc.org/ooxml/wordprocessingml/main',
  };

  factory _Ns.fromRoot(XmlElement root) {
    final prefixes = <String?>{'w'};
    for (final attr in root.attributes) {
      if (!_uris.contains(attr.value)) continue;
      if (attr.name.qualified == 'xmlns') {
        prefixes.add(null);
      } else if (attr.name.prefix == 'xmlns') {
        prefixes.add(attr.name.local);
      }
    }
    return _Ns(prefixes);
  }

  final Set<String?> prefixes;

  /// Is [e] the WordprocessingML element [local]?
  bool isW(XmlElement e, [String? local]) =>
      prefixes.contains(e.name.prefix) &&
      (local == null || e.name.local == local);

  XmlElement? child(XmlElement? e, String local) {
    if (e == null) return null;
    for (final c in e.childElements) {
      if (c.name.local == local && prefixes.contains(c.name.prefix)) return c;
    }
    return null;
  }

  /// A `w:`-attribute (or unprefixed, as some generators write it).
  String? attr(XmlElement? e, String local) {
    if (e == null) return null;
    for (final a in e.attributes) {
      if (a.name.local == local &&
          (a.name.prefix == null || prefixes.contains(a.name.prefix))) {
        return a.value;
      }
    }
    return null;
  }

  /// A run/paragraph toggle (`<w:b/>`): on unless `w:val` is 0/false/off.
  bool? toggle(XmlElement? props, String local) {
    final el = child(props, local);
    if (el == null) return null;
    final val = attr(el, 'val');
    return val != '0' && val != 'false' && val != 'off';
  }
}

/// Style properties read from one `<w:style>` or a direct `pPr`/`rPr`.
class _Props {
  int? outlineLevel;
  String? jc;
  int? indLeft;
  int? indRight;
  int? indHanging;
  String? numId;
  int? ilvl;
  bool? bold;
  bool? italic;
  bool? hidden;

  static int? _twips(String? v) =>
      v == null ? null : int.tryParse(v) ?? double.tryParse(v)?.round();

  void readParagraph(_Ns ns, XmlElement? pPr) {
    if (pPr == null) return;
    final outline = ns.attr(ns.child(pPr, 'outlineLvl'), 'val');
    if (outline != null) outlineLevel ??= int.tryParse(outline);
    jc ??= ns.attr(ns.child(pPr, 'jc'), 'val');
    final ind = ns.child(pPr, 'ind');
    if (ind != null) {
      indLeft ??= _twips(ns.attr(ind, 'left') ?? ns.attr(ind, 'start'));
      indRight ??= _twips(ns.attr(ind, 'right') ?? ns.attr(ind, 'end'));
      indHanging ??= _twips(ns.attr(ind, 'hanging'));
    }
    final numPr = ns.child(pPr, 'numPr');
    if (numPr != null) {
      numId ??= ns.attr(ns.child(numPr, 'numId'), 'val');
      final lvl = ns.attr(ns.child(numPr, 'ilvl'), 'val');
      if (lvl != null) ilvl ??= int.tryParse(lvl);
    }
  }

  void readRun(_Ns ns, XmlElement? rPr) {
    if (rPr == null) return;
    bold ??= ns.toggle(rPr, 'b');
    italic ??= ns.toggle(rPr, 'i');
    hidden ??= ns.toggle(rPr, 'vanish') ?? ns.toggle(rPr, 'webHidden');
  }

  /// Fills unset fields from [other] (an ancestor style).
  void inherit(_Props other) {
    outlineLevel ??= other.outlineLevel;
    jc ??= other.jc;
    indLeft ??= other.indLeft;
    indRight ??= other.indRight;
    indHanging ??= other.indHanging;
    numId ??= other.numId;
    ilvl ??= other.ilvl;
    bold ??= other.bold;
    italic ??= other.italic;
    hidden ??= other.hidden;
  }
}

class _Style {
  _Style(this.id, this.type, this.name, this.basedOn, this.props);

  final String id;
  final String type;
  final String name;
  final String? basedOn;
  final _Props props;
}

/// A style with its `basedOn` chain resolved.
class _ResolvedStyle {
  _ResolvedStyle(this.props, this.names);

  final _Props props;

  /// Lowercased names, the style's own first, then its ancestors'.
  final List<String> names;
}

class _Styles {
  _Styles(this._styles, this._defaultParagraph, this._ns);

  final Map<String, _Style> _styles;
  final String? _defaultParagraph;
  final _Ns _ns;
  final Map<String, _ResolvedStyle> _resolved = {};

  static _Styles parse(XmlDocument? doc) {
    if (doc == null) return _Styles(const {}, null, _Ns({'w'}));
    final ns = _Ns.fromRoot(doc.rootElement);
    final styles = <String, _Style>{};
    String? defaultParagraph;
    for (final el in doc.rootElement.childElements) {
      if (!ns.isW(el, 'style')) continue;
      final id = ns.attr(el, 'styleId');
      if (id == null) continue;
      final type = ns.attr(el, 'type') ?? 'paragraph';
      final props = _Props()
        ..readParagraph(ns, ns.child(el, 'pPr'))
        ..readRun(ns, ns.child(el, 'rPr'));
      styles[id] = _Style(
        id,
        type,
        (ns.attr(ns.child(el, 'name'), 'val') ?? id).trim().toLowerCase(),
        ns.attr(ns.child(el, 'basedOn'), 'val'),
        props,
      );
      final isDefault = ns.attr(el, 'default');
      if (type == 'paragraph' && (isDefault == '1' || isDefault == 'true')) {
        defaultParagraph = id;
      }
    }
    return _Styles(styles, defaultParagraph, ns);
  }

  _Ns get ns => _ns;

  /// The paragraph style [id] (or the default paragraph style).
  _ResolvedStyle paragraph(String? id) =>
      resolve(id ?? _defaultParagraph) ?? _ResolvedStyle(_Props(), const []);

  _ResolvedStyle? resolve(String? id) {
    if (id == null) return null;
    final cached = _resolved[id];
    if (cached != null) return cached;
    final props = _Props();
    final names = <String>[];
    final seen = <String>{};
    String? current = id;
    while (current != null && seen.add(current) && seen.length < 32) {
      final style = _styles[current];
      if (style == null) {
        // A style id with no definition (missing styles.xml): the id
        // itself is the best name we have ("Heading1", "Quote").
        names.add(current.toLowerCase());
        break;
      }
      props.inherit(style.props);
      names.add(style.name);
      current = style.basedOn;
    }
    return _resolved[id] = _ResolvedStyle(props, names);
  }
}

/// One list level of an abstract numbering definition.
class _Level {
  _Level(this.start, this.format, this.text, this.suffix, this.legal);

  final int start;
  final String format;
  final String text;
  final String suffix;
  final bool legal;
}

class _Numbering {
  _Numbering(this._abstracts, this._nums);

  final Map<String, Map<int, _Level>> _abstracts;

  /// numId → (abstractNumId, startOverride per level, level overrides).
  final Map<String, (String, Map<int, int>, Map<int, _Level>)> _nums;

  /// Live counters per abstract list (Word continues numbering across
  /// `w:num` instances of one abstract list unless one restarts it).
  final Map<String, List<int?>> _counters = {};
  final Set<String> _restarted = {};

  static _Numbering parse(XmlDocument? doc) {
    if (doc == null) return _Numbering(const {}, const {});
    final ns = _Ns.fromRoot(doc.rootElement);

    Map<int, _Level> levels(XmlElement parent) {
      final out = <int, _Level>{};
      for (final lvl in parent.childElements) {
        if (!ns.isW(lvl, 'lvl')) continue;
        final ilvl = int.tryParse(ns.attr(lvl, 'ilvl') ?? '') ?? 0;
        out[ilvl] = _Level(
          int.tryParse(ns.attr(ns.child(lvl, 'start'), 'val') ?? '') ?? 1,
          ns.attr(ns.child(lvl, 'numFmt'), 'val') ?? 'decimal',
          ns.attr(ns.child(lvl, 'lvlText'), 'val') ?? '',
          ns.attr(ns.child(lvl, 'suff'), 'val') ?? 'tab',
          ns.toggle(lvl, 'isLgl') ?? false,
        );
      }
      return out;
    }

    final abstracts = <String, Map<int, _Level>>{};
    final nums = <String, (String, Map<int, int>, Map<int, _Level>)>{};
    for (final el in doc.rootElement.childElements) {
      if (ns.isW(el, 'abstractNum')) {
        final id = ns.attr(el, 'abstractNumId');
        if (id != null) abstracts[id] = levels(el);
      } else if (ns.isW(el, 'num')) {
        final id = ns.attr(el, 'numId');
        final abstractId = ns.attr(ns.child(el, 'abstractNumId'), 'val');
        if (id == null || abstractId == null) continue;
        final starts = <int, int>{};
        final overrides = <int, _Level>{};
        for (final o in el.childElements) {
          if (!ns.isW(o, 'lvlOverride')) continue;
          final ilvl = int.tryParse(ns.attr(o, 'ilvl') ?? '') ?? 0;
          final start = ns.attr(ns.child(o, 'startOverride'), 'val');
          if (start != null) starts[ilvl] = int.tryParse(start) ?? 1;
          overrides.addAll(levels(o));
        }
        nums[id] = (abstractId, starts, overrides);
      }
    }
    return _Numbering(abstracts, nums);
  }

  /// The label for the next paragraph of list [numId] at level [ilvl],
  /// advancing the counters ("" for bullets → "• ", unknown lists → "• ").
  String label(String numId, int ilvl) {
    final num = _nums[numId];
    if (num == null) return '• ';
    final (abstractId, starts, overrides) = num;
    final abstract = _abstracts[abstractId] ?? const <int, _Level>{};
    _Level? levelOf(int i) => overrides[i] ?? abstract[i];

    final counters = _counters.putIfAbsent(
      abstractId,
      () => List<int?>.filled(9, null),
    );
    if (starts.isNotEmpty && _restarted.add(numId)) {
      // "Restart numbering": this list instance starts its levels afresh.
      for (final entry in starts.entries) {
        if (entry.key < 9) counters[entry.key] = entry.value - 1;
      }
    }
    final level = ilvl.clamp(0, 8);
    final def = levelOf(level);
    final start = starts[level] ?? def?.start ?? 1;
    counters[level] = counters[level] == null ? start : counters[level]! + 1;
    for (var i = level + 1; i < 9; i++) {
      counters[i] = null;
    }

    if (def == null) return '• ';
    if (def.format == 'bullet') return '• ';
    final text = def.text.replaceAllMapped(RegExp(r'%([1-9])'), (m) {
      final i = int.parse(m.group(1)!) - 1;
      final l = levelOf(i);
      final value = counters[i] ?? l?.start ?? 1;
      final format = def.legal ? 'decimal' : (l?.format ?? 'decimal');
      if (format == 'none') return '';
      return formatListNumber(value, format);
    });
    if (text.trim().isEmpty) return '';
    return def.suffix == 'nothing' ? text : '$text ';
  }
}

/// An open complex field (`fldChar begin … separate … end`).
class _Field {
  _Field(this.parentSkips);

  final bool parentSkips;
  final StringBuffer instruction = StringBuffer();
  bool inCode = true;
  bool skipResult = false;
}

/// Paragraph content being collected.
class _Para {
  BlockBuilder text = BlockBuilder();
  final List<XmlElement> textBoxes = [];

  /// Pieces already split off by a display equation (`m:oMathPara`):
  /// (builder, isDisplayMath), in order. [text] is the piece after them.
  final List<(BlockBuilder, bool)> pieces = [];
}

class _Walker {
  _Walker(this.ns, this.styles, this.numbering);

  final _Ns ns;
  final _Styles styles;
  final _Numbering numbering;

  List<RawBlock> _out = [];
  final List<_Field> _fields = [];
  (String, List<StyleSpan>)? _dropCap;
  bool _pendingBreak = false;

  /// Field result types that are generated furniture, not prose.
  static const _skippedFields = {
    'TOC',
    'INDEX',
    'BIBLIOGRAPHY',
    'TOA',
    'PAGE',
    'NUMPAGES',
    'SECTIONPAGES',
  };

  static final RegExp _headingName = RegExp(
    r'^(?:heading|überschrift|başlık|titre|título|titolo|kop|заголовок|'
    r'nagłówek|rubrik|overskrift|otsikko|nadpis|címsor|cabeçalho|'
    r'encabezado)\s*([1-9])$',
  );
  static final RegExp _titleName = RegExp(
    r'^(?:title|titel|titre|título|titolo|konu başlığı|tytuł|название|'
    r'otsikko|tittel|názov|název|cím)$',
  );
  static final RegExp _subtitleName = RegExp(
    r'^(?:subtitle|untertitel|sous-titre|subtítulo|sottotitolo|alt konu '
    r'başlığı|podtytuł|подзаголовок)$',
  );
  static final RegExp _quoteName = RegExp(
    r'^(?:quote|intense quote|block text|quotation|quotations|block quote|'
    r'blockquote|epigraph|zitat|intensives zitat|alıntı|keskin alıntı|'
    r'citation|citation intense|cita|cita destacada|citazione|цитата|'
    r'cytat|idézet|citát)$',
  );
  static final RegExp _tocName = RegExp(
    r'^(?:toc\s*\d*|toc heading|table of figures|index\s*\d*|'
    r'index heading|verzeichnis\s*\d*|inhaltsverzeichnisüberschrift|'
    r'içindekiler\s*\d*|tm\s*\d+|oglavlenie)$',
  );

  bool get _skipping =>
      _fields.isNotEmpty &&
      (_fields.last.parentSkips ||
          _fields.last.inCode ||
          _fields.last.skipResult);

  List<RawBlock> finish() {
    final cap = _dropCap;
    if (cap != null) _out.add(RawBlock(cap.$1, spans: cap.$2));
    _dropCap = null;
    return _out;
  }

  void _emit(RawBlock block) {
    final cap = _dropCap;
    if (cap != null) {
      block = prependText(block, cap.$1, cap.$2);
      _dropCap = null;
    }
    if (_pendingBreak) {
      if (block.kind != BlockKind.heading) {
        block = block.withStructure(breakBefore: true);
      }
      _pendingBreak = false;
    }
    _out.add(block);
  }

  /// Body, cell, text box, content control: block-level children.
  void blockContainer(XmlElement el) {
    for (final child in el.childElements) {
      if (!ns.isW(child)) {
        if (child.name.local == 'AlternateContent') {
          final choice = _choice(child);
          if (choice != null) blockContainer(choice);
        } else if (child.name.local == 'oMathPara' ||
            child.name.local == 'oMath') {
          // Math straight in the body (not inside a w:p): its own block.
          final b = _mathBlock(child);
          if (b != null) _emit(b);
        }
        continue;
      }
      switch (child.name.local) {
        case 'p':
          _paragraph(child);
        case 'tbl':
          _table(child);
        case 'sdt':
          if (_isGeneratedSdt(child)) continue;
          final content = ns.child(child, 'sdtContent');
          if (content != null) blockContainer(content);
        case 'customXml' || 'ins' || 'moveTo' || 'smartTag':
          blockContainer(child);
      }
    }
  }

  /// A content control holding a generated table of contents or
  /// bibliography (Word's "Table of Contents" building block).
  bool _isGeneratedSdt(XmlElement sdt) {
    final sdtPr = ns.child(sdt, 'sdtPr');
    final gallery = ns.attr(
      ns.child(ns.child(sdtPr, 'docPartObj'), 'docPartGallery'),
      'val',
    );
    return gallery != null &&
        (gallery.toLowerCase().contains('table of contents') ||
            gallery.toLowerCase().contains('bibliograph'));
  }

  /// The `mc:Choice` branch of markup-compatibility content (the modern
  /// shape; `mc:Fallback` is a legacy duplicate).
  XmlElement? _choice(XmlElement alternate) => alternate.childElements
      .where((e) => e.name.local == 'Choice')
      .firstOrNull;

  void _paragraph(XmlElement p) {
    final pPr = ns.child(p, 'pPr');
    final styleId = ns.attr(ns.child(pPr, 'pStyle'), 'val');
    final style = styles.paragraph(styleId);
    final direct = _Props()..readParagraph(ns, pPr);
    final props = _Props()
      ..inherit(direct)
      ..inherit(style.props);

    final para = _Para();
    _inline(p, para, style);
    if (para.pieces.isNotEmpty) {
      _splitParagraph(para, props, style);
      return;
    }

    final isToc =
        style.names.isNotEmpty && _tocName.hasMatch(style.names.first);
    final frame = ns.child(pPr, 'framePr');
    final dropCap = ns.attr(frame, 'dropCap');

    if (!isToc) {
      if (dropCap == 'drop' || dropCap == 'margin') {
        final cap = para.text.normalized();
        if (cap != null) _dropCap = cap;
      } else {
        _finishParagraph(para, props, style);
      }
    }
    for (final box in para.textBoxes) {
      blockContainer(box);
    }
  }

  /// A paragraph with display equations: the text around each equation
  /// and each equation become blocks of their own, in order. The list
  /// label (and heading style) belong to the first text piece.
  void _splitParagraph(_Para para, _Props props, _ResolvedStyle style) {
    if (!para.text.isEmpty) para.pieces.add((para.text, false));
    var first = true;
    for (final (builder, display) in para.pieces) {
      final piece = _Para()..text = builder;
      if (display) {
        final block = builder.build(kind: BlockKind.paragraph);
        if (block != null) _emit(block);
        continue;
      }
      if (first) {
        _finishParagraph(piece, props, style);
        first = false;
      } else {
        final rest = _Props()..inherit(props);
        rest.numId = null;
        _finishParagraph(piece, rest, style);
      }
    }
    for (final box in para.textBoxes) {
      blockContainer(box);
    }
  }

  /// A display equation as its own block (rows of an equation array on
  /// their own lines).
  RawBlock? _mathBlock(XmlElement math) {
    final b = BlockBuilder();
    _writeMath(b, ommlToText(math, display: true));
    return b.build(kind: BlockKind.paragraph);
  }

  static void _writeMath(BlockBuilder b, String text) {
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) b.lineBreak();
      b.write(lines[i]);
    }
  }

  void _finishParagraph(_Para para, _Props props, _ResolvedStyle style) {
    final normalized = para.text.normalized();
    if (normalized == null) return;
    if (sceneBreakOrnament.hasMatch(normalized.$1)) {
      if (_out.isNotEmpty) _pendingBreak = true;
      return;
    }

    int? level;
    final outline = props.outlineLevel;
    if (outline != null && outline >= 0 && outline < 9) {
      level = (outline + 1).clamp(1, 6);
    } else if (outline == null) {
      for (final name in style.names) {
        final m = _headingName.firstMatch(name);
        if (m != null) {
          level = int.parse(m.group(1)!).clamp(1, 6);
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

    var prefix = '';
    final numId = props.numId;
    final listed = numId != null && numId != '0';
    if (listed) prefix = numbering.label(numId, props.ilvl ?? 0);

    final centered = props.jc == 'center';
    final quote =
        level == null &&
        !centered &&
        !listed &&
        (style.names.any(_quoteName.hasMatch) || _indentedLikeQuote(props));

    final block = para.text.build(
      kind: level != null ? BlockKind.heading : BlockKind.paragraph,
      level: level,
      quote: quote,
      centered: centered,
      prefix: prefix,
    );
    if (block != null) _emit(block);
  }

  /// Indented from both margins (≥ 1 cm each), or deeply from the left
  /// (≥ 1 inch) without a hanging indent: a block quotation's layout.
  bool _indentedLikeQuote(_Props props) {
    final left = props.indLeft ?? 0;
    final right = props.indRight ?? 0;
    if ((props.indHanging ?? 0) > 0) return false;
    return (left >= 567 && right >= 567) || left >= 1440;
  }

  void _table(XmlElement tbl) {
    final rows = <XmlElement>[];
    void collectRows(XmlElement el) {
      for (final c in el.childElements) {
        if (!ns.isW(c)) continue;
        if (c.name.local == 'tr') {
          rows.add(c);
        } else if (c.name.local == 'sdt' || c.name.local == 'customXml') {
          collectRows(ns.child(c, 'sdtContent') ?? c);
        }
      }
    }

    collectRows(tbl);
    List<XmlElement> cellsOf(XmlElement row) {
      final cells = <XmlElement>[];
      void collect(XmlElement el) {
        for (final c in el.childElements) {
          if (!ns.isW(c)) continue;
          if (c.name.local == 'tc') {
            cells.add(c);
          } else if (c.name.local == 'sdt' || c.name.local == 'customXml') {
            collect(ns.child(c, 'sdtContent') ?? c);
          }
        }
      }

      collect(row);
      return cells;
    }

    // A one-column table is page layout (a framed passage, a whole book
    // pasted into a cell), not data: read its cells as the flow.
    final grid = rows.map((r) => cellsOf(r)).toList();
    if (grid.every((cells) => cells.length <= 1)) {
      for (final cells in grid) {
        for (final cell in cells) {
          blockContainer(cell);
        }
      }
      return;
    }

    for (final cells in grid) {
      RawBlock? row;
      for (final cell in cells) {
        final saved = _out;
        final savedBreak = _pendingBreak;
        _out = [];
        _pendingBreak = false;
        blockContainer(cell);
        final cellBlocks = _out;
        _out = saved;
        _pendingBreak = savedBreak;
        RawBlock? cellBlock;
        for (final b in cellBlocks) {
          cellBlock = cellBlock == null ? b : cellBlock.join(b, ' ');
        }
        if (cellBlock == null) continue;
        row = row == null
            ? RawBlock(cellBlock.text, spans: cellBlock.spans)
            : row.join(cellBlock, ' — ');
      }
      if (row != null) _emit(row);
    }
  }

  /// Runs and their containers inside a paragraph.
  void _inline(XmlElement el, _Para para, _ResolvedStyle paraStyle) {
    for (final child in el.childElements) {
      if (!ns.isW(child)) {
        switch (child.name.local) {
          case 'AlternateContent':
            final choice = _choice(child);
            if (choice != null) _inline(choice, para, paraStyle);
          case 'oMathPara':
            // A display equation: a paragraph of its own.
            if (_skipping) continue;
            final math = BlockBuilder();
            _writeMath(math, ommlToText(child, display: true));
            if (math.isEmpty) continue;
            if (!para.text.isEmpty) para.pieces.add((para.text, false));
            para.pieces.add((math, true));
            para.text = BlockBuilder();
          case 'oMath':
            // Inline math reads within the sentence.
            if (_skipping) continue;
            para.text.write(ommlToText(child));
        }
        continue;
      }
      switch (child.name.local) {
        case 'r':
          _run(child, para, paraStyle);
        case 'hyperlink' ||
            'smartTag' ||
            'ins' ||
            'moveTo' ||
            'customXml' ||
            'bdo' ||
            'dir' ||
            'sdtContent':
          _inline(child, para, paraStyle);
        case 'sdt':
          final content = ns.child(child, 'sdtContent');
          if (content != null) _inline(content, para, paraStyle);
        case 'fldSimple':
          final instr = (ns.attr(child, 'instr') ?? '').trim();
          if (!_skippedFields.contains(_fieldType(instr))) {
            _inline(child, para, paraStyle);
          }
        // del, moveFrom: tracked removals. pPr, bookmarks, proofErr,
        // comment ranges: not content.
      }
    }
  }

  static String _fieldType(String instruction) {
    final trimmed = instruction.trimLeft();
    final end = trimmed.indexOf(RegExp(r'\s'));
    return (end < 0 ? trimmed : trimmed.substring(0, end)).toUpperCase();
  }

  void _run(XmlElement r, _Para para, _ResolvedStyle paraStyle) {
    final rPr = ns.child(r, 'rPr');
    final props = _Props()..readRun(ns, rPr);
    final charStyle = styles.resolve(ns.attr(ns.child(rPr, 'rStyle'), 'val'));
    if (charStyle != null) props.inherit(charStyle.props);
    props.inherit(paraStyle.props);
    final hidden = props.hidden ?? false;
    final bold = props.bold ?? false;
    final italic = props.italic ?? false;
    var skipCustomMark = false;

    void write(String s) {
      if (hidden || _skipping) return;
      if (s == '\n') {
        para.text.lineBreak();
      } else {
        para.text.write(s, italic: italic, bold: bold);
      }
    }

    for (final child in r.childElements) {
      if (!ns.isW(child)) {
        if (child.name.local == 'AlternateContent') {
          final choice = _choice(child);
          if (choice != null) _collectTextBoxes(choice, para.textBoxes);
        }
        continue;
      }
      switch (child.name.local) {
        case 't':
          if (skipCustomMark) {
            skipCustomMark = false;
            break;
          }
          write(child.innerText);
        case 'tab' || 'ptab':
          write(' ');
        case 'br':
          final type = ns.attr(child, 'type');
          write(type == 'page' || type == 'column' ? ' ' : '\n');
        case 'cr':
          write('\n');
        case 'noBreakHyphen':
          write('-');
        case 'sym':
          write(_symbol(ns.attr(child, 'font'), ns.attr(child, 'char')));
        case 'fldChar':
          _fieldChar(ns.attr(child, 'fldCharType'));
        case 'instrText':
          if (_fields.isNotEmpty && _fields.last.inCode) {
            _fields.last.instruction.write(child.innerText);
          }
        case 'drawing' || 'pict' || 'object':
          _collectTextBoxes(child, para.textBoxes);
        case 'ruby':
          final base = ns.child(child, 'rubyBase');
          if (base != null) _inline(base, para, paraStyle);
        case 'footnoteReference' || 'endnoteReference':
          // A custom mark ("*") follows as text: part of the reference.
          final custom = ns.attr(child, 'customMarkFollows');
          skipCustomMark = custom == '1' || custom == 'true';
        // softHyphen, delText, commentReference, annotationRef,
        // lastRenderedPageBreak: not visible text.
      }
    }
  }

  void _fieldChar(String? type) {
    switch (type) {
      case 'begin':
        _fields.add(_Field(_skipping));
      case 'separate':
        if (_fields.isEmpty) return;
        final field = _fields.last;
        field.inCode = false;
        field.skipResult = _skippedFields.contains(
          _fieldType(field.instruction.toString()),
        );
      case 'end':
        if (_fields.isNotEmpty) _fields.removeLast();
    }
  }

  /// Outermost `w:txbxContent` elements under [el], skipping VML fallbacks.
  void _collectTextBoxes(XmlElement el, List<XmlElement> out) {
    for (final child in el.childElements) {
      final local = child.name.local;
      if (local == 'Fallback') continue;
      if (local == 'txbxContent') {
        out.add(child);
      } else if (local == 'AlternateContent') {
        final choice = _choice(child);
        if (choice != null) _collectTextBoxes(choice, out);
      } else {
        _collectTextBoxes(child, out);
      }
    }
  }

  /// `w:sym` characters: Symbol/Wingdings code points live in the private
  /// use area (F0xx). Common glyphs map to their Unicode equivalents;
  /// unknown dingbats are dropped rather than shown as tofu.
  static String _symbol(String? font, String? hex) {
    final code = int.tryParse(hex ?? '', radix: 16);
    if (code == null) return '';
    final c = code >= 0xF000 ? code - 0xF000 : code;
    final f = (font ?? '').toLowerCase();
    if (f.contains('wingdings') || f.contains('webdings')) {
      return _wingdings[c] ?? '';
    }
    if (f.contains('symbol')) {
      final mapped = _symbolFont[c];
      if (mapped != null) return mapped;
      if (c >= 0x41 && c <= 0x5A) {
        return String.fromCharCode(_greekUpper[c - 0x41]);
      }
      if (c >= 0x61 && c <= 0x7A) {
        return String.fromCharCode(_greekLower[c - 0x61]);
      }
      return c < 0x80 ? String.fromCharCode(c) : '';
    }
    return code >= 0xF000 ? '' : String.fromCharCode(code);
  }

  static const Map<int, String> _symbolFont = {
    0x2D: '−', 0xB7: '•', 0xD2: '®', 0xD3: '©', 0xD4: '™', 0xE2: '®', //
    0xE3: '©', 0xE4: '™', 0xAE: '→', 0xAC: '←', 0xAD: '↑', 0xAF: '↓', //
    0xB0: '°', 0xB1: '±', 0xB4: '×', 0xB8: '÷', 0xA5: '∞', 0xB9: '≠', //
    0xA3: '≤', 0xB3: '≥', 0xD6: '√', 0xE5: '∑', 0xF2: '∫', 0xBC: '…', //
    0xBE: '—', 0xA7: '♣', 0xA8: '♦', 0xA9: '♥', 0xAA: '♠', 0xB6: '∂', //
    0xA2: '′', 0xB2: '″', 0xC6: '∅', 0xCE: '∈', 0xDE: '⇒', 0xDB: '⇔', //
  };

  static const Map<int, String> _wingdings = {
    0x9F: '•', 0xA7: '▪', 0x6C: '●', 0x6E: '■', 0x71: '❑', 0x76: '❖', //
    0xA8: '◻', 0xD8: '➢', 0xE0: '→', 0xE8: '➔', 0xFC: '✓', 0xFB: '✗', //
    0xFE: '☑', 0x77: '◆', 0x75: '◆', 0x4A: '☺', 0x22: '✂', 0x28: '☎', //
  };

  static const List<int> _greekUpper = [
    0x391, 0x392, 0x3A7, 0x394, 0x395, 0x3A6, 0x393, 0x397, 0x399, 0x3D1, //
    0x39A, 0x39B, 0x39C, 0x39D, 0x39F, 0x3A0, 0x398, 0x3A1, 0x3A3, 0x3A4, //
    0x3A5, 0x3C2, 0x3A9, 0x39E, 0x3A8, 0x396, //
  ];
  static const List<int> _greekLower = [
    0x3B1, 0x3B2, 0x3C7, 0x3B4, 0x3B5, 0x3C6, 0x3B3, 0x3B7, 0x3B9, 0x3D5, //
    0x3BA, 0x3BB, 0x3BC, 0x3BD, 0x3BF, 0x3C0, 0x3B8, 0x3C1, 0x3C3, 0x3C4, //
    0x3C5, 0x3D6, 0x3C9, 0x3BE, 0x3C8, 0x3B6, //
  ];
}

/// A character in a symbol font (Symbol, Wingdings, Webdings) as Unicode,
/// or '' for an unmappable dingbat. Shared with the RTF reader, where the
/// same fonts appear as `\f` + `\'hh`.
String symbolFontChar(String? font, int code) =>
    _Walker._symbol(font, code.toRadixString(16));
