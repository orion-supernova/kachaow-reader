import 'dart:typed_data';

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
    final source = decodeTextBytes(bytes);
    final document = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = document.parse(source);

    final blocks = <RawBlock>[];
    String? firstHeading;

    for (final node in nodes) {
      if (node is! md.Element) continue;
      switch (node.tag) {
        case 'p' || 'blockquote':
          final block = _blockFromInline(node, BlockKind.paragraph);
          if (block != null) blocks.add(block);
        case 'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6':
          final block = _blockFromInline(node, BlockKind.heading);
          if (block != null) {
            blocks.add(block);
            firstHeading ??= block.text;
          }
        case 'ul' || 'ol':
          for (final item in node.children ?? const <md.Node>[]) {
            if (item is md.Element && item.tag == 'li') {
              final block = _blockFromInline(item, BlockKind.paragraph);
              if (block != null) blocks.add(block);
            }
          }
        default:
          break; // pre, hr, table, html — skipped by design
      }
    }

    return ExtractionResult(
      blocks: blocks,
      title: firstHeading ?? titleFromFileName(fileName),
    );
  }

  /// Flattens an inline tree to text + style spans.
  RawBlock? _blockFromInline(md.Element element, BlockKind kind) {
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

    for (final child in element.children ?? const <md.Node>[]) {
      walk(child);
    }

    final text = buffer.toString().trimRight();
    if (text.isEmpty) return null;
    return RawBlock(text, kind: kind, spans: spans);
  }
}
