import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import 'block_builder.dart';
import 'extractor.dart';
import 'raw_block.dart';
import 'text_decoding.dart';
import 'txt_extractor.dart' show titleFromFileName;

/// FictionBook 2 (`.fb2`, zipped as `.fb2.zip` / `.fbz`) — the standard
/// e-book format of the Russian-speaking internet, and common across
/// Eastern Europe.
///
/// FB2 is semantic XML, so structure maps directly: nested `<section>`s
/// give heading levels, `<title>` lines join with line breaks, an
/// `<epigraph>` is a centred quotation, `<poem>/<stanza>/<v>` are verse
/// paragraphs whose lines keep their breaks, `<cite>` is a quotation,
/// `<empty-line/>` and a "* * *" `<subtitle>` are scene breaks, and
/// `<emphasis>`/`<strong>` are style spans.
///
/// Footnotes live in a separate `<body name="notes">`; it is excluded,
/// and the in-text links pointing into it are dropped from the flow.
/// Encoding comes from the XML declaration (very often `windows-1251`).
class Fb2Extractor implements Extractor {
  const Fb2Extractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final xmlBytes = _unzipIfNeeded(bytes);
    final document = _parse(decodeXmlBytes(xmlBytes));
    final root = document.rootElement;
    if (root.name.local != 'FictionBook') {
      throw const ExtractionException(
        'This file is not a FictionBook (FB2) document.',
      );
    }

    final notesBodies = <XmlElement>[];
    final mainBodies = <XmlElement>[];
    for (final body in _children(root, 'body')) {
      final name = (body.getAttribute('name') ?? '').toLowerCase();
      if (name.contains('note') || name.contains('comment')) {
        notesBodies.add(body);
      } else {
        mainBodies.add(body);
      }
    }
    final noteIds = <String>{
      for (final body in notesBodies)
        for (final el in body.descendantElements) ?el.getAttribute('id'),
    };

    final walker = _Fb2Walker(noteIds);
    for (final body in mainBodies) {
      walker.body(body);
    }
    if (walker.blocks.isEmpty) {
      throw const ExtractionException(
        'No readable text was found in this FB2 book.',
      );
    }

