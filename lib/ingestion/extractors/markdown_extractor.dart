import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:markdown/markdown.dart' as md;

import 'extractor.dart';
import 'html_blocks.dart';
import 'raw_block.dart';
import 'txt_extractor.dart'
    show PlainTextStructurer, looksLikeVerse, titleFromFileName;
import 'text_decoding.dart';

/// Markdown via the Dart team's CommonMark/GFM AST.
///
/// Every construct maps onto the structural block model rather than being
/// dropped: headings keep their level (ATX and setext), block quotes set
/// [RawBlock.quote] (at any nesting depth), hard line breaks and verse keep
/// their `\n`, list items carry their bullet or number, table rows become
/// one paragraph each, code blocks stay as line-preserving paragraphs, a
/// thematic break becomes [RawBlock.breakBefore] on what follows, and raw
/// HTML blocks go through the same converter EPUB chapters use.
///
/// Dropped on purpose: footnote references and definitions (they would
/// interrupt the sentence being read), image alt text, link targets.
class MarkdownExtractor implements Extractor {
  const MarkdownExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final decoded = decodeTextBytes(bytes).replaceAll(RegExp(r'\r\n?'), '\n');
    final meta = frontMatterFields(decoded);
    final source = _normalizeHardBreaks(stripFrontMatter(decoded));
    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = document.parse(source);

    final builder = _MarkdownBlocks(wrapWidth: _wrapWidth(source));
    for (final node in nodes) {
      builder.visitBlock(node, const _Context());
    }
    final blocks = PlainTextStructurer.stripGutenbergBlocks(builder.blocks);

    final firstHeading = blocks
        .where((b) => b.kind == BlockKind.heading)
        .firstOrNull
        ?.text
        .replaceAll('\n', ' ');
    return ExtractionResult(
      blocks: blocks,
      title: meta['title'] ?? firstHeading ?? titleFromFileName(fileName),
      author: meta['author'],
      language: meta['lang'] ?? meta['language'],
      description: meta['description'],
    );
  }

  static final RegExp _frontMatter = RegExp(
    r'^---[ \t]*\r?\n((?:[\w-]+[ \t]*:.*|[ \t#-].*|)\r?\n)*?(?:---|\.\.\.)[ \t]*(?:\r?\n|$)',
  );

  static final RegExp _yamlKey = RegExp(r'^[\w-]+[ \t]*:', multiLine: true);

  /// Drops a leading YAML front-matter block (`---` … `---`), as written by
  /// Jekyll, Hugo, Obsidian and friends — metadata, not prose. Only a block
  /// whose lines look like YAML (`key: value`, list items, comments) is
  /// removed, so a document that merely opens with a `---` rule survives.
  @visibleForTesting
  static String stripFrontMatter(String source) {
    final match = _frontMatter.firstMatch(source);
    if (match == null || !_yamlKey.hasMatch(match[0]!)) return source;
    return source.substring(match.end);
  }

  /// Simple scalar `key: value` pairs of the front matter (lowercased
  /// keys, quotes stripped) — enough for title/author/lang.
  @visibleForTesting
  static Map<String, String> frontMatterFields(String source) {
    final match = _frontMatter.firstMatch(source);
    if (match == null || !_yamlKey.hasMatch(match[0]!)) return const {};
    final fields = <String, String>{};
    for (final m in RegExp(
      r'^([\w-]+)[ \t]*:[ \t]*(.+?)[ \t]*$',
      multiLine: true,
    ).allMatches(match[0]!)) {
      var value = m.group(2)!;
      if (value.length >= 2 &&
          (value[0] == '"' || value[0] == "'") &&
          value.endsWith(value[0])) {
        value = value.substring(1, value.length - 1);
      }
      if (value.isEmpty || value == '|' || value == '>') continue;
      fields.putIfAbsent(m.group(1)!.toLowerCase(), () => value);
    }
    return fields;
  }

  /// CommonMark's "two trailing spaces" hard break, rewritten as the
  /// equivalent backslash form (the parser trims trailing spaces before it
  /// sees them). Fenced and indented code is left untouched.
  static String _normalizeHardBreaks(String source) {
    if (!source.contains('  \n')) return source;
    final lines = source.split('\n');
    String? fence;
    for (var i = 0; i < lines.length - 1; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      final fenceMatch = RegExp(r'^(`{3,}|~{3,})').firstMatch(trimmed);
      if (fenceMatch != null) {
        final marker = fenceMatch.group(1)!;
        if (fence == null) {
          fence = marker[0];
        } else if (marker[0] == fence) {
          fence = null;
        }
        continue;
      }
      if (fence != null || line.startsWith('    ') || line.startsWith('\t')) {
        continue;
      }
      if (line.endsWith('  ') && trimmed.isNotEmpty) {
        lines[i] = '${line.trimRight()}\\';
      }
    }
    return lines.join('\n');
  }

  /// The column prose was wrapped at (90th-percentile line length), used
  /// to tell verse from hard-wrapped prose.
  static int _wrapWidth(String source) {
    final lengths = [
      for (final l in source.split('\n'))
        if (l.trim().isNotEmpty) l.trimRight().length,
    ]..sort();
    if (lengths.isEmpty) return 80;
    return lengths[math.min(lengths.length - 1, lengths.length * 9 ~/ 10)];
  }
}

