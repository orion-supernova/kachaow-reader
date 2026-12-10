import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/odt_extractor.dart';

import 'helpers/ingest_harness.dart';

const _ns =
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
    'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
    'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
    'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
    'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
    'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/" '
    'xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0"';

const _automatic = '''
<office:automatic-styles>
  <style:style style:name="P1" style:family="paragraph" style:parent-style-name="Standard">
    <style:paragraph-properties fo:text-align="center"/>
  </style:style>
  <style:style style:name="P2" style:family="paragraph" style:parent-style-name="Quotations"/>
  <style:style style:name="P3" style:family="paragraph">
    <style:paragraph-properties fo:margin-left="1.5cm" fo:margin-right="1.5cm"/>
  </style:style>
  <style:style style:name="T1" style:family="text"><style:text-properties fo:font-weight="bold"/></style:style>
  <style:style style:name="T2" style:family="text"><style:text-properties fo:font-style="italic"/></style:style>
  <style:style style:name="T3" style:family="text"><style:text-properties text:display="none"/></style:style>
  <text:list-style style:name="L1">
    <text:list-level-style-number text:level="1" style:num-suffix="." style:num-format="1"/>
    <text:list-level-style-number text:level="2" style:num-suffix=")" style:num-format="a"/>
  </text:list-style>
  <text:list-style style:name="L2">
    <text:list-level-style-bullet text:level="1" text:bullet-char="•"/>
  </text:list-style>
  <text:list-style style:name="L3">
    <text:list-level-style-number text:level="1" style:num-suffix="." style:num-format="I" text:start-value="3"/>
  </text:list-style>
</office:automatic-styles>''';

const _styles =
    '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-styles $_ns><office:styles>
  <style:style style:name="Standard" style:family="paragraph"/>
  <style:style style:name="Quotations" style:family="paragraph" style:display-name="Quotations"/>
  <style:style style:name="Heading_20_2" style:display-name="Heading 2" style:family="paragraph" style:default-outline-level="2"/>
  <style:style style:name="Title" style:family="paragraph"/>
</office:styles></office:document-styles>''';

const _meta =
    '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-meta $_ns><office:meta>
  <dc:title>An ODT Book</dc:title><meta:initial-creator>Olga Author</meta:initial-creator>
  <dc:language>tr-TR</dc:language>
</office:meta></office:document-meta>''';

Uint8List odt(String body) => zipOf({
  'mimetype': 'application/vnd.oasis.opendocument.text',
  'content.xml':
      '<?xml version="1.0" encoding="UTF-8"?>'
      '<office:document-content $_ns>$_automatic'
      '<office:body><office:text>$body</office:text></office:body>'
      '</office:document-content>',
  'styles.xml': _styles,
  'meta.xml': _meta,
});

Future<Ingested> run(Uint8List bytes, {String name = 'doc.odt'}) =>
    ingest(const OdtExtractor(), bytes, format: 'odt', fileName: name);

