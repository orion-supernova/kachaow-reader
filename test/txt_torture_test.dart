import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/text_decoding.dart';
import 'package:kachaow_reader/ingestion/extractors/txt_extractor.dart';

import 'helpers/ingest_harness.dart';

Future<Ingested> txt(String source) =>
    ingest(const TxtExtractor(), utf8Bytes(source), format: 'txt');

void main() {
  group('Project Gutenberg wrapper', () {
    const book = '''
The Project Gutenberg eBook of A Tiny Tale

This ebook is for the use of anyone anywhere in the United States and
most other parts of the world at no cost and with almost no restrictions
whatsoever.

Title: A Tiny Tale

Author: Ada Example

Language: English

*** START OF THE PROJECT GUTENBERG EBOOK A TINY TALE ***

Produced by Volunteers at the Online Distributed Proofreading Team.




CHAPTER I.

The Beginning


It was a dark and stormy night, and the rain fell in torrents
except at occasional intervals, when it was checked by a violent gust.

[Illustration]

She said it was _very_ late.




CHAPTER II.


Morning came.

*** END OF THE PROJECT GUTENBERG EBOOK A TINY TALE ***

Section 1. General Terms of Use and Redistributing Project Gutenberg
electronic works. By reading or using any part of this work you agree.
''';

    test('header, credits, illustrations and licence are stripped', () async {
      final ing = await txt(book);
      expect(ing.described, [
        'H1 CHAPTER I.\nThe Beginning',
        'P It was a dark and stormy night, and the rain fell in torrents '
            'except at occasional intervals, when it was checked by a '
            'violent gust.',
        'P She said it was very late.',
        'H1 CHAPTER II.',
        'P Morning came.',
      ]);
      expect(ing.extraction.title, 'A Tiny Tale');
      expect(ing.extraction.author, 'Ada Example');
      expect(ing.extraction.language, 'English');
    });

    test('_underscore_ emphasis becomes italic', () async {
      final ing = await txt(book);
      final para = ing.blocks.firstWhere((b) => b.text.startsWith('She'));
      final start = para.text.indexOf('very');
      expect(para.rangeItalic(start, start + 4), isTrue);
      expect(para.rangeItalic(0, 3), isFalse);
    });

    test('heading tokens carry the level and a line break', () async {
      final ing = await txt(book);
      final heading = tokensOfParagraph(ing, 'CHAPTER I.');
      expect(heading.every((t) => t.isHeading && t.headingLevel == 1), isTrue);
      expect(
        heading.firstWhere((t) => t.text == 'The').breaksLineBefore,
        isTrue,
      );
    });
  });

  test('old-style Gutenberg footer ("End of the Project Gutenberg")', () async {
    final ing = await txt('''
*** START OF THIS PROJECT GUTENBERG EBOOK X ***

Real text.

End of the Project Gutenberg EBook of X, by Y

*** END OF THIS PROJECT GUTENBERG EBOOK X ***
''');
    expect(ing.texts, ['Real text.']);
  });

  test('a book that merely mentions Gutenberg is untouched', () async {
    final ing = await txt('I read it on Project Gutenberg.\n');
    expect(ing.texts, ['I read it on Project Gutenberg.']);
  });

  group('scene breaks', () {
    for (final marker in [
      '* * *',
      '*       *       *       *       *',
      '#',
      '~',
      '⁂',
      '* * * * *',
      '----------',
    ]) {
      test('"$marker" → breakBefore on the next paragraph', () async {
        final ing = await txt(
          'First scene ends here.\n\n        $marker\n\nSecond scene.\n',
        );
        expect(ing.described, [
          'P First scene ends here.',
          'P[b] Second scene.',
        ]);
        expect(ing.tokens.last.hasSectionBreakBefore, isFalse);
        expect(
          tokensOfParagraph(ing, 'Second').first.hasSectionBreakBefore,
          isTrue,
        );
      });
    }

    test('a cluster of 3+ blank lines is a break where it is rare', () async {
      final ing = await txt(
        'One.\n\nTwo.\n\nThree is longer than one line of text here.\n\n\n\n'
        'Four starts a new scene.\n\nFive.\n',
      );
      expect(ing.described, [
        'P One.',
        'P Two.',
        'P Three is longer than one line of text here.',
        'P[b] Four starts a new scene.',
        'P Five.',
      ]);
    });

    test('form feed is a page break', () async {
      final ing = await txt('Page one text.\n\fPage two text.\n');
      expect(ing.described, ['P Page one text.', 'P[b] Page two text.']);
    });

    test('a break before a heading is implied by the heading', () async {
      final ing = await txt('End.\n\n* * *\n\nCHAPTER 2\n\nStart.\n');
      expect(ing.described, ['P End.', 'H1 CHAPTER 2', 'P Start.']);
    });
  });

  group('headings', () {
    test('setext underlines give levels', () async {
      final ing = await txt(
        'The Title\n=========\n\nPart text.\n\nA Section\n---------\n\n'
        'More text.\n',
      );
      expect(ing.described, [
        'H1 The Title',
        'P Part text.',
        'H2 A Section',
        'P More text.',
      ]);
    });

    test('parts and chapters nest', () async {
      final ing = await txt(
        'BOOK ONE\n\nCHAPTER I\n\nText one.\n\nCHAPTER II\n\nText two.\n\n'
        'PART THE SECOND\n\nPrologue\n\nText three.\n',
      );
      expect(ing.described, [
        'H1 BOOK ONE',
        'H2 CHAPTER I',
        'P Text one.',
        'H2 CHAPTER II',
        'P Text two.',
        'H1 PART THE SECOND',
        'H2 Prologue',
        'P Text three.',
      ]);
    });

    test('chapter line glued to its first paragraph', () async {
      final ing = await txt(
        'Chapter 3\nThe rain had stopped by the time we reached the old\n'
        'house on the hill, and nobody was waiting for us there.\n',
      );
      expect(ing.described, [
        'H1 Chapter 3',
        'P The rain had stopped by the time we reached the old house on '
            'the hill, and nobody was waiting for us there.',
      ]);
    });

    test('Turkish ordinal chapters', () async {
      final ing = await txt('BİRİNCİ BÖLÜM\n\nMetin burada.\n');
      expect(ing.described.first, 'H1 BİRİNCİ BÖLÜM');
    });

    test('bare Roman numerals are headings only when they recur', () async {
      final ing = await txt('I.\n\nOne.\n\nII.\n\nTwo.\n\nIII.\n\nThree.\n');
      expect(
        ing.blocks
            .where((b) => b.text.endsWith('.') && b.level == 1)
            .map((b) => b.text),
        ['I.', 'II.', 'III.'],
      );
      final single = await txt('I.\n\nOne.\n');
      expect(single.described, ['P I.', 'P One.']);
    });

    test('a sentence starting "Chapter" is not a heading', () async {
      final ing = await txt(
        'Chapter one of my life was dull and I would rather not discuss it '
        'with anyone at all.\n',
      );
      expect(ing.described.single, startsWith('P Chapter one'));
    });

    test('a contents list is not mistaken for headings', () async {
      final ing = await txt(
        'CONTENTS\n\nChapter I. The Start\nChapter II. The Middle\n'
        'Chapter III. The End\n\nText.\n',
      );
      expect(ing.blocks.where((b) => b.text.startsWith('Chapter II')), isEmpty);
    });
  });

  group('furniture', () {
    test(
      'multi-line illustration captions with nested brackets vanish',
      () async {
        final ing = await txt('''
The end of a paragraph.

[Illustration:

                 GEORGE ALLEN
                  PUBLISHER

                 [Copyright 1894.]
                                   ]

The next paragraph.
''');
        expect(ing.described, [
          'P The end of a paragraph.',
          'P The next paragraph.',
        ]);
      },
    );

    test('a printed list of contents with page numbers is dropped', () async {
      final ing = await txt('''
Preface text.

GEORGE SAINTSBURY.

CONTENTS

Frontispiece                     iv

Heading to Chapter I.             1

"He came down to see the place"   2

CHAPTER I.

It is a truth universally acknowledged.
''');
      expect(ing.described, [
        'P Preface text.',
        'P GEORGE SAINTSBURY.',
        'H1 CHAPTER I.',
        'P It is a truth universally acknowledged.',
      ]);
    });

    test(
      'long-lined verse (end-stopped, capitalised) keeps its lines',
      () async {
        final ing = await txt('''
  Once upon a midnight dreary, while I pondered, weak and weary,
  Over many a quaint and curious volume of forgotten lore—
  While I nodded, nearly napping, suddenly there came a tapping,
  As of some one gently rapping, rapping at my chamber door.
  “’Tis some visiter,” I muttered, “tapping at my chamber door—
                                     Only this and nothing more.”
''');
        expect(ing.blocks.single.text.split('\n'), hasLength(6));
      },
    );
  });

  group('verse and layout', () {
    test('indented verse inside prose keeps its lines', () async {
      final ing = await txt('''
He quoted the old rhyme to us as we walked along the river bank in the
evening light, and we listened.

    Tyger Tyger, burning bright,
    In the forests of the night;
    What immortal hand or eye,
    Could frame thy fearful symmetry?

Then he fell silent for a long while and did not speak to us again until
we had reached the bridge.
''');
      expect(
        ing.described[1],
        'P[q] Tyger Tyger, burning bright,\nIn the forests of the night;\n'
        'What immortal hand or eye,\nCould frame thy fearful symmetry?',
      );
      final verse = tokensOfParagraph(ing, 'Tyger');
      expect(verse.where((t) => t.breaksLineBefore).map((t) => t.text), [
        'In',
        'What',
        'Could',
      ]);
      expect(verse.every((t) => t.isBlockquote), isTrue);
      expect(ing.blocks.length, 3);
    });

    test('a poem in a poetry file (no prose to compare) keeps lines', () async {
      final ing = await txt(
        'Because I could not stop for Death,\nHe kindly stopped for me;\n'
        'The carriage held but just ourselves\nAnd Immortality.\n\n'
        'We slowly drove, he knew no haste,\nAnd I had put away\n'
        'My labor, and my leisure too,\nFor his civility.\n',
      );
      expect(ing.blocks.length, 2);
      expect(ing.blocks.first.text.split('\n'), hasLength(4));
      expect(ing.blocks.first.quote, isFalse);
    });

    test('hard-wrapped prose is merged, not mistaken for verse', () async {
      final ing = await txt(
        'the quick brown fox jumps over the lazy dog and keeps on running\n'
        'through the fields until it reaches the edge of the dark forest\n'
        'where it finally stops.\n',
      );
      expect(ing.blocks.single.text, isNot(contains('\n')));
    });

    test('a letter sign-off keeps its line break', () async {
      final ing = await txt(
        'I remain, as ever, your most humble servant in all things that '
        'matter to us both.\n\nYours faithfully,\nJ. Smith\n',
      );
      expect(ing.blocks.last.text, 'Yours faithfully,\nJ. Smith');
    });

    test('centred title page lines', () async {
      final ing = await txt('''
                              A TINY TALE

                                  by

                              ADA EXAMPLE

This is where the story really begins, with a line long enough to set
the wrap column for the whole of this little text file of ours.
''');
      expect(ing.described.take(3), [
        'P[c] A TINY TALE',
        'P[c] by',
        'P[c] ADA EXAMPLE',
      ]);
    });

    test('one paragraph per line (no wrapping) splits on every line', () async {
      final long = 'word ' * 40;
      final ing = await txt(
        '${long}one.\n${long}two.\nChapter 9\n${long}three.\n',
      );
      expect(ing.blocks.length, 4);
      expect(ing.described[2], 'H1 Chapter 9');
    });

    test('CRLF and CR line endings', () async {
      final crlf = await txt('One line.\r\n\r\nTwo line.\r\n');
      expect(crlf.texts, ['One line.', 'Two line.']);
      final cr = await txt('One line.\r\rTwo line.\r');
      expect(cr.texts, ['One line.', 'Two line.']);
    });
  });

  group('encodings', () {
    Future<List<String>> texts(List<int> bytes) async => (await ingest(
      const TxtExtractor(),
      Uint8List.fromList(bytes),
      format: 'txt',
    )).texts;

    test('UTF-16LE without a BOM', () async {
      final bytes = <int>[];
      for (final u in 'Plain words in UTF-16.\n'.codeUnits) {
        bytes
          ..add(u & 0xFF)
          ..add(u >> 8);
      }
      expect(await texts(bytes), ['Plain words in UTF-16.']);
    });

    test('Windows-1250 Polish', () {
      // "Zażółć gęślą jaźń" in cp1250.
      final bytes = Uint8List.fromList([
        0x5A, 0x61, 0xBF, 0xF3, 0xB3, 0xE6, 0x20, //
        0x67, 0xEA, 0x9C, 0x6C, 0xB9, 0x20, //
        0x6A, 0x61, 0x9F, 0xF1,
      ]);
      expect(decodeTextBytes(bytes), 'Zażółć gęślą jaźń');
    });

    test('Windows-1250 Czech', () {
      final text = 'Příliš žluťoučký kůň úpěl ďábelské ódy';
      final bytes = _encode(text, 'cp1250');
      expect(decodeTextBytes(bytes), text);
    });

    test('Windows-1251 and KOI8-R Russian', () {
      const text = 'Война и мир. Ещё одна глава о жизни.';
      expect(decodeTextBytes(_encode(text, 'cp1251')), text);
      expect(decodeTextBytes(_encode(text, 'koi8r')), text);
      expect(decodeTextBytes(_encode(text, 'cp866')), text);
    });

    test('Windows-1253 Greek', () {
      const text = 'Η Ιλιάδα και η Οδύσσεια του Ομήρου.';
      expect(decodeTextBytes(_encode(text, 'cp1253')), text);
    });

    test('Mac OS Roman French', () {
      const text = 'Le café était très bon, à mon avis.';
      expect(decodeTextBytes(_encode(text, 'macroman')), text);
    });

    test('Windows-1252 German and Spanish stay 1252', () {
      const de = 'Größere Übungen für Äpfel und Öl.';
      expect(decodeTextBytes(_encode(de, 'cp1252')), de);
      const es = '¿Qué pasó? ¡Mañana será otro día!';
      expect(decodeTextBytes(_encode(es, 'cp1252')), es);
    });

    test('Turkish sentence in 1254', () {
      const tr = 'Işık çok güzeldi; şimdi eğlence başlıyor.';
      expect(decodeTextBytes(_encode(tr, 'cp1254')), tr);
    });

    test('a UTF-8 file with one stray cp1252 byte stays UTF-8', () {
      final bytes = [
        ...utf8.encode('Çağrı “quoted” ünlü şey ğğ öö'),
        0xE9, // a lone cp1252 é
        ...utf8.encode(' — and more ışık'),
      ];
      expect(
        decodeTextBytes(Uint8List.fromList(bytes)),
        startsWith('Çağrı “quoted”'),
      );
    });

    test('declared charsets by name', () {
      expect(normalizeCharsetName('Windows-1251'), 'cp1251');
      expect(normalizeCharsetName('ISO-8859-1'), 'cp1252');
      expect(normalizeCharsetName('KOI8-R'), 'koi8r');
      expect(normalizeCharsetName('x-mac-roman'), 'macroman');
      expect(normalizeCharsetName('Shift_JIS'), isNull);
      expect(charsetForCodePageNumber(1254), 'cp1254');
      expect(charsetForCodePageNumber(65001), 'utf8');
    });
  });

  test('linear time on a large file', () async {
    final para =
        'This is a sentence that goes on for a while, wrapped at\n'
        'the usual column so the merge pass has something to do.\n\n';
    final source = 'CHAPTER I\n\n${para * 20000}';
    final sw = Stopwatch()..start();
    final ing = await txt(source);
    sw.stop();
    expect(ing.blocks.length, 20001);
    expect(sw.elapsedMilliseconds, lessThan(15000));
  });
}

/// Encodes [text] in a single-byte code page (test-only inverse of the
/// decoder tables).
Uint8List _encode(String text, String codePage) {
  final reverse = <int, int>{};
  for (var b = 0x80; b < 0x100; b++) {
    final decoded = decodeSingleByte([b], codePage).codeUnitAt(0);
    reverse.putIfAbsent(decoded, () => b);
  }
  return Uint8List.fromList([
    for (final u in text.codeUnits) u < 0x80 ? u : reverse[u]!,
  ]);
}
