// XML fixtures read best concatenated piece by piece.
// ignore_for_file: prefer_interpolation_to_compose_strings

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/docx_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';

import 'helpers/ingest_harness.dart';

const _wT = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main';
const _wS = 'http://purl.oclc.org/ooxml/wordprocessingml/main';

/// A minimal Word package. [body] is the inside of `<w:body>`.
Uint8List docx(
  String body, {
  String? styles,
  String? numbering,
  String? core,
  String ns = _wT,
  String documentPath = 'word/document.xml',
  bool withRels = false,
}) {
  final declarations =
      'xmlns:w="$ns" '
      'xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" '
      'xmlns:wps="http://schemas.microsoft.com/office/word/2010/wordprocessingShape" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
      'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:v="urn:schemas-microsoft-com:vml" '
      'xmlns:m="http://schemas.openxmlformats.org/officeDocument/2006/math"';
  return zipOf({
    '[Content_Types].xml': '<Types/>',
    if (withRels)
      '_rels/.rels':
          '<?xml version="1.0"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="$documentPath"/>'
          '</Relationships>',
    documentPath:
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document $declarations><w:body>$body</w:body></w:document>',
    if (styles != null)
      'word/styles.xml':
          '<?xml version="1.0"?><w:styles xmlns:w="$ns">$styles</w:styles>',
    if (numbering != null)
      'word/numbering.xml':
          '<?xml version="1.0"?><w:numbering xmlns:w="$ns">$numbering</w:numbering>',
    'word/fonts/font1.odttf': [0, 1, 2, 3, 4],
    if (core != null)
      'docProps/core.xml':
          '<?xml version="1.0"?><cp:coreProperties '
          'xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
          'xmlns:dc="http://purl.org/dc/elements/1.1/">$core</cp:coreProperties>',
  });
}

String p(String runs, {String pPr = ''}) =>
    '<w:p>${pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>'}$runs</w:p>';
String r(String text, {String rPr = ''}) =>
    '<w:r>${rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>'}'
    '<w:t xml:space="preserve">$text</w:t></w:r>';
String style(
  String id,
  String name, {
  String? basedOn,
  String pPr = '',
  String rPr = '',
  String type = 'paragraph',
}) =>
    '<w:style w:type="$type" w:styleId="$id"><w:name w:val="$name"/>'
    '${basedOn == null ? '' : '<w:basedOn w:val="$basedOn"/>'}'
    '${pPr.isEmpty ? '' : '<w:pPr>$pPr</w:pPr>'}'
    '${rPr.isEmpty ? '' : '<w:rPr>$rPr</w:rPr>'}</w:style>';

Future<Ingested> run(Uint8List bytes, {String name = 'doc.docx'}) =>
    ingest(const DocxExtractor(), bytes, format: 'docx', fileName: name);