/// Inherited block context: quote depth and list nesting.
class _Context {
  const _Context({this.quote = false, this.listPrefix});

  final bool quote;

  /// The prefix the *first* paragraph of the current list item takes.
  final String? listPrefix;

  _Context copyWith({
    bool? quote,
    String? listPrefix,
    bool clearPrefix = false,
  }) => _Context(
    quote: quote ?? this.quote,
    listPrefix: clearPrefix ? null : (listPrefix ?? this.listPrefix),
  );
}

class _MarkdownBlocks {
  _MarkdownBlocks({required this.wrapWidth});

  final int wrapWidth;
  final List<RawBlock> blocks = [];
  bool _pendingBreak = false;

  /// Placeholder for a hard break while a block is assembled; soft breaks
  /// are plain `\n` until the verse decision. Same length, so span offsets
  /// never move.
  static const String _hard = ' ';

  void _add(RawBlock? block) {
    if (block == null) return;
    if (_pendingBreak) {
      block = block.withStructure(breakBefore: true);
      _pendingBreak = false;
    }
    blocks.add(block);
  }

  void visitBlock(md.Node node, _Context ctx) {
    if (node is md.Text) {
      // A raw HTML block (or an HTML comment): converted like EPUB XHTML.
      for (final b in const HtmlBlockConverter().convert(node.text)) {
        _add(ctx.quote ? b.withStructure(quote: true) : b);
      }
      return;
    }
    if (node is! md.Element) return;
    switch (node.tag) {
      case 'p':
        _add(_inline(node.children, BlockKind.paragraph, ctx));
      case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
        _add(
          _inline(
            node.children,
            BlockKind.heading,
            ctx,
          )?.withStructure(level: int.parse(node.tag.substring(1))),
        );
      case 'blockquote':
        for (final child in node.children ?? const <md.Node>[]) {
          visitBlock(child, ctx.copyWith(quote: true, clearPrefix: true));
        }
      case 'ul' || 'ol':
        var number = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        for (final child in node.children ?? const <md.Node>[]) {
          if (child is! md.Element || child.tag != 'li') continue;
          final prefix = node.tag == 'ul' ? '• ' : '$number. ';
          number++;
          _listItem(child, ctx.copyWith(listPrefix: prefix));
        }
      case 'li':
        _listItem(node, ctx);
      case 'pre':
        final code = node.textContent.replaceAll(RegExp(r'\n+$'), '');
        if (code.trim().isNotEmpty) {
          _add(RawBlock(code, quote: ctx.quote));
        }
      case 'hr':
        if (blocks.isNotEmpty) _pendingBreak = true;
      case 'table':
        _table(node, ctx);
      case 'section':
        // GFM footnote definitions — not part of the reading flow.
        if (node.attributes['class'] == 'footnotes') return;
        for (final child in node.children ?? const <md.Node>[]) {
          visitBlock(child, ctx);
        }
      default:
        for (final child in node.children ?? const <md.Node>[]) {
          visitBlock(child, ctx);
        }
    }
  }

  static const _blockTags = {
    'p',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'blockquote',
    'ul',
    'ol',
    'li',
    'pre',
    'hr',
    'table',
  };

  /// A list item: tight items hold inline content directly; loose items
  /// and nested lists hold blocks. Only the item's first paragraph takes
  /// the bullet/number; inline runs between blocks become paragraphs.
  void _listItem(md.Element li, _Context ctx) {
    var prefix = ctx.listPrefix;
    final inline = <md.Node>[];

    void flushInline() {
      if (inline.isEmpty) return;
      _add(_inline([...inline], BlockKind.paragraph, ctx, prefix: prefix));
      if (blocks.isNotEmpty) prefix = null;
      inline.clear();
    }

    for (final child in li.children ?? const <md.Node>[]) {
      if (child is md.Element && _blockTags.contains(child.tag)) {
        flushInline();
        if (child.tag == 'p' && prefix != null) {
          _add(
            _inline(child.children, BlockKind.paragraph, ctx, prefix: prefix),
          );
          prefix = null;
        } else {
          visitBlock(child, ctx.copyWith(clearPrefix: true));
        }
      } else {
        inline.add(child);
      }
    }
    flushInline();
  }

