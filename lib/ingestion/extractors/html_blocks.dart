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
  void _walkBlocks(dom.Element element, List<RawBlock> out) {
    for (final node in element.nodes) {
      if (node is! dom.Element) continue;
      final tag = node.localName?.toLowerCase() ?? '';
      if (_skipTags.contains(tag)) continue;

      if (_blockTags.contains(tag)) {
        if (_hasBlockChild(node)) {
          _walkBlocks(node, out);
        } else {
          final block = _leafBlock(node, tag);
          if (block != null) out.add(block);
        }
      } else {
        // Non-block wrapper: keep descending.
        _walkBlocks(node, out);
      }
    }
  }

  bool _hasBlockChild(dom.Element element) => element.children.any(
    (c) => _blockTags.contains(c.localName?.toLowerCase()),
  );

  RawBlock? _leafBlock(dom.Element element, String tag) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];

    void write(String raw, {bool italic = false, bool bold = false}) {
      var s = raw.replaceAll(RegExp(r'\s+'), ' ');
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
        if (_skipTags.contains(t)) return;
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

    for (final child in element.nodes) {
      walk(child);
    }

    final text = buffer.toString().trimRight();
    if (text.isEmpty) return null;
    return RawBlock(
      text,
      kind: _headingTags.contains(tag)
          ? BlockKind.heading
          : BlockKind.paragraph,
      spans: spans,
    );
  }
}
