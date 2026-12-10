import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/markdown_extractor.dart';

import 'helpers/ingest_harness.dart';

Future<Ingested> md(String source) =>
    ingest(const MarkdownExtractor(), utf8Bytes(source), format: 'md');

void main() {
  test('ATX and setext headings keep their levels', () async {
    final ing = await md(
      '# One\n\n## Two\n\n###### Six\n\nSetext One\n==========\n\n'
      'Setext Two\n----------\n\nBody.\n',
    );
    expect(ing.described, [
      'H1 One',
      'H2 Two',
      'H6 Six',
      'H1 Setext One',
      'H2 Setext Two',
      'P Body.',
    ]);
    expect(ing.tokens[1].headingLevel, 2);
  });

  test('front matter supplies title and author', () async {
    final ing = await md(
      '---\ntitle: "The Real Title"\nauthor: Jane Doe\nlang: en\n---\n'
      '# Chapter One\n\nText.\n',
    );
    expect(ing.extraction.title, 'The Real Title');
    expect(ing.extraction.author, 'Jane Doe');
    expect(ing.extraction.language, 'en');
    expect(ing.texts, ['Chapter One', 'Text.']);
  });

  test('block quotes, nested, set the quote flag', () async {
    final ing = await md('> Outer.\n>\n> > Inner.\n\nAfter.\n');
    expect(ing.described, ['P[q] Outer.', 'P[q] Inner.', 'P After.']);
    expect(tokensOfParagraph(ing, 'Inner').single.isBlockquote, isTrue);
  });

  test('hard line breaks: two spaces and backslash', () async {
    final ing = await md('Roses are red,  \nViolets are blue\\\nend.\n');
    expect(ing.texts.single, 'Roses are red,\nViolets are blue\nend.');
    final tokens = ing.tokens;
    expect(
      tokens.firstWhere((t) => t.text == 'Violets').breaksLineBefore,
      isTrue,
    );
  });

  test('verse written with soft breaks keeps its lines', () async {
    final ing = await md(
      'Some prose that is long enough to set the wrap column of this file '
      'to a typical width.\n\n'
      'Shall I compare thee to a summer’s day?\n'
      'Thou art more lovely and more temperate:\n'
      'Rough winds do shake the darling buds of May,\n'
      'And summer’s lease hath all too short a date.\n',
    );
    expect(ing.blocks[1].text.split('\n'), hasLength(4));
  });

  test('hard-wrapped prose is joined with spaces', () async {
    final ing = await md(
      'this paragraph was wrapped by an editor at a fixed column so\n'
      'that it fits in a terminal window, which is very common in\n'
      'markdown files found in the wild.\n',
    );
    expect(ing.texts.single, isNot(contains('\n')));
  });

  test('lists carry bullets and numbers; ordered lists honour start', () async {
    final ing = await md(
      '- apples\n- pears\n\n3. third\n4. fourth\n\n'
      '* outer\n  1. inner one\n  2. inner two\n',
    );
    expect(ing.texts, [
      '• apples',
      '• pears',
      '3. third',
      '4. fourth',
      '• outer',
      '1. inner one',
      '2. inner two',
    ]);
  });

  test('task list checkboxes are not text', () async {
    final ing = await md('- [x] done thing\n- [ ] open thing\n');
    expect(ing.texts, ['• done thing', '• open thing']);
  });

  test('tables: one paragraph per row, cells joined', () async {
    final ing = await md(
      '| Name | Year |\n|------|------|\n| Ada | 1815 |\n| *Alan* | 1912 |\n',
    );
    expect(ing.texts, ['Name — Year', 'Ada — 1815', 'Alan — 1912']);
    expect(ing.blocks.last.rangeItalic(0, 4), isTrue);
  });

  test('footnote references and definitions leave the flow', () async {
    final ing = await md(
      'A claim[^1] and another[^note].\n\n[^1]: Source one.\n'
      '[^note]: Source two.\n',
    );
    expect(ing.texts, ['A claim and another.']);
  });

  test('HTML blocks go through the XHTML converter', () async {
    final ing = await md(
      'Before.\n\n<div class="aside">\n<p>Inside <em>html</em>.</p>\n'
      '<p>Second.</p>\n</div>\n\n<!-- a comment -->\n\nAfter.\n',
    );
    expect(ing.texts, ['Before.', 'Inside html.', 'Second.', 'After.']);
    final inside = ing.blocks[1];
    expect(inside.rangeItalic(7, 11), isTrue);
  });

  test('inline HTML: <br> breaks, other tags vanish', () async {
    final ing = await md('One<br>two <span class="x">three</span>.\n');
    expect(ing.texts.single, 'One\ntwo three.');
  });

  test('images are skipped, links keep their text', () async {
    final ing = await md(
      '![A cover image](cover.png)\n\nSee [the docs](http://x.y) and '
      '[the ref][r].\n\n[r]: http://example.com\n',
    );
    expect(ing.texts, ['See the docs and the ref.']);
  });

  test('horizontal rules become breakBefore', () async {
    final ing = await md('Scene one.\n\n***\n\nScene two.\n\n---\n\nThree.\n');
    expect(ing.described, ['P Scene one.', 'P[b] Scene two.', 'P[b] Three.']);
    expect(
      tokensOfParagraph(ing, 'Scene two').first.hasSectionBreakBefore,
      isTrue,
    );
  });

  test('emphasis becomes style spans', () async {
    final ing = await md('Plain *it* and **bold** and ***both***.\n');
    final b = ing.blocks.single;
    expect(b.text, 'Plain it and bold and both.');
    expect(b.rangeItalic(6, 8), isTrue);
    expect(b.rangeBold(13, 17), isTrue);
    expect(b.rangeBold(22, 26) && b.rangeItalic(22, 26), isTrue);
    expect(b.rangeItalic(0, 5), isFalse);
  });

  test('code blocks are kept as line-preserving paragraphs', () async {
    final ing = await md(
      'Run this:\n\n```dart\nvoid main() {\n  print(1);\n}\n```\n\n'
      '    indented\n    code\n',
    );
    expect(ing.texts, [
      'Run this:',
      'void main() {\n print(1);\n}',
      'indented\ncode',
    ]);
  });

  test('entities are decoded', () async {
    final ing = await md('Fish &amp; chips &mdash; caf&eacute;.\n');
    expect(ing.texts.single, 'Fish & chips — café.');
  });
}
