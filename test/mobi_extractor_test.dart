import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/mobi_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

import 'helpers/ingest_harness.dart';
import 'helpers/mobi_writer.dart';

Future<Ingested> run(Uint8List bytes, {String name = 'book.mobi'}) =>
    ingest(const MobiExtractor(), bytes, format: 'mobi', fileName: name);

const _mobi6Html =
    '<html><head><guide><reference type="toc" title="Contents" '
    'filepos=0000000100 /></guide></head><body>'
    '<p>Contents</p>'
    '<p><a filepos=0000000200>Chapter One</a></p>'
    '<p><a filepos=0000000300>Chapter Two</a></p>'
    '<p><a filepos=0000000400>Chapter Three</a></p>'
    '<mbp:pagebreak/>'
    '<h2>Chapter One</h2><p>It was <i>cold</i> — très froid, said Zoë.</p>'
    '<mbp:pagebreak />'
    '<p>Chapter two opens with a plain paragraph.</p>'
    '<p>Second <b>bold</b> paragraph.</p>'
    '</body></html>';

Map<int, List<List<int>>> _exth() => {
  503: [utf8.encode('The Updated Title')],
  100: [utf8.encode('First Author'), utf8.encode('Second Author')],
  524: [utf8.encode('en')],
  101: [utf8.encode('Pub')],
};

Uint8List mobi6({
  int encryption = 0,
  int compression = 2,
  int encoding = 65001,
  String html = _mobi6Html,
  Map<int, List<List<int>>>? exth,
  List<List<int>> extraRecords = const [],
  int firstImage = 0xFFFFFFFF,
}) {
  final text = encoding == 65001 ? utf8.encode(html) : latin1.encode(html);
  final records = textRecords(text, compress: compression == 2);
  return palmDb('Synthetic_Book', 'BOOKMOBI', [
    mobiRecord0(
      compression: compression,
      textLength: text.length,
      textRecords: records.length,
      encryption: encryption,
      encoding: encoding,
      extraFlags: 3,
      exth: exth ?? _exth(),
      firstImage: firstImage,
    ),
    ...records,
    ...extraRecords,
  ]);
}

