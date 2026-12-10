import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import 'raw_block.dart';

/// Converts an XHTML document (an EPUB spine item) into [RawBlock]s,
/// preserving paragraph structure and bold/italic runs while dropping
/// scripts, styles and non-prose furniture.
class HtmlBlockConverter {
  const HtmlBlockConverter();

  static const _blockTags = {
    'p',
    'div',
    'section',
    'article',
    'blockquote',
    'li',
    'dd',
    'dt',
    'figcaption',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'pre',
  };
  static const _headingTags = {'h1', 'h2', 'h3', 'h4', 'h5', 'h6'};
  static const _skipTags = {
    'script',
    'style',
    'head',
    'nav',
    'svg',
    'img',
    'figure',
    'table',
  };
  static const _italicTags = {'i', 'em', 'cite', 'dfn', 'var'};
  static const _boldTags = {'b', 'strong'};
  static final RegExp _whitespace = RegExp(r'\s+');

  List<RawBlock> convert(String htmlSource) {
    final document = html_parser.parse(htmlSource);
    final body = document.body ?? document.documentElement;
    if (body == null) return const [];

    final blocks = <RawBlock>[];
    _walkBlocks(body, blocks);

    // If the document had no block-level containers (rare, flat text),
    // fall back to the body's whole text as one block.
    if (blocks.isEmpty) {
      final text = body.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) blocks.add(RawBlock(text));
    }
    return blocks;
  }

  /// Descends the tree emitting one block per block-level leaf (a block
  /// element that contains no nested block elements). This flattens nested
  /// divs/sections to their innermost paragraphs.
  ///
  /// Text that sits *beside* blocks rather than inside one — bare text in
  /// `<body>`, a `<div>` mixing prose with child paragraphs, an inline
  /// `<span>` between two `<p>`s — is gathered, run by run, into an
  /// anonymous paragraph so it isn't silently dropped.
  void _walkBlocks(dom.Element element, List<RawBlock> out) {
    final inlineRun = <dom.Node>[];

    void flushRun() {
      if (inlineRun.isEmpty) return;
      final block = _inlineBlock(inlineRun, BlockKind.paragraph);
      if (block != null) out.add(block);
      inlineRun.clear();
    }

    for (final node in element.nodes) {
      if (node is! dom.Element) {
        if (node is dom.Text) inlineRun.add(node);
        continue;
      }
      final tag = node.localName?.toLowerCase() ?? '';
      if (_skipTags.contains(tag)) continue;

      if (_blockTags.contains(tag)) {
        flushRun();
        if (_hasBlockDescendant(node)) {
          _walkBlocks(node, out);
        } else {
          final kind = _headingTags.contains(tag)
              ? BlockKind.heading
              : BlockKind.paragraph;
          final block = _inlineBlock(node.nodes, kind);
          if (block != null) out.add(block);
        }
      } else if (_hasBlockDescendant(node)) {
        // Non-block wrapper around blocks: keep descending.
        flushRun();
        _walkBlocks(node, out);
      } else {
        // Inline content (span, a, em, br...) sitting beside blocks.
        inlineRun.add(node);
      }
    }
    flushRun();
  }

  bool _hasBlockDescendant(dom.Element element) => element.children.any((c) {
    final tag = c.localName?.toLowerCase();
    if (_skipTags.contains(tag)) return false;
    return _blockTags.contains(tag) || _hasBlockDescendant(c);
  });

  /// Footnote/endnote reference links ("word<sup><a>12</a></sup>"): their
  /// digits would otherwise fuse onto the preceding word as "word12".
  bool _isNoteRef(dom.Element element, String tag) {
    if (tag != 'a') return false;
    if (element.parent?.localName?.toLowerCase() == 'sup') return true;
    final epubType = element.attributes['epub:type'] ?? '';
    final role = element.attributes['role'] ?? '';
    return epubType.split(_whitespace).contains('noteref') ||
        role.split(_whitespace).contains('doc-noteref');
  }

  /// Flattens [nodes] (a leaf block's children, or an anonymous run of
  /// inline siblings) into one block of [kind].
  RawBlock? _inlineBlock(List<dom.Node> nodes, BlockKind kind) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];

    void write(String raw, {bool italic = false, bool bold = false}) {
      var s = raw.replaceAll(_whitespace, ' ');
      if (buffer.isEmpty) s = s.trimLeft();
      if (s.isEmpty) return;
      final start = buffer.length;
      buffer.write(s);
      if (italic || bold) {
        spans.add(StyleSpan(start, buffer.length, italic: italic, bold: bold));
      }
    }

    void walk(dom.Node node, {bool italic = false, bool bold = false}) {
      if (node is dom.Text) {
        write(node.text, italic: italic, bold: bold);
      } else if (node is dom.Element) {
        final t = node.localName?.toLowerCase() ?? '';
        if (_skipTags.contains(t) || _isNoteRef(node, t)) return;
        if (t == 'br') {
          write(' ');
          return;
        }
        final childItalic = italic || _italicTags.contains(t);
        final childBold = bold || _boldTags.contains(t);
        for (final child in node.nodes) {
          walk(child, italic: childItalic, bold: childBold);
        }
      }
    }

    for (final node in nodes) {
      walk(node);
    }

    final text = buffer.toString().trimRight();
    if (text.isEmpty) return null;
    return RawBlock(text, kind: kind, spans: spans);
  }
}