    final meta = _metadata(root);
    return ExtractionResult(
      blocks: walker.blocks,
      title: meta.title ?? titleFromFileName(fileName),
      author: meta.author,
      language: meta.language,
      publisher: meta.publisher,
      description: meta.description,
      coverBytes: meta.cover,
    );
  }

  /// `.fb2.zip` / `.fbz`: the first `.fb2` (or FictionBook XML) entry.
  static Uint8List _unzipIfNeeded(Uint8List bytes) {
    if (bytes.length < 4 || bytes[0] != 0x50 || bytes[1] != 0x4B) {
      return bytes;
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes, verify: false);
    } catch (e) {
      throw ExtractionException('This archive could not be opened. ($e)');
    }
    final files = archive.files.where((f) => f.isFile).toList();
    final entry =
        files.where((f) => f.name.toLowerCase().endsWith('.fb2')).firstOrNull ??
        files.where((f) {
          final head = f.content.length > 400
              ? f.content.sublist(0, 400)
              : f.content;
          return latin1
              .decode(head, allowInvalid: true)
              .contains('FictionBook');
        }).firstOrNull;
    if (entry == null) {
      throw const ExtractionException(
        'This archive does not contain a FictionBook (FB2) book.',
      );
    }
    return entry.content;
  }

  /// Parses, recovering from the most common FB2 damage: bare `&` and
  /// HTML entities (`&nbsp;`, `&mdash;`) that are not XML.
  static XmlDocument _parse(String source) {
    const html = XmlDefaultEntityMapping.html5();
    try {
      return XmlDocument.parse(source, entityMapping: html);
    } on XmlException {
      final repaired = source.replaceAll(
        RegExp(r'&(?!#\d+;|#[xX][0-9a-fA-F]+;|[A-Za-z][A-Za-z0-9]*;)'),
        '&amp;',
      );
      try {
        return XmlDocument.parse(repaired, entityMapping: html);
      } on XmlException catch (e) {
        throw ExtractionException(
          'This FB2 book is damaged and could not be read. (${e.message})',
        );
      }
    }
  }

  static Iterable<XmlElement> _children(XmlElement? el, String local) =>
      el == null
      ? const []
      : el.childElements.where((e) => e.name.local == local);

  static XmlElement? _child(XmlElement? el, String local) =>
      _children(el, local).firstOrNull;

  static String? _text(XmlElement? el) {
    final t = el?.innerText.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t == null || t.isEmpty ? null : t;
  }

  static ({
    String? title,
    String? author,
    String? language,
    String? publisher,
    String? description,
    Uint8List? cover,
  })
  _metadata(XmlElement root) {
    final description = _child(root, 'description');
    final info = _child(description, 'title-info');
    final authors = <String>[];
    for (final a in _children(info, 'author')) {
      final name = [
        _text(_child(a, 'first-name')),
        _text(_child(a, 'middle-name')),
        _text(_child(a, 'last-name')),
      ].whereType<String>().join(' ');
      final display = name.isNotEmpty ? name : _text(_child(a, 'nickname'));
      if (display != null) authors.add(display);
    }

    Uint8List? cover;
    final image = _child(_child(info, 'coverpage'), 'image');
    final href = image?.attributes
        .where((a) => a.name.local == 'href')
        .firstOrNull
        ?.value;
    if (href != null && href.startsWith('#')) {
      final binary = _children(
        root,
        'binary',
      ).where((b) => b.getAttribute('id') == href.substring(1)).firstOrNull;
      if (binary != null) {
        try {
          cover = base64.decode(binary.innerText.replaceAll(RegExp(r'\s'), ''));
        } on FormatException {
          cover = null;
        }
      }
    }

    return (
      title: _text(_child(info, 'book-title')),
      author: authors.isEmpty ? null : authors.join(', '),
      language: _text(_child(info, 'lang')),
      publisher: _text(
        _child(_child(description, 'publish-info'), 'publisher'),
      ),
      description: _text(_child(info, 'annotation')),
      cover: cover,
    );
  }
}

/// Inherited presentation for nested FB2 blocks.
class _Style {
  const _Style({this.quote = false, this.centered = false});

  final bool quote;
  final bool centered;
}

class _Fb2Walker {
  _Fb2Walker(this.noteIds);

  final Set<String> noteIds;
  final List<RawBlock> blocks = [];
  bool _pendingBreak = false;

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

  void _break() {
    if (blocks.isNotEmpty) _pendingBreak = true;
  }

  void body(XmlElement body) {
    for (final child in body.childElements) {
      switch (child.name.local) {
        case 'title':
          _title(child, 1);
        case 'epigraph':
          _epigraph(child);
        case 'section':
          _section(child, 1);
        default:
          _block(child, 1, const _Style());
      }
    }
  }

  void _section(XmlElement section, int depth) {
    for (final child in section.childElements) {
      switch (child.name.local) {
        case 'title':
          _title(child, depth);
        case 'section':
          _section(child, depth + 1);
        case 'epigraph':
          _epigraph(child);
        case 'annotation':
          _container(child, depth, const _Style(quote: true));
        default:
          _block(child, depth, const _Style());
      }
    }
  }

  /// Block-level content shared by sections, cites, epigraphs and
  /// annotations.
  void _block(XmlElement el, int depth, _Style style) {
    switch (el.name.local) {
      case 'p':
        _emit(
          _inlineBlock(
            el,
          )?.withStructure(quote: style.quote, centered: style.centered),
        );
      case 'empty-line':
        _break();
      case 'subtitle':
        final block = _inlineBlock(el);
        if (block == null) return;
        if (sceneBreakOrnament.hasMatch(block.text)) {
          _break();
        } else {
          _emit(
            block.withStructure(
              kind: BlockKind.heading,
              level: (depth + 1).clamp(1, 6),
              quote: style.quote,
            ),
          );
        }
      case 'poem':
        _poem(el, depth, style);
      case 'cite':
        _container(el, depth, _Style(quote: true, centered: style.centered));
      case 'epigraph':
        _epigraph(el);
      case 'text-author':
        _emit(
          _inlineBlock(
            el,
          )?.withStructure(quote: style.quote, centered: style.centered),
        );
      case 'table':
        _table(el, style);
      case 'section':
        _section(el, depth + 1);
      // image, binary: not text.
    }
  }