void main() {
  test('headings, spans, breaks, alignment, quotes', () async {
    final ing = await run(
      odt('''
<text:sequence-decls><text:sequence-decl text:name="Figure"/></text:sequence-decls>
<text:p text:style-name="Title">The Book</text:p>
<text:h text:outline-level="1">Chapter One</text:h>
<text:p text:style-name="Heading_20_2">Styled Heading</text:p>
<text:p>Plain <text:span text:style-name="T1">bold</text:span> and <text:span text:style-name="T2">italic</text:span><text:span text:style-name="T3"> hidden</text:span>.</text:p>
<text:p>Roses are red,<text:line-break/>violets<text:s text:c="3"/>are<text:tab/>blue.</text:p>
<text:p text:style-name="P1">* * *</text:p>
<text:p text:style-name="P1">Centred text.</text:p>
<text:p text:style-name="P2">A quotation.</text:p>
<text:p text:style-name="P3">Indented both sides.</text:p>
<text:p>Note here<text:note text:note-class="footnote"><text:note-citation>1</text:note-citation><text:note-body><text:p>The note.</text:p></text:note-body></text:note><office:annotation><dc:creator>x</dc:creator><text:p>A comment</text:p></office:annotation> done.</text:p>
'''),
    );
    expect(ing.described, [
      'H1 The Book',
      'H1 Chapter One',
      'H2 Styled Heading',
      'P Plain bold and italic.',
      'P Roses are red,\nviolets are blue.',
      'P[c b] Centred text.',
      'P[q] A quotation.',
      'P[q] Indented both sides.',
      'P Note here done.',
    ]);
    final b = ing.blocks[3];
    expect(b.rangeBold(6, 10), isTrue);
    expect(b.rangeItalic(15, 21), isTrue);
    expect(ing.extraction.title, 'An ODT Book');
    expect(ing.extraction.author, 'Olga Author');
    expect(ing.extraction.language, 'tr-TR');
  });

  test(
    'lists: numbers, nesting, bullets, start values, continuation',
    () async {
      final ing = await run(
        odt('''
<text:list text:style-name="L1">
  <text:list-item><text:p>one</text:p>
    <text:list><text:list-item><text:p>sub a</text:p></text:list-item>
      <text:list-item><text:p>sub b</text:p></text:list-item></text:list>
  </text:list-item>
  <text:list-item><text:p>two</text:p></text:list-item>
</text:list>
<text:p>Between.</text:p>
<text:list text:style-name="L1" text:continue-numbering="true">
  <text:list-item><text:p>three</text:p></text:list-item>
</text:list>
<text:list text:style-name="L2"><text:list-item><text:p>bullet</text:p></text:list-item></text:list>
<text:list text:style-name="L3"><text:list-item><text:p>roman</text:p></text:list-item>
  <text:list-header><text:p>unnumbered header</text:p></text:list-header></text:list>
'''),
      );
      expect(ing.texts, [
        '1. one',
        'a) sub a',
        'b) sub b',
        '2. two',
        'Between.',
        '3. three',
        '• bullet',
        'III. roman',
        'unnumbered header',
      ]);
    },
  );

  test(
    'tables, sections, text boxes; TOC and tracked deletions skipped',
    () async {
      final ing = await run(
        odt('''
<text:tracked-changes><text:changed-region><text:deletion><text:p>deleted</text:p></text:deletion></text:changed-region></text:tracked-changes>
<text:table-of-content><text:index-body><text:p>Chapter 1 ... 3</text:p></text:index-body></text:table-of-content>
<text:section text:name="S1"><text:p>In a section.</text:p></text:section>
<table:table><table:table-header-rows><table:table-row>
  <table:table-cell><text:p>Name</text:p></table:table-cell><table:table-cell><text:p>Born</text:p></table:table-cell>
</table:table-row></table:table-header-rows>
<table:table-row><table:table-cell><text:p>Ada</text:p></table:table-cell><table:covered-table-cell/><table:table-cell><text:p>1815</text:p></table:table-cell></table:table-row>
</table:table>
<text:p>Anchor<draw:frame><draw:text-box><text:p>Boxed.</text:p></draw:text-box></draw:frame><draw:frame><draw:image/></draw:frame></text:p>
'''),
      );
      expect(ing.texts, [
        'In a section.',
        'Name — Born',
        'Ada — 1815',
        'Anchor',
        'Boxed.',
      ]);
    },
  );

  test('flat ODT (.fodt)', () async {
    final flat =
        '<?xml version="1.0" encoding="UTF-8"?>'
        '<office:document $_ns><office:meta><dc:title>Flat</dc:title></office:meta>'
        '$_automatic<office:body><office:text>'
        '<text:h text:outline-level="2">Flat Heading</text:h><text:p>Flat body.</text:p>'
        '</office:text></office:body></office:document>';
    final ing = await run(utf8Bytes(flat), name: 'doc.fodt');
    expect(ing.described, ['H2 Flat Heading', 'P Flat body.']);
    expect(ing.extraction.title, 'Flat');
  });

  test('zip without content.xml → extraction error', () {
    expect(
      () => const OdtExtractor().extract(
        zipOf({'mimetype': 'x'}),
        fileName: 'x.odt',
      ),
      throwsA(isA<ExtractionException>()),
    );
  });
}
