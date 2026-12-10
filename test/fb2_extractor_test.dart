import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/fb2_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/text_decoding.dart';

import 'helpers/ingest_harness.dart';

String fb2(String bodies, {String encoding = 'UTF-8', String extraInfo = ''}) =>
    '<?xml version="1.0" encoding="$encoding"?>\n'
    '<FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" '
    'xmlns:l="http://www.w3.org/1999/xlink">'
    '<description><title-info><genre>prose</genre>'
    '<author><first-name>Lev</first-name><middle-name>N.</middle-name>'
    '<last-name>Tolstoy</last-name></author>'
    '<author><nickname>Anon</nickname></author>'
    '<book-title>War and Peace</book-title>'
    '<annotation><p>An epic.</p></annotation><lang>ru</lang>$extraInfo'
    '</title-info><publish-info><publisher>Pub House</publisher></publish-info>'
    '</description>$bodies</FictionBook>';

Future<Ingested> run(Uint8List bytes, {String name = 'book.fb2'}) =>
    ingest(const Fb2Extractor(), bytes, format: 'fb2', fileName: name);

void main() {
  const book = '''
<body>
  <title><p>War and Peace</p><p>Volume One</p></title>
  <epigraph><p>Well, Prince...</p><text-author>Anna Pavlovna</text-author></epigraph>
  <section>
    <title><p>Part One</p></title>
    <section>
      <title><p>Chapter I</p></title>
      <p>It was in July, <emphasis>1805</emphasis>, and <strong>Anna</strong>
        spoke.<a l:href="#n1" type="note">[1]</a></p>
      <empty-line/>
      <p>After the break.</p>
      <subtitle>* * *</subtitle>
      <p>A new scene.<a l:href="#n2">2</a></p>
      <subtitle>A Letter</subtitle>
      <cite><p>Dear friend,</p><text-author>Julie</text-author></cite>
      <poem>
        <title><p>Song</p></title>
        <stanza><v>The first line,</v><v>the second line;</v></stanza>
        <stanza><v>Another stanza</v><v>ends here.</v></stanza>
        <text-author>Anon</text-author>
      </poem>
      <table><tr><th>Name</th><th>Rank</th></tr><tr><td>Pierre</td><td>Count</td></tr></table>
      <p>Nbsp&nbsp;and&mdash;dash &amp; more.</p>
    </section>
  </section>
</body>
<body name="notes">
  <title><p>Notes</p></title>
  <section id="n1"><title><p>1</p></title><p>A footnote.</p></section>
  <section id="n2"><title><p>2</p></title><p>Another.</p></section>
</body>
<binary id="cover.jpg" content-type="image/jpeg">/9j/4AAQ</binary>
''';

  test('structure: headings, epigraph, scene breaks, verse, cite', () async {
    final ing = await run(utf8Bytes(fb2(book)));
    expect(ing.described, [
      'H1 War and Peace\nVolume One',
      'P[q c] Well, Prince...',
      'P[q c] Anna Pavlovna',
      'H1 Part One',
      'H2 Chapter I',
      'P It was in July, 1805, and Anna spoke.',
      'P[b] After the break.',
      'P[b] A new scene.',
      'H3 A Letter',
      'P[q] Dear friend,',
      'P[q] Julie',
      'H3[c] Song',
      'P The first line,\nthe second line;',
      'P Another stanza\nends here.',
      'P Anon',
      'P Name — Rank',
      'P Pierre — Count',
      'P Nbsp and—dash & more.',
    ]);
    final para = ing.blocks[5];
    expect(para.rangeItalic(17, 21), isTrue);
    expect(para.rangeBold(27, 31), isTrue);
    final verse = tokensOfParagraph(ing, 'The first');
    expect(verse.firstWhere((t) => t.text == 'the').breaksLineBefore, isTrue);
    expect(ing.blocks.any((b) => b.text.contains('footnote')), isFalse);
  });

  test('metadata: title, authors, language, publisher, annotation', () async {
    final ing = await run(utf8Bytes(fb2(book)));
    final x = ing.extraction;
    expect(x.title, 'War and Peace');
    expect(x.author, 'Lev N. Tolstoy, Anon');
    expect(x.language, 'ru');
    expect(x.publisher, 'Pub House');
    expect(x.description, 'An epic.');
  });

  test('cover image from coverpage binary', () async {
    final ing = await run(
      utf8Bytes(
        fb2(
          '<body><section><p>Text.</p></section></body>'
          '<binary id="c.jpg" content-type="image/jpeg">AAEC</binary>',
          extraInfo: '<coverpage><image l:href="#c.jpg"/></coverpage>',
        ),
      ),
    );
    expect(ing.extraction.coverBytes, [0, 1, 2]);
  });

  test('windows-1251 declared in the XML prolog', () async {
    final source = fb2(
      '<body><section><title><p>Глава первая</p></title>'
      '<p>Ещё одна строка.</p></section></body>',
      encoding: 'windows-1251',
    );
    final reverse = <int, int>{};
    for (var b = 0x80; b < 0x100; b++) {
      reverse[decodeSingleByte([b], 'cp1251').codeUnitAt(0)] = b;
    }
    final bytes = Uint8List.fromList([
      for (final u in source.codeUnits) u < 0x80 ? u : reverse[u]!,
    ]);
    final ing = await run(bytes);
    expect(ing.texts, ['Глава первая', 'Ещё одна строка.']);
  });

  test('.fb2.zip archives', () async {
    final zipped = zipOf({
      'book.fb2': fb2('<body><section><p>Zipped text.</p></section></body>'),
    });
    final ing = await run(zipped, name: 'book.fb2.zip');
    expect(ing.texts, ['Zipped text.']);
  });

  test('bare ampersands are repaired', () async {
    final ing = await run(
      utf8Bytes(fb2('<body><section><p>Salt & pepper.</p></section></body>')),
    );
    expect(ing.texts, ['Salt & pepper.']);
  });

  test('not FictionBook → extraction error', () {
    expect(
      () => const Fb2Extractor().extract(
        Uint8List.fromList(utf8.encode('<html><body/></html>')),
        fileName: 'x.fb2',
      ),
      throwsA(isA<ExtractionException>()),
    );
  });
}
