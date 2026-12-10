import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:markdown/markdown.dart' as md;

import 'extractor.dart';
import 'raw_block.dart';
import 'txt_extractor.dart' show decodeTextBytes, titleFromFileName;

/// Markdown via the Dart team's AST. Block elements become paragraphs or
/// headings; inline emphasis becomes style spans. Code blocks, tables and
/// HTML blocks are skipped — they aren't prose and would poison pacing.
class MarkdownExtractor implements Extractor {
  const MarkdownExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final source = stripFrontMatter(decodeTextBytes(bytes));
    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = document.parse(source);

    final blocks = <RawBlock>[];
    String? firstHeading;

    void add(List<md.Node>? children, BlockKind kind) {
      final block = _blockFromInline(children ?? const [], kind);
      if (block == null) return;
      blocks.add(block);
      if (kind == BlockKind.heading) firstHeading ??= block.text;
    }

    void visit(md.Element node) {
      switch (node.tag) {
        case 'p':
          add(node.children, BlockKind.paragraph);
        case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
          add(node.children, BlockKind.heading);
        case 'blockquote' || 'ul' || 'ol':
          // Containers: each inner paragraph/item is its own block, so
          // "end." and "Start" of adjacent ones never fuse.
          for (final child in node.children ?? const <md.Node>[]) {
            if (child is md.Element) visit(child);
          }
        case 'li':
          // Tight items hold inline content directly; loose items and
          // nested lists hold blocks. Inline runs between blocks become
          // paragraphs of their own.
          final inline = <md.Node>[];
          for (final child in node.children ?? const <md.Node>[]) {
            if (child is md.Element && _blockTags.contains(child.tag)) {
              add([...inline], BlockKind.paragraph);
              inline.clear();
              visit(child);
            } else {
              inline.add(child);
            }
          }
          add(inline, BlockKind.paragraph);
        default:
          break; // pre, hr, table, html — skipped by design
      }
    }

    for (final node in nodes) {
      if (node is md.Element) visit(node);
    }

    return ExtractionResult(
      blocks: blocks,
      title: firstHeading ?? titleFromFileName(fileName),
    );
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

  /// Flattens an inline tree to text + style spans.
  RawBlock? _blockFromInline(List<md.Node> children, BlockKind kind) {
    final buffer = StringBuffer();
    final spans = <StyleSpan>[];

    // Collapses whitespace as text is written so span offsets stay exact.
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

    void walk(md.Node node, {bool italic = false, bool bold = false}) {
      if (node is md.Text) {
        write(node.text, italic: italic, bold: bold);
      } else if (node is md.Element) {
        if (node.tag == 'br') {
          write(' ');
          return;
        }
        if (node.tag == 'code') {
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

    for (final child in children) {
      walk(child);
    }

    final text = buffer.toString().trimRight();
    if (text.isEmpty) return null;
    return RawBlock(text, kind: kind, spans: spans);
  }
}