void main() {
  test('PalmDOC compression round-trips', () {
    final text = utf8.encode('the cat sat on the mat; the cat sat. ' * 20);
    expect(palmDocDecompress(palmDocCompress(text)), text);
  });

  group('MOBI 6', () {
    test('chapters, TOC page dropped, spans, metadata', () async {
      final ing = await run(mobi6());
      expect(ing.texts, [
        'Chapter One',
        'It was cold — très froid, said Zoë.',
        'Chapter two opens with a plain paragraph.',
        'Second bold paragraph.',
      ]);
      expect(ing.blocks.first.kind, BlockKind.heading);
      expect(ing.blocks[2].breakBefore, isTrue);
      expect(ing.blocks[1].rangeItalic(7, 11), isTrue);
      expect(ing.blocks[3].rangeBold(7, 11), isTrue);
      final x = ing.extraction;
      expect(x.title, 'The Updated Title');
      expect(x.author, 'First Author, Second Author');
      expect(x.language, 'en');
      expect(x.publisher, 'Pub');
    });

    test('UTF-8 split across records survives (multibyte trailing)', () async {
      // Records are 64 bytes, so multi-byte characters straddle records.
      final html = '<p>${'çağrı şöyle ünlü — ' * 20}</p>';
      final ing = await run(mobi6(html: html));
      expect(ing.texts.single, ('çağrı şöyle ünlü — ' * 20).trim());
    });

    test('uncompressed, cp1252, title from the full name', () async {
      final ing = await run(
        mobi6(
          compression: 1,
          encoding: 1252,
          html: '<p>Café au lait.</p>',
          exth: const {},
        ),
      );
      expect(ing.texts, ['Café au lait.']);
      expect(ing.extraction.title, 'Synthetic Book');
    });

    test('cover from EXTH 201', () async {
      final jpeg = [0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3];
      final html = utf8.encode('<p>Text.</p>');
      final records = textRecords(html);
      final bytes = palmDb('x', 'BOOKMOBI', [
        mobiRecord0(
          textLength: html.length,
          textRecords: records.length,
          extraFlags: 3,
          firstImage: records.length + 1,
          exth: {
            201: [
              [0, 0, 0, 0],
            ],
          },
        ),
        ...records,
        jpeg,
      ]);
      final ing = await run(bytes);
      expect(ing.extraction.coverBytes, jpeg);
    });

    test('DRM is reported, not garbled', () {
      expect(
        () => const MobiExtractor().extract(
          mobi6(encryption: 2),
          fileName: 'x.azw',
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('DRM'),
          ),
        ),
      );
    });

    test('unknown compression is a clear error', () {
      expect(
        () => const MobiExtractor().extract(
          mobi6(compression: 3),
          fileName: 'x.mobi',
        ),
        throwsA(
          isA<ExtractionException>().having(
            (e) => e.message,
            'message',
            contains('unsupported compression'),
          ),
        ),
      );
    });
  });

  test('HUFF/CDIC compression, with a recursive phrase', () async {
    // Code byte b decodes to dictionary entry 255 - b. Entry k is the
    // literal byte k, except entry 0: a compressed phrase meaning "ab".
    final huff = BytesBuilder()
      ..add(latin1.encode('HUFF'))
      ..add([0, 0, 0, 0x18, 0, 0, 0, 24, 0, 0, 0x04, 0x18])
      ..add(List.filled(8, 0));
    for (var i = 0; i < 256; i++) {
      huff.add([0x00, 0x00, 0xFF, 0x88]); // maxcode 255, term, length 8
    }
    huff.add(List.filled(64 * 4, 0));
    final cdic = BytesBuilder()
      ..add(latin1.encode('CDIC'))
      ..add([0, 0, 0, 0x10, 0, 0, 1, 0, 0, 0, 0, 8]);
    final entries = BytesBuilder();
    final offsets = <int>[];
    for (var k = 0; k < 256; k++) {
      offsets.add(512 + entries.length);
      if (k == 0) {
        entries.add([0x00, 0x02, 255 - 0x61, 255 - 0x62]);
      } else {
        entries.add([0x80, 0x01, k]);
      }
    }
    for (final o in offsets) {
      cdic.add([o >> 8, o & 0xFF]);
    }
    cdic.add(entries.takeBytes());

    final text = '<p>Xab marks the spot.</p>';
    final coded = <int>[
      for (final c in latin1.encode(text.replaceFirst('ab', '\u0000')))
        c == 0 ? 255 : 255 - c,
    ];
    final bytes = palmDb('huff', 'BOOKMOBI', [
      mobiRecord0(
        compression: 17480,
        textLength: text.length,
        textRecords: 1,
        encoding: 1252,
        huffOffset: 2,
        huffCount: 2,
      ),
      coded,
      huff.takeBytes(),
      cdic.takeBytes(),
    ]);
    final ing = await run(bytes);
    expect(ing.texts, ['Xab marks the spot.']);
  });

  group('KF8', () {
    const skeleton =
        '<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml">'
        '<head><title>Part</title><link href="kindle:flow:0001?mime=text/css"/>'
        '</head><body aid="0"></body></html>';

    test('skeleton + fragment reassembly, CSS flow excluded', () async {
      final records = kf8Records([
        (
          skeleton,
          [
            '<div aid="1"><h1>Chapter One</h1>',
            '<p>First <em>fragment</em> text.</p></div>',
          ],
        ),
        (
          skeleton,
          [
            '<p><a href="kindle:pos:fid:0001:off:0000000000">Link</a> '
                'in chapter two.</p>',
          ],
        ),
      ], exth: _exth());
      final ing = await run(palmDb('kf8', 'BOOKMOBI', records), name: 'b.azw3');
      expect(ing.texts, [
        'Chapter One',
        'First fragment text.',
        'Link in chapter two.',
      ]);
      expect(ing.texts.join(), isNot(contains('margin')));
      expect(ing.texts.join(), isNot(contains('Part')));
      expect(ing.blocks.first.kind, BlockKind.heading);
      expect(ing.blocks[2].breakBefore, isTrue);
      expect(ing.extraction.title, 'The Updated Title');
    });

    test(
      'fragments land at their insert position, not after </html>',
      () async {
        const framed =
            '<html><head><title>T</title></head><body aid="0">'
            '<div aid="1"><!--i--></div><p>Skeleton footer.</p></body></html>';
        final records = kf8Records([
          (framed, ['<p>Inserted first.</p>', '<p>Inserted second.</p>']),
        ]);
        final ing = await run(palmDb('kf8', 'BOOKMOBI', records));
        expect(ing.texts, [
          'Inserted first.',
          'Inserted second.',
          'Skeleton footer.',
        ]);
      },
    );

    test('a KF8 navigation page of kindle:pos links is dropped', () async {
      final records = kf8Records([
        (
          skeleton,
          [
            '<p><a href="kindle:pos:fid:0001:off:0">One</a></p>'
                '<p><a href="kindle:pos:fid:0002:off:0">Two</a></p>'
                '<p><a href="kindle:pos:fid:0003:off:0">Three</a></p>',
          ],
        ),
        (skeleton, ['<p>Real text.</p>']),
      ]);
      final ing = await run(palmDb('kf8', 'BOOKMOBI', records));
      expect(ing.texts, ['Real text.']);
    });

    test('without SKEL/FRAG indexes, files split at <html>', () async {
      final records = kf8Records([
        (skeleton, ['<p>Alpha.</p>']),
        (skeleton, ['<p>Beta.</p>']),
      ], withIndexes: false);
      final ing = await run(palmDb('kf8', 'BOOKMOBI', records));
      // Without reassembly, fragments trail their skeleton's </html>;
      // the parser still recovers them, in order.
      expect(ing.texts, ['Alpha.', 'Beta.']);
    });

    test('joint MOBI 6 + KF8 file prefers the KF8 half', () async {
      final old = utf8.encode('<p>Old MOBI 6 text.</p>');
      final oldRecords = textRecords(old);
      final kf8 = kf8Records([
        (skeleton, ['<p>New KF8 text.</p>']),
      ]);
      final bytes = palmDb('joint', 'BOOKMOBI', [
        mobiRecord0(
          textLength: old.length,
          textRecords: oldRecords.length,
          extraFlags: 3,
          exth: _exth(),
        ),
        ...oldRecords,
        latin1.encode('BOUNDARY'),
        ...kf8,
      ]);
      final ing = await run(bytes);
      expect(ing.texts, ['New KF8 text.']);
      expect(ing.extraction.author, 'First Author, Second Author');
    });
  });

  test('plain PalmDOC (TEXtREAd) text', () async {
    final text = latin1.encode(
      'CHAPTER I\n\nA plain Palm document, wrapped\nacross two lines.\n',
    );
    final records = textRecords(text, trailing: false);
    final record0 = Uint8List(16);
    ByteData.sublistView(record0)
      ..setUint16(0, 2)
      ..setUint32(4, text.length)
      ..setUint16(8, records.length)
      ..setUint16(10, 4096);
    final bytes = palmDb('Palm_Doc', 'TEXtREAd', [record0, ...records]);
    final ing = await run(bytes, name: 'x.pdb');
    expect(ing.described, [
      'H1 CHAPTER I',
      'P A plain Palm document, wrapped across two lines.',
    ]);
    expect(ing.extraction.title, 'Palm Doc');
  });

  test(
    'a Project Gutenberg wrapper is stripped from converted blocks',
    () async {
      final ing = await run(
        mobi6(
          html:
              '<p>The Project Gutenberg eBook of X</p><p>Title: X</p>'
              '<p>*** START OF THE PROJECT GUTENBERG EBOOK X ***</p>'
              '<p>The story.</p>'
              '<p>*** END OF THE PROJECT GUTENBERG EBOOK X ***</p>'
              '<p>Section 1. General Terms of Use.</p>',
        ),
      );
      expect(ing.texts, ['The story.']);
    },
  );

  test('not a Palm database → extraction error', () {
    expect(
      () => const MobiExtractor().extract(
        Uint8List.fromList(List.filled(100, 7)),
        fileName: 'x.mobi',
      ),
      throwsA(isA<ExtractionException>()),
    );
  });
}