  void _container(XmlElement el, int depth, _Style style) {
    for (final child in el.childElements) {
      _block(child, depth, style);
    }
  }

  void _epigraph(XmlElement el) =>
      _container(el, 6, const _Style(quote: true, centered: true));

  /// A heading: each `<p>` of the title is one line.
  void _title(XmlElement title, int depth) {
    final builder = BlockBuilder();
    for (final child in title.childElements) {
      if (child.name.local != 'p') continue;
      if (!builder.isEmpty) builder.lineBreak();
      _inline(child, builder);
    }
    final block = builder.build(
      kind: BlockKind.heading,
      level: depth.clamp(1, 6),
    );
    if (block != null && sceneBreakOrnament.hasMatch(block.text)) {
      _break();
      return;
    }
    _emit(block);
  }

  /// One paragraph per stanza, its `<v>` lines joined by line breaks.
  void _poem(XmlElement poem, int depth, _Style style) {
    final verseStyle = _Style(quote: style.quote, centered: style.centered);
    for (final child in poem.childElements) {
      switch (child.name.local) {
        case 'title':
          final builder = BlockBuilder();
          for (final p in child.childElements) {
            if (!builder.isEmpty) builder.lineBreak();
            _inline(p, builder);
          }
          _emit(
            builder.build(
              kind: BlockKind.heading,
              level: (depth + 1).clamp(1, 6),
              centered: true,
            ),
          );
        case 'epigraph':
          _epigraph(child);
        case 'stanza':
          final builder = BlockBuilder();
          for (final v in child.childElements) {
            switch (v.name.local) {
              case 'v':
                if (!builder.isEmpty) builder.lineBreak();
                _inline(v, builder);
              case 'title' || 'subtitle':
                final heading = _inlineBlock(v);
                if (heading != null) {
                  _emit(
                    heading.withStructure(
                      quote: verseStyle.quote,
                      centered: true,
                    ),
                  );
                }
            }
          }
          _emit(
            builder.build(
              quote: verseStyle.quote,
              centered: verseStyle.centered,
            ),
          );
        case 'text-author' || 'date':
          _emit(
            _inlineBlock(child)?.withStructure(
              quote: verseStyle.quote,
              centered: verseStyle.centered,
            ),
          );
      }
    }
  }

  void _table(XmlElement table, _Style style) {
    for (final tr in table.childElements) {
      if (tr.name.local != 'tr') continue;
      RawBlock? row;
      for (final cell in tr.childElements) {
        final block = _inlineBlock(cell);
        if (block == null) continue;
        row = row == null ? block : row.join(block, ' — ');
      }
      _emit(row?.withStructure(quote: style.quote));
    }
  }

  RawBlock? _inlineBlock(XmlElement el) {
    final builder = BlockBuilder();
    _inline(el, builder);
    return builder.build();
  }

  void _inline(
    XmlElement el,
    BlockBuilder out, {
    bool italic = false,
    bool bold = false,
  }) {
    for (final node in el.children) {
      if (node is XmlText || node is XmlCDATA) {
        out.write(node.value ?? '', italic: italic, bold: bold);
      } else if (node is XmlElement) {
        switch (node.name.local) {
          case 'emphasis':
            _inline(node, out, italic: true, bold: bold);
          case 'strong':
            _inline(node, out, italic: italic, bold: true);
          case 'a':
            if (_isNoteLink(node)) continue;
            _inline(node, out, italic: italic, bold: bold);
          case 'image':
            continue;
          default: // style, strikethrough, sub, sup, code, unknown
            _inline(node, out, italic: italic, bold: bold);
        }
      }
    }
  }

  bool _isNoteLink(XmlElement a) {
    if ((a.getAttribute('type') ?? '').toLowerCase() == 'note') return true;
    final href = a.attributes
        .where((attr) => attr.name.local == 'href')
        .firstOrNull
        ?.value;
    return href != null &&
        href.startsWith('#') &&
        noteIds.contains(href.substring(1));
  }
}
