import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/rtf_extractor.dart';

import 'helpers/ingest_harness.dart';

Future<Ingested> rtf(String source) => ingest(
  const RtfExtractor(),
  Uint8List.fromList(latin1.encode(source)),
  format: 'rtf',
);

const _header =
    r'{\rtf1\ansi\ansicpg1252\deff0'
    r'{\fonttbl{\f0\froman\fcharset0 Times New Roman;}{\f1\fnil\fcharset2 Symbol;}'
    r'{\f2\fswiss\fcharset204 Arial Cyr;}}'
    r'{\colortbl;\red0\green0\blue0;}'
    r'{\stylesheet{\ql Normal;}{\s1\ql\outlinelevel0 heading 1;}'
    r'{\s2\sbasedon1 Chapter Head;}{\s3 Quote;}{\s4 Title;}'
    r'{\*\cs10 \additive Default Paragraph Font;}}'
    r'{\info{\title The RTF Book}{\author Jane Writer}{\operator someone}'
    r'{\creatim\yr2020\mo1\dy1}}'
    '\n';

void main() {
  test('paragraphs, line breaks, tabs, bold/italic spans', () async {
    final ing = await rtf(
      '$_header'
      r'\pard Plain {\b bold} and {\i italic}\i0  text.\par'
      r'\pard Roses are red,\line violets are blue.\par'
      r'\pard Name\tab Value\par}',
    );
    expect(ing.texts, [
      'Plain bold and italic text.',
      'Roses are red,\nviolets are blue.',
      'Name Value',
    ]);
    final b = ing.blocks.first;
    expect(b.rangeBold(6, 10), isTrue);
    expect(b.rangeItalic(15, 21), isTrue);
    expect(b.rangeItalic(22, 26), isFalse);
    expect(ing.extraction.title, 'The RTF Book');
    expect(ing.extraction.author, 'Jane Writer');
  });

  test('headings via outline level and stylesheet names', () async {
    final ing = await rtf(
      '$_header'
      r'\pard\s4 The Title\par'
      r'\pard\s1 Part One\par'
      r'\pard\s2 Chapter One\par'
      r'\pard\outlinelevel2 Deep\par'
      r'\pard\s3 Quoted text.\par'
      r'\pard\li720\ri720 Indented both.\par'
      r'\pard\qc A centred line.\par'
      r'\pard Body.\par}',
    );
    expect(ing.described, [
      'H1 The Title',
      'H1 Part One',
      'H1 Chapter One',
      'H3 Deep',
      'P[q] Quoted text.',
      'P[q] Indented both.',
      'P[c] A centred line.',
      'P Body.',
    ]);
  });

  test('unicode with \\uc fallback, hex in the ANSI code page', () async {
    final ing = await rtf(
      r'{\rtf1\ansi\ansicpg1254\uc1 '
      r"Caf\'e9 \u351?ey \u-1?x \u1046?a \uc2\u8364\'80\'80 euro "
      r"I\'fe\'fdk\par}",
    );
    // \'e9 in cp1254 is é; \'fe\'fd are ş ı.
    expect(ing.texts.single, 'Café şey \u{FFFF}x Жa € euro Işık');
  });

  test('Cyrillic via font charset 204 and via \\ansicpg1251', () async {
    final viaFont = await rtf(
      '$_header'
      r"\pard\f2 \'cf\'f0\'e8\'e2\'e5\'f2\par}",
    );
    expect(viaFont.texts.single, 'Привет');
    final viaCodePage = await rtf(r"{\rtf1\ansi\ansicpg1251 \'cc\'e8\'f0\par}");
    expect(viaCodePage.texts.single, 'Мир');
  });

  test('symbol-font list labels and \\listtext', () async {
    final ing = await rtf(
      '$_header'
      r"{\listtext\pard\plain\f1 \'b7\tab}\pard\ls1 First item.\par"
      r"{\pntext\f0 1.\tab}\pard Numbered.\par}",
    );
    expect(ing.texts, ['• First item.', '1. Numbered.']);
  });

  test(
    'skipped: pictures with \\bin, footnotes, headers, fields, hidden',
    () async {
      final ing = await rtf(
        '$_header'
        r'{\header\pard Running head\par}'
        r'\pard Text'
        r'{\super\chftn}{\footnote\pard\plain{\super\chftn} A note.}'
        r' with {\v hidden }'
        r'{\*\bkmkstart b1}{\*\bkmkend b1}'
        r'{\field{\*\fldinst {HYPERLINK "http://x"}}{\fldrslt {\ul a link}}}'
        r'{\pict\wmetafile8\picw10\pich10 0a0b0c}'
        r'{\*\shppict{\pict\pngblip\bin4 {}{}}}' // binary braces
        r'{\nonshppict{\pict 00}}'
        r'{\*\unknowndest secret}'
        r' {\object\objemb{\*\objdata 0102}{\result\pard shown result}}'
        ' end.\\par'
        r'{\field{\*\fldinst TOC \\o "1-3"}{\fldrslt Chapter 1\tab 3\par}}'
        r'\pard After.\par}',
      );
      expect(ing.texts, ['Text with a link shown result end.', 'After.']);
    },
  );

  test('tables: one paragraph per row', () async {
    final ing = await rtf(
      r'{\rtf1\ansi '
      r'\trowd\cellx1000\cellx2000'
      r'\pard\intbl Name\cell Born\cell\row'
      r'\trowd\cellx1000\cellx2000'
      r'\pard\intbl Ada\cell 1815\cell\row'
      r'\pard After table.\par}',
    );
    expect(ing.texts, ['Name — Born', 'Ada — 1815', 'After table.']);
  });

  test(
    '\\u8232 (Unicode line separator, as TextEdit writes) is a break',
    () async {
      final ing = await rtf(
        r'{\rtf1\ansi \pard Once upon a midnight,\uc0\u8232 Over many a volume.\par}',
      );
      expect(ing.texts.single, 'Once upon a midnight,\nOver many a volume.');
    },
  );

  test('scene break ornament → breakBefore', () async {
    final ing = await rtf(
      r'{\rtf1\ansi \pard One.\par\pard\qc * * *\par\pard Two.\par}',
    );
    expect(ing.described, ['P One.', 'P[b] Two.']);
  });

  test('escaped braces and backslashes; special characters', () async {
    final ing = await rtf(
      r'{\rtf1\ansi \pard a \{b\} c\\d \emdash \ldblquote q\rdblquote\~x\_y\par}',
    );
    expect(ing.texts.single, 'a {b} c\\d —“q” x-y');
  });

  test('not RTF → extraction error', () {
    expect(
      () => const RtfExtractor().extract(
        Uint8List.fromList(utf8.encode('hello')),
        fileName: 'x.rtf',
      ),
      throwsA(isA<ExtractionException>()),
    );
  });

  test('large document in linear time', () async {
    final body = StringBuffer(r'{\rtf1\ansi ');
    for (var i = 0; i < 20000; i++) {
      body.write(r'\pard Some {\i styled} text here.\par ');
    }
    body.write('}');
    final sw = Stopwatch()..start();
    final ing = await rtf(body.toString());
    expect(ing.blocks.length, 20000);
    expect(sw.elapsedMilliseconds, lessThan(15000));
  });
}
