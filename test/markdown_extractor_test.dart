import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/markdown_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

void main() {
  Future<List<RawBlock>> blocks(String source) async =>
      (await const MarkdownExtractor().extract(
        Uint8List.fromList(utf8.encode(source)),
        fileName: 'notes.md',
      )).blocks;

  group('MarkdownExtractor', () {
    test('blockquote paragraphs stay separate', () async {
      final result = await blocks('> The end.\n>\n> Start again.\n');
      expect(result.map((b) => b.text), ['The end.', 'Start again.']);
    });

    test('loose and nested list items do not fuse', () async {
      final result = await blocks(
        '- First item.\n\n  More of it.\n\n- Second *item*.\n'
        '  - Nested child.\n',
      );
      expect(result.map((b) => b.text), [
        '• First item.',
        'More of it.',
        '• Second item.',
        '• Nested child.',
      ]);
      final second = result[2];
      expect(second.rangeItalic(9, 13), isTrue);
    });

    test('tight list items are one block each', () async {
      final result = await blocks('1. one\n2. two\n');
      expect(result.map((b) => b.text), ['1. one', '2. two']);
    });

    test('YAML front matter is skipped', () async {
      final result = await blocks(
        '---\ntitle: My Notes\ntags:\n  - a\n---\n# Heading\n\nBody text.\n',
      );
      expect(result.map((b) => b.text), ['Heading', 'Body text.']);
    });

    test('a leading horizontal rule is not mistaken for front matter', () {
      const source = '---\n\nJust prose here.\n\n---\n\nMore.\n';
      expect(MarkdownExtractor.stripFrontMatter(source), source);
    });
  });
}