void main() {
  group('drop caps and small caps', () {
    test('a framed drop-cap initial rejoins its word', () async {
      final ing = await run(
        docx(
          p(
                r('T'),
                pPr:
                    '<w:framePr w:dropCap="drop" w:lines="3" w:wrap="around" w:vAnchor="text" w:hAnchor="text"/>',
              ) +
              p(r('he night was cold.')) +
              p(r('Next paragraph.')),
        ),
      );
      expect(ing.texts, ['The night was cold.', 'Next paragraph.']);
    });

    test('margin drop cap with formatting and small caps lead-in', () async {
      final ing = await run(
        docx(
          p(r('I', rPr: '<w:b/>'), pPr: '<w:framePr w:dropCap="margin"/>') +
              p(r('t was', rPr: '<w:smallCaps/>') + r(' a truth.')),
        ),
      );
      expect(ing.texts, ['It was a truth.']);
      expect(ing.blocks.single.rangeBold(0, 1), isTrue);
    });
  });

  group('headings', () {
    const styles = '''
<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:pPr><w:outlineLvl w:val="0"/></w:pPr></w:style>
<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/></w:style>
<w:style w:type="paragraph" w:styleId="ChapterTitle"><w:name w:val="Chapter Title"/><w:basedOn w:val="Heading2"/></w:style>
<w:style w:type="paragraph" w:styleId="Balk3"><w:name w:val="Başlık 3"/></w:style>
<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/></w:style>
<w:style w:type="paragraph" w:styleId="Subtitle"><w:name w:val="Subtitle"/></w:style>
<w:style w:type="paragraph" w:styleId="TOC1"><w:name w:val="toc 1"/></w:style>
<w:style w:type="paragraph" w:styleId="TOCHeading"><w:name w:val="TOC Heading"/><w:basedOn w:val="Heading1"/></w:style>
''';

    test(
      'levels from outline, names, basedOn chains, localized names',
      () async {
        final ing = await run(
          docx(
            p(r('Book'), pPr: '<w:pStyle w:val="Title"/>') +
                p(r('A subtitle'), pPr: '<w:pStyle w:val="Subtitle"/>') +
                p(r('Part One'), pPr: '<w:pStyle w:val="Heading1"/>') +
                p(r('Chapter 1'), pPr: '<w:pStyle w:val="ChapterTitle"/>') +
                p(r('Bölüm'), pPr: '<w:pStyle w:val="Balk3"/>') +
                p(r('Deep'), pPr: '<w:outlineLvl w:val="4"/>') +
                p(
                  r('Body'),
                  pPr: '<w:pStyle w:val="Heading1"/><w:outlineLvl w:val="9"/>',
                ),
            styles: styles,
          ),
        );
        expect(ing.described, [
          'H1 Book',
          'H2 A subtitle',
          'H1 Part One',
          'H2 Chapter 1',
          'H3 Bölüm',
          'H5 Deep',
          'P Body',
        ]);
        expect(ing.extraction.title, 'Book');
        expect(
          ing.tokens.firstWhere((t) => t.text == 'Chapter').headingLevel,
          2,
        );
      },
    );

    test('TOC field results and TOC-styled paragraphs are skipped', () async {
      final ing = await run(
        docx(
          p(r('Contents'), pPr: '<w:pStyle w:val="TOCHeading"/>') +
              '<w:p><w:pPr><w:pStyle w:val="TOC1"/></w:pPr>'
                  '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
                  '<w:r><w:instrText xml:space="preserve"> TOC \\o "1-3" \\h \\z \\u </w:instrText></w:r>'
                  '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
                  '<w:hyperlink w:anchor="_Toc1"><w:r><w:t>Chapter One</w:t></w:r>'
                  '<w:r><w:tab/></w:r>'
                  '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
                  '<w:r><w:instrText> PAGEREF _Toc1 \\h </w:instrText></w:r>'
                  '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
                  '<w:r><w:t>3</w:t></w:r>'
                  '<w:r><w:fldChar w:fldCharType="end"/></w:r></w:hyperlink></w:p>'
                  // A TOC entry styled as Normal still inside the field.
                  '<w:p><w:r><w:t>Chapter Two 9</w:t></w:r></w:p>'
                  '<w:p><w:r><w:fldChar w:fldCharType="end"/></w:r></w:p>' +
              p(r('Chapter One'), pPr: '<w:pStyle w:val="Heading1"/>') +
              p(r('Real text.')),
          styles: styles,
        ),
      );
      expect(ing.described, ['H1 Chapter One', 'P Real text.']);
    });

    test('a TOC content control is skipped', () async {
      final ing = await run(
        docx(
          '<w:sdt><w:sdtPr><w:docPartObj><w:docPartGallery w:val="Table of Contents"/>'
                  '<w:docPartUnique/></w:docPartObj></w:sdtPr><w:sdtContent>' +
              p(r('Contents')) +
              p(r('Chapter 1 ..... 1')) +
              '</w:sdtContent></w:sdt>' +
              '<w:sdt><w:sdtContent>${p(r('Kept control text.'))}</w:sdtContent></w:sdt>',
        ),
      );
      expect(ing.texts, ['Kept control text.']);
    });

    test('INDEX and BIBLIOGRAPHY simple fields are skipped', () async {
      final ing = await run(
        docx(
          p(r('Text.')) +
              '<w:p><w:fldSimple w:instr=" INDEX \\e &quot;\t&quot; "><w:r><w:t>apple, 3</w:t></w:r></w:fldSimple></w:p>'
                  '<w:p><w:fldSimple w:instr="BIBLIOGRAPHY"><w:r><w:t>Smith 2001</w:t></w:r></w:fldSimple></w:p>'
                  '<w:p><w:r><w:t xml:space="preserve">Date: </w:t></w:r><w:fldSimple w:instr="DATE"><w:r><w:t>today</w:t></w:r></w:fldSimple></w:p>',
        ),
      );
      expect(ing.texts, ['Text.', 'Date: today']);
    });
  });

  group('breaks, alignment, quotes', () {
    test('line breaks, page breaks, tabs, centred scene breaks', () async {
      final ing = await run(
        docx(
          p('${r('Roses are red,')}<w:r><w:br/></w:r>${r('violets are blue.')}') +
              p('${r('End of page.')}<w:r><w:br w:type="page"/></w:r>') +
              p(r('* * *'), pPr: '<w:jc w:val="center"/>') +
              p('${r('Name')}<w:r><w:tab/></w:r>${r('Value')}') +
              p(r('A centred dedication.'), pPr: '<w:jc w:val="center"/>'),
        ),
      );
      expect(ing.described, [
        'P Roses are red,\nviolets are blue.',
        'P End of page.',
        'P[b] Name Value',
        'P[c] A centred dedication.',
      ]);
      final tokens = tokensOfParagraph(ing, 'Roses');
      expect(
        tokens.firstWhere((t) => t.text == 'violets').breaksLineBefore,
        isTrue,
      );
    });

    test('quote styles and both-side indentation', () async {
      final ing = await run(
        docx(
          p(r('Styled quote.'), pPr: '<w:pStyle w:val="Quote"/>') +
              p(r('Intense.'), pPr: '<w:pStyle w:val="IntenseQuote"/>') +
              p(
                r('Indented both sides.'),
                pPr: '<w:ind w:left="720" w:right="720"/>',
              ) +
              p(
                r('First-line indent only.'),
                pPr: '<w:ind w:firstLine="720"/>',
              ) +
              p(r('Custom based on Quote.'), pPr: '<w:pStyle w:val="Epi"/>'),
          styles:
              style('Quote', 'Quote') +
              style('IntenseQuote', 'Intense Quote') +
              style('Epi', 'My Epigraph', basedOn: 'Quote'),
        ),
      );
      expect(ing.described, [
        'P[q] Styled quote.',
        'P[q] Intense.',
        'P[q] Indented both sides.',
        'P First-line indent only.',
        'P[q] Custom based on Quote.',
      ]);
      expect(tokensOfParagraph(ing, 'Styled').first.isBlockquote, isTrue);
    });

    test('RTL paragraphs keep their logical text', () async {
      final ing = await run(
        docx(
          p(
            '<w:r><w:rPr><w:rtl/></w:rPr><w:t>שלום עולם</w:t></w:r>',
            pPr: '<w:bidi/>',
          ),
        ),
      );
      expect(ing.texts, ['שלום עולם']);
    });
  });

  group('lists', () {
    const numbering = '''
<w:abstractNum w:abstractNumId="0">
  <w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1."/></w:lvl>
  <w:lvl w:ilvl="1"><w:start w:val="1"/><w:numFmt w:val="lowerLetter"/><w:lvlText w:val="%2)"/></w:lvl>
  <w:lvl w:ilvl="2"><w:start w:val="1"/><w:numFmt w:val="decimal"/><w:lvlText w:val="%1.%2.%3"/></w:lvl>
</w:abstractNum>
<w:abstractNum w:abstractNumId="1">
  <w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/><w:lvlText w:val="&#61623;"/></w:lvl>
</w:abstractNum>
<w:abstractNum w:abstractNumId="2">
  <w:lvl w:ilvl="0"><w:start w:val="4"/><w:numFmt w:val="upperRoman"/><w:lvlText w:val="%1."/></w:lvl>
</w:abstractNum>
<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>
<w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>
<w:num w:numId="3"><w:abstractNumId w:val="2"/></w:num>
<w:num w:numId="4"><w:abstractNumId w:val="0"/><w:lvlOverride w:ilvl="0"><w:startOverride w:val="1"/></w:lvlOverride></w:num>
''';
    String item(String text, String numId, [int ilvl = 0]) => p(
      r(text),
      pPr:
          '<w:numPr><w:ilvl w:val="$ilvl"/><w:numId w:val="$numId"/></w:numPr>',
    );

    test('decimal, letters, multi-level, bullets, roman, restart', () async {
      final ing = await run(
        docx(
          item('one', '1') +
              item('sub a', '1', 1) +
              item('sub b', '1', 1) +
              item('deep', '1', 2) +
              item('two', '1') +
              item('sub again', '1', 1) +
              item('bullet', '2') +
              item('roman', '3') +
              item('roman next', '3') +
              item('restarted', '4') +
              item('continues', '4') +
              p(r('No list.'), pPr: '<w:numPr><w:numId w:val="0"/></w:numPr>'),
          numbering: numbering,
        ),
      );
      expect(ing.texts, [
        '1. one',
        'a) sub a',
        'b) sub b',
        '1.b.1 deep', // %2 renders in level 2's own format
        '2. two',
        'a) sub again',
        '• bullet',
        'IV. roman',
        'V. roman next',
        '1. restarted',
        '2. continues',
        'No list.',
      ]);
    });

    test('a list without numbering.xml falls back to bullets', () async {
      final ing = await run(docx(item('thing', '7')));
      expect(ing.texts, ['• thing']);
    });

    test('numbering from a style (numbered headings)', () async {
      final ing = await run(
        docx(
          p(r('Intro'), pPr: '<w:pStyle w:val="H1"/>') +
              p(r('Body')) +
              p(r('Method'), pPr: '<w:pStyle w:val="H1"/>'),
          styles: style(
            'H1',
            'heading 1',
            pPr: '<w:numPr><w:numId w:val="1"/></w:numPr>',
          ),
          numbering: numbering,
        ),
      );
      expect(ing.described, ['H1 1. Intro', 'P Body', 'H1 2. Method']);
    });
  });

  group('tables, text boxes, notes, hidden and deleted text', () {
    test('table rows become paragraphs with cells joined', () async {
      String cell(String t) => '<w:tc>${p(r(t))}</w:tc>';
      final ing = await run(
        docx(
          '<w:tbl><w:tr>${cell('Name')}${cell('Born')}</w:tr>'
          '<w:tr>${cell('Ada')}${cell('1815')}</w:tr>'
          '<w:tr>${cell('Merged')}<w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc></w:tr></w:tbl>',
        ),
      );
      expect(ing.texts, ['Name — Born', 'Ada — 1815', 'Merged']);
    });

    test('a one-column layout table reads as normal paragraphs', () async {
      final ing = await run(
        docx(
          '<w:tbl><w:tr><w:tc>${p(r('Boxed para one.'))}${p(r('Boxed para two.'))}</w:tc></w:tr></w:tbl>',
        ),
      );
      expect(ing.texts, ['Boxed para one.', 'Boxed para two.']);
    });

    test('text boxes once, after their anchor; not from VML fallback', () async {
      final ing = await run(
        docx(
          p(
                r('Anchor text.') +
                    '<w:r><mc:AlternateContent><mc:Choice Requires="wps">'
                        '<w:drawing><wp:anchor><a:graphic><a:graphicData>'
                        '<wps:wsp><wps:txbx><w:txbxContent>${p(r('In the box.'))}</w:txbxContent></wps:txbx></wps:wsp>'
                        '</a:graphicData></a:graphic></wp:anchor></w:drawing></mc:Choice>'
                        '<mc:Fallback><w:pict><v:shape><v:textbox><w:txbxContent>${p(r('In the box.'))}</w:txbxContent></v:textbox></v:shape></w:pict></mc:Fallback>'
                        '</mc:AlternateContent></w:r>',
              ) +
              p(r('After.')),
        ),
      );
      expect(ing.texts, ['Anchor text.', 'In the box.', 'After.']);
    });

    test('notes, comments, deletions, hidden text and field codes', () async {
      final ing = await run(
        docx(
          '<w:p>'
          '${r('Visible')}'
          '<w:r><w:rPr><w:vertAlign w:val="superscript"/></w:rPr><w:footnoteReference w:id="1"/></w:r>'
          '<w:r><w:endnoteReference w:id="2"/></w:r>'
          '<w:r><w:footnoteReference w:customMarkFollows="1" w:id="3"/><w:t>*</w:t></w:r>'
          '<w:commentRangeStart w:id="0"/>${r(' text')}<w:commentRangeEnd w:id="0"/>'
          '<w:r><w:commentReference w:id="0"/></w:r>'
          '<w:del w:id="5"><w:r><w:delText> deleted</w:delText></w:r></w:del>'
          '<w:ins w:id="6"><w:r><w:t xml:space="preserve"> inserted</w:t></w:r></w:ins>'
          '<w:r><w:rPr><w:vanish/></w:rPr><w:t> hidden</w:t></w:r>'
          '<w:r><w:fldChar w:fldCharType="begin"/></w:r>'
          '<w:r><w:instrText> HYPERLINK "http://x" </w:instrText></w:r>'
          '<w:r><w:fldChar w:fldCharType="separate"/></w:r>'
          '<w:r><w:t xml:space="preserve"> link</w:t></w:r>'
          '<w:r><w:fldChar w:fldCharType="end"/></w:r>'
          '<w:smartTag><w:r><w:t xml:space="preserve"> tag</w:t></w:r></w:smartTag>'
          '<w:hyperlink r:id="rId9" xmlns:r="x"><w:r><w:t xml:space="preserve"> here</w:t></w:r></w:hyperlink>'
          '${r('.')}'
          '</w:p>',
        ),
      );
      expect(ing.texts, ['Visible text inserted link tag here.']);
    });

    test('hidden via character style; bold/italic via styles', () async {
      final ing = await run(
        docx(
          p(
            r('Shown ') +
                r('secret ', rPr: '<w:rStyle w:val="Hid"/>') +
                r('emph', rPr: '<w:rStyle w:val="Emphasis"/>') +
                r(' plain', rPr: '<w:i w:val="0"/>'),
          ),
          styles:
              style('Hid', 'Hidden', type: 'character', rPr: '<w:vanish/>') +
              style('Emphasis', 'Emphasis', type: 'character', rPr: '<w:i/>'),
        ),
      );
      final b = ing.blocks.single;
      expect(b.text, 'Shown emph plain');
      expect(b.rangeItalic(6, 10), isTrue);
      expect(b.rangeItalic(11, 16), isFalse);
    });

    test('symbols map to Unicode', () async {
      final ing = await run(
        docx(
          p(
            '${r('Tick')}<w:r><w:sym w:font="Wingdings" w:char="F0FC"/></w:r>'
            '${r(' pi ')}<w:r><w:sym w:font="Symbol" w:char="F070"/></w:r>'
            '${r(' bullet ')}<w:r><w:sym w:font="Symbol" w:char="F0B7"/></w:r>',
          ),
        ),
      );
      expect(ing.texts.single, 'Tick✓ pi π bullet •');
    });
  });

  group('robustness', () {
    test('strict OOXML namespace', () async {
      final ing = await run(
        docx(
          p(r('Strict heading'), pPr: '<w:pStyle w:val="Heading1"/>') +
              p(r('Strict body.')),
          ns: _wS,
          styles: style('Heading1', 'heading 1'),
        ),
      );
      expect(ing.described, ['H1 Strict heading', 'P Strict body.']);
    });

    test('missing styles.xml still finds Heading/Title style ids', () async {
      final ing = await run(
        docx(
          p(r('Title text'), pPr: '<w:pStyle w:val="Heading2"/>') + p(r('x')),
        ),
      );
      expect(ing.described.first, 'H2 Title text');
    });

    test('main part located through package relationships', () async {
      final ing = await run(
        docx(
          p(r('Found it.')),
          documentPath: 'word/document2.xml',
          withRels: true,
        ),
        name: 'template.dotx',
      );
      expect(ing.texts, ['Found it.']);
    });

    test('core properties give title and author', () async {
      final ing = await run(
        docx(
          p(r('Body.')),
          core:
              '<dc:title>Real Title</dc:title><dc:creator>A. Author</dc:creator>',
        ),
      );
      expect(ing.extraction.title, 'Real Title');
      expect(ing.extraction.author, 'A. Author');
    });

    test('"Microsoft Word - x.doc" titles are ignored', () async {
      final ing = await run(
        docx(
          p(r('Body.')),
          core: '<dc:title>Microsoft Word - draft.doc</dc:title>',
        ),
        name: 'My_Book.docm',
      );
      expect(ing.extraction.title, 'My Book');
    });

    test('a corrupt zip is an extraction error', () {
      expect(
        () => const DocxExtractor().extract(
          Uint8List.fromList([1, 2, 3]),
          fileName: 'x.docx',
        ),
        throwsA(isA<ExtractionException>()),
      );
    });

    test('a huge document extracts in linear time', () async {
      final para = p(
        r('Lorem ipsum dolor sit amet, ', rPr: '<w:i/>') +
            r('consectetur adipiscing elit.'),
      );
      final sw = Stopwatch()..start();
      final ing = await run(docx(para * 30000));
      sw.stop();
      expect(ing.blocks.length, 30000);
      expect(sw.elapsedMilliseconds, lessThan(20000));
    });
  });
}