  /// One paragraph per table row, cells joined by " — ".
  void _table(md.Element table, _Context ctx) {
    void rows(md.Element el) {
      for (final child in el.children ?? const <md.Node>[]) {
        if (child is! md.Element) continue;
        if (child.tag != 'tr') {
          rows(child);
          continue;
        }
        RawBlock? row;
        for (final cell in child.children ?? const <md.Node>[]) {
          if (cell is! md.Element) continue;
          final block = _inline(cell.children, BlockKind.paragraph, ctx);
          if (block == null) continue;
          row = row == null ? block : row.join(block, ' — ');
        }
        _add(row);
      }
    }

    rows(table);
  }

  static final RegExp _inlineBreakTag = RegExp(
    r'<br\s*/?>',
    caseSensitive: false,
  );
  static final RegExp _inlineTag = RegExp(r'</?[A-Za-z][^>]*>|<!--.*?-->');

  /// Flattens an inline tree to text + style spans.
  RawBlock? _inline(
    List<md.Node>? children,
    BlockKind kind,
    _Context ctx, {
    String? prefix,
  }) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];
    var lastUnit = -1;

    // Collapses whitespace as text is written so span offsets stay exact;
    // a newline (a soft break) survives as `\n` for the verse decision.
    void write(String raw, {bool italic = false, bool bold = false}) {
      var s = raw
          .replaceAll(RegExp(r'[ \t]*\n\s*'), '\n')
          .replaceAll(RegExp(r'[ \t\f\v\r]+'), ' ');
      final last = lastUnit;
      if (buffer.isEmpty || last == 0x0A || last == 0x2028) {
        s = s.trimLeft();
      } else if (last == 0x20) {
        s = s.replaceFirst(RegExp(r'^[ \n]+'), '');
      }
      if (s.isEmpty) return;
      final start = buffer.length;
      buffer.write(s);
      lastUnit = s.codeUnitAt(s.length - 1);
      if (italic || bold) {
        spans.add(StyleSpan(start, buffer.length, italic: italic, bold: bold));
      }
    }

    void walk(md.Node node, {bool italic = false, bool bold = false}) {
      if (node is md.Text) {
        var text = node.text;
        if (text.contains('<')) {
          // Inline HTML arrives as raw text: <br> is a line break, other
          // tags are markup without words.
          text = text
              .replaceAll(_inlineBreakTag, _hard)
              .replaceAll(_inlineTag, '');
        }
        write(text, italic: italic, bold: bold);
      } else if (node is md.Element) {
        switch (node.tag) {
          case 'br':
            write(_hard);
            return;
          case 'img' || 'input':
            return; // alt text and task checkboxes aren't prose
          case 'sup' when node.attributes['class'] == 'footnote-ref':
            return;
          case 'code':
            write(node.textContent, italic: italic, bold: bold);
            return;
        }
        final childItalic = italic || node.tag == 'em';
        final childBold = bold || node.tag == 'strong';
        for (final child in node.children ?? const <md.Node>[]) {
          walk(child, italic: childItalic, bold: childBold);
        }
      }
    }

    if (prefix != null) {
      buffer.write(prefix);
      lastUnit = 0x20;
    }
    for (final child in children ?? const <md.Node>[]) {
      walk(child);
    }

    var text = buffer.toString().trimRight();
    if (prefix != null && text.length <= prefix.trimRight().length) return null;
    if (text.trim().isEmpty) return null;

    // Soft breaks: kept for verse (short, capitalised lines), else spaces.
    if (text.contains('\n')) {
      final lines = text.split(RegExp('[\n$_hard]'));
      if (!looksLikeVerse(lines, wrapWidth: wrapWidth)) {
        text = text.replaceAll('\n', ' ');
      }
    }
    text = text.replaceAll(_hard, '\n');
    return RawBlock(
      text,
      kind: kind,
      spans: [
        for (final s in spans)
          if (s.start < text.length)
            StyleSpan(
              s.start,
              math.min(s.end, text.length),
              italic: s.italic,
              bold: s.bold,
            ),
      ],
      quote: ctx.quote,
    );
  }
}
