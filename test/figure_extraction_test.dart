import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pipeline.dart';
import 'package:kachaow_reader/ingestion/extractors/epub_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/html_blocks.dart';
import 'package:kachaow_reader/ingestion/extractors/image_info.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/models/book_figure.dart';

import 'helpers/ingest_harness.dart';

Uint8List _png(int w, int h, {int shade = 120}) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(shade, 80, 40));
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _jpg(int w, int h) {
  final image = img.Image(width: w, height: h);
  img.fill(image, color: img.ColorRgb8(10, 200, 90));
  return Uint8List.fromList(img.encodeJpg(image));
}

Uint8List _gif(int w, int h) {
  final image = img.Image(width: w, height: h);
  return Uint8List.fromList(img.encodeGif(image));
}

String _xhtml(String body) =>
    '<?xml version="1.0" encoding="utf-8"?>'
    '<html xmlns="http://www.w3.org/1999/xhtml" '
    'xmlns:xlink="http://www.w3.org/1999/xlink">'
    '<head><title>t</title></head><body>$body</body></html>';

/// An EPUB laid out like retail books: OPF in `OEBPS/`, chapters in
/// `OEBPS/Text/`, pictures in `OEBPS/Images/` (so every `src` is a
/// `../Images/…` path relative to its chapter).
Uint8List _illustratedEpub({
  required String chapter,
  Map<String, Uint8List> images = const {},
  String cover = '',
}) {
  final manifestImages = StringBuffer();
  var n = 0;
  images.forEach((name, _) {
    n++;
    final type = name.endsWith('.jpg')
        ? 'image/jpeg'
        : name.endsWith('.gif')
        ? 'image/gif'
        : 'image/png';
    final props = name == 'cover.png' ? ' properties="cover-image"' : '';
    manifestImages.write(
      '<item id="img$n" href="Images/$name" media-type="$type"$props/>',
    );
  });
  final opf =
      '<?xml version="1.0"?>'
      '<package xmlns="http://www.idpf.org/2007/opf" version="3.0">'
      '<metadata xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>Pictures</dc:title><dc:creator>Tester</dc:creator>'
      '${images.containsKey('cover.png') ? '<meta name="cover" content="img1"/>' : ''}'
      '</metadata><manifest>'
      '${cover.isEmpty ? '' : '<item id="coverpage" href="Text/cover.xhtml" media-type="application/xhtml+xml"/>'}'
      '<item id="ch1" href="Text/chapter1.xhtml" media-type="application/xhtml+xml"/>'
      '$manifestImages'
      '</manifest><spine>'
      '${cover.isEmpty ? '' : '<itemref idref="coverpage"/>'}'
      '<itemref idref="ch1"/></spine></package>';
  return zipOf({
    'mimetype': 'application/epub+zip',
    'META-INF/container.xml':
        '<?xml version="1.0"?><container version="1.0" '
        'xmlns="urn:oasis:names:tc:opendocument:xmlns:container">'
        '<rootfiles><rootfile full-path="OEBPS/content.opf" '
        'media-type="application/oebps-package+xml"/></rootfiles></container>',
    'OEBPS/content.opf': opf,
    if (cover.isNotEmpty) 'OEBPS/Text/cover.xhtml': _xhtml(cover),
    'OEBPS/Text/chapter1.xhtml': _xhtml(chapter),
    for (final e in images.entries) 'OEBPS/Images/${e.key}': e.value,
  });
}

Future<IngestionResult> _ingest(Uint8List epub) => runIngestionPipeline(
  extractor: const EpubExtractor(),
  format: 'epub',
  fileName: 'book.epub',
  bytes: epub,
  frequencyText: 'the\na\nof',
);

const _chapter =
    '<h1>Chapter One</h1>'
    '<p>The first paragraph of the chapter sets the scene.</p>'
    '<div class="figure"><img src="../Images/plate.png" alt="A great plate"/>'
    '<p class="caption">Alice meets the Duchess.</p></div>'
    '<p>Second paragraph <img src="../Images/spacer.gif"/> keeps going here.</p>'
    '<p>Third paragraph with a <img src="../Images/rule.png"/> rule.</p>'
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 300">'
    '<image width="300" height="300" xlink:href="../Images/svgplate.jpg"/></svg>'
    '<p>Fourth paragraph, after the vector-wrapped plate.</p>'
    '<p>Fifth paragraph <img src="../Images/inline.png" alt="map"/> with a map '
    'set inside it.</p>'
    '<figure><img src="../Images/cover.png"/><figcaption>The cover again'
    '</figcaption></figure>'
    '<p>Sixth and last paragraph.</p>';

String _textOnly(String html) => html
    .replaceAll(RegExp(r'<div class="figure">.*?</div>'), '')
    .replaceAll(RegExp(r'<svg.*?</svg>'), '')
    .replaceAll(RegExp(r'<figure>.*?</figure>'), '')
    .replaceAll(RegExp(r'<img[^>]*/>'), '');

void main() {
  final images = {
    'cover.png': _png(600, 900, shade: 10),
    'plate.png': _png(400, 600),
    'spacer.gif': _gif(1, 1),
    'rule.png': _png(300, 8),
    'svgplate.jpg': _jpg(300, 300),
    'inline.png': _png(120, 90, shade: 200),
  };

  group('EPUB figures', () {
    late IngestionResult result;
    setUpAll(() async {
      result = await _ingest(
        _illustratedEpub(
          chapter: _chapter,
          images: images,
          cover:
              '<svg xmlns="http://www.w3.org/2000/svg"><image width="600" '
              'height="900" xlink:href="../Images/cover.png"/></svg>',
        ),
      );
    });

    int firstTokenOf(String word) =>
        result.tokens.indexWhere((t) => t.text == word);

    test('resolves ../ paths against the chapter, in reading order', () {
      final sizes = [for (final f in result.figures) (f.width, f.height)];
      expect(sizes, [(400, 600), (300, 300), (120, 90)]);
      expect(result.figures[0].bytes, images['plate.png']);
      expect(result.figures[1].bytes, images['svgplate.jpg']);
    });

    test('a picture between paragraphs anchors at the next paragraph', () {
      expect(result.figures[0].anchor, firstTokenOf('Second'));
      // The SVG-wrapped plate (xlink:href) sits before "Fourth".
      expect(result.figures[1].anchor, firstTokenOf('Fourth'));
    });

    test('a picture inside a paragraph follows that paragraph', () {
      expect(result.figures[2].anchor, firstTokenOf('Sixth'));
    });

    test('captions and alt text travel with the picture', () {
      expect(result.figures[0].caption, 'Alice meets the Duchess.');
      expect(result.figures[0].alt, 'A great plate');
      expect(result.figures[2].alt, 'map');
      // The caption is not read as text.
      expect(result.tokens.any((t) => t.text == 'Duchess.'), isFalse);
    });

    test('spacers, rules and the cover page are left out', () {
      expect(result.figures.length, 3);
      for (final f in result.figures) {
        expect(f.width, greaterThanOrEqualTo(kMinFigurePixels));
        expect(f.height, greaterThanOrEqualTo(kMinFigurePixels));
        expect(f.bytes, isNot(images['cover.png']));
      }
      expect(result.coverBytes, isNotNull);
    });

    test(
      'the words are exactly those of the same book without pictures',
      () async {
        final plain = await _ingest(
          _illustratedEpub(chapter: _textOnly(_chapter), images: images),
        );
        expect(plain.figures, isEmpty);
        expect(
          [for (final t in result.tokens) '${t.text}|${t.flags}'],
          [for (final t in plain.tokens) '${t.text}|${t.flags}'],
        );
        expect(result.book.paragraphCount, plain.book.paragraphCount);
        expect(result.book.sentenceCount, plain.book.sentenceCount);
      },
    );

    test(
      'a missing or undecodable picture is skipped, never an error',
      () async {
        final r = await _ingest(
          _illustratedEpub(
            chapter:
                '<p>Before the gap.</p><img src="../Images/missing.png"/>'
                '<img src="../Images/broken.png"/><img src="../Images/v.svg"/>'
                '<p>After the gap.</p>',
            images: {
              'broken.png': Uint8List.fromList(List.filled(300, 7)),
              'v.svg': utf8Bytes('<svg xmlns="http://www.w3.org/2000/svg"/>'),
            },
          ),
        );
        expect(r.figures, isEmpty);
        expect(
          r.tokens.map((t) => t.text).join(' '),
          'Before the gap. After the gap.',
        );
      },
    );

    test('chapter art set before the title moves under it', () async {
      final r = await _ingest(
        _illustratedEpub(
          chapter:
              '<p><img src="../Images/plate.png"/></p><h1>Chapter Two</h1>'
              '<p>Body text of the chapter.</p>',
          images: images,
        ),
      );
      expect(
        r.figures.single.anchor,
        r.tokens.indexWhere((t) => t.text == 'Body'),
      );
      expect(r.tokens.first.isHeading, isTrue);
    });

    test('a picture after the last word is kept, at the end', () async {
      final r = await _ingest(
        _illustratedEpub(
          chapter:
              '<p>Only words here.</p><div><img src="../Images/plate.png"/></div>',
          images: images,
        ),
      );
      expect(r.figures.single.anchor, r.tokens.length);
    });
  });

  group('HTML walker', () {
    test('without collectFigures pictures are dropped as before', () {
      final blocks = const HtmlBlockConverter().convert(
        '<p>One.</p><img src="a.png"/><figure><img src="b.png"/>'
        '<figcaption>Cap</figcaption></figure><p>Two.</p>',
      );
      expect(blocks.any((b) => b.isFigure), isFalse);
      expect(blocks.map((b) => b.text), ['One.', 'Two.']);
    });

    test('SVG <image> sources are read through the xlink namespace', () {
      final conversion = const HtmlBlockConverter().convertDocument(
        _xhtml(
          '<svg xmlns="http://www.w3.org/2000/svg"><image width="500" '
          'height="700" xlink:href="../Images/p.jpg"/></svg><p>Text.</p>',
        ),
        collectFigures: true,
      );
      final figure = conversion.blocks.firstWhere((b) => b.isFigure).figure!;
      expect(figure.src, '../Images/p.jpg');
    });

    test('tiny declared sizes and image drop caps are not figures', () {
      final conversion = const HtmlBlockConverter().convertDocument(
        _xhtml(
          '<p><img src="t.png" alt="T"/>he story began.</p>'
          '<p>An <img src="g.png" width="12" height="12"/> inline glyph.</p>',
        ),
        collectFigures: true,
      );
      expect(conversion.blocks.any((b) => b.isFigure), isFalse);
      expect(conversion.blocks.first.text, startsWith('The story'));
    });

    test('a figure in fixed layout is never collected', () {
      final conversion = const HtmlBlockConverter().convertDocument(
        _xhtml('<img src="page.jpg"/><p>Text.</p>'),
        collectFigures: true,
        fixedLayout: true,
      );
      expect(conversion.blocks.any((b) => b.isFigure), isFalse);
    });
  });

  group('image sniffing', () {
    test('reads sizes from headers', () {
      expect(_dims(sniffImage(_png(37, 51))), (37, 51, ImageFormat.png));
      expect(_dims(sniffImage(_jpg(64, 40))), (64, 40, ImageFormat.jpeg));
      expect(_dims(sniffImage(_gif(33, 34))), (33, 34, ImageFormat.gif));
      expect(sniffImage(utf8Bytes('<svg/>  padding padding')), isNull);
    });

    test('other raster formats are converted to PNG', () {
      final tga = Uint8List.fromList(
        img.encodeTga(img.Image(width: 40, height: 50)),
      );
      final n = normalizeImage(tga)!;
      expect((n.width, n.height, n.format), (40, 50, ImageFormat.png));
      expect(sniffImage(n.bytes), isNotNull);
    });
  });

  group('figure pack', () {
    final figures = [
      IngestedFigure(
        anchor: 3,
        bytes: _png(40, 60),
        width: 40,
        height: 60,
        caption: 'Çay saati — tea time',
        alt: 'alt',
      ),
      IngestedFigure(anchor: 9, bytes: _jpg(50, 50), width: 50, height: 50),
    ];

    test('round-trips, with byte ranges into the pack', () {
      final pack = FigureCodec.encode(figures);
      final decoded = FigureCodec.decode(pack);
      expect(decoded.length, 2);
      expect(decoded[0].caption, 'Çay saati — tea time');
      expect(decoded[1].caption, isNull);
      for (var i = 0; i < 2; i++) {
        final f = decoded[i];
        expect(f.anchor, figures[i].anchor);
        expect(pack.sublist(f.offset, f.offset + f.length), figures[i].bytes);
      }
    });

    test('a truncated pack keeps the pictures it still holds', () {
      final pack = FigureCodec.encode(figures);
      final cut = Uint8List.sublistView(pack, 0, pack.length - 10);
      expect(FigureCodec.decode(cut).map((f) => f.anchor), [3]);
      expect(
        () => FigureCodec.decode(utf8Bytes('garbage!!!!!!!!')),
        throwsFormatException,
      );
    });

    test('the store writes, reads, promotes and deletes it', () async {
      final dir = await Directory.systemTemp.createTemp('figs');
      addTearDown(() => dir.delete(recursive: true));
      final store = TokenCacheStore(booksDir: dir);
      expect((await store.readFigures('nope')).isEmpty, isTrue);

      await store.writeFigures('a', figures);
      final read = await store.readFigures('a');
      expect(read.figures.map((f) => f.anchor), [3, 9]);
      final file = File(read.path!);
      final raf = file.openSync();
      raf.setPositionSync(read.figures[1].offset);
      expect(raf.readSync(read.figures[1].length), figures[1].bytes);
      raf.closeSync();

      // Garbage reads as "no pictures", never an error.
      await File('${dir.path}/b.figs').writeAsString('not a pack at all');
      expect((await store.readFigures('b')).isEmpty, isTrue);

      // A replace moves the pack with the tokens; a picture-less text
      // drops the old pack.
      await store.write('a.replacing', const []);
      await store.writeFigures('a.replacing', const []);
      await store.write('a', const []);
      await store.promote('a.replacing', 'a');
      expect((await store.readFigures('a')).isEmpty, isTrue);

      await store.write('c', const []);
      await store.writeFigures('c', figures);
      await store.delete('c');
      expect(File('${dir.path}/c.figs').existsSync(), isFalse);
    });
  });

  test('figure blocks survive cleanup and add no tokens', () {
    final figure = RawBlock.figureBlock(
      RawFigure(src: 'x', bytes: _png(40, 40), width: 40, height: 40),
    );
    final blocks = [
      RawBlock('* * *'),
      figure,
      RawBlock('A paragraph of words.'),
      figure,
    ];
    final cleaned = _cleanEpub(blocks);
    expect(cleaned.where((b) => b.isFigure).length, 2);
  });
}

List<RawBlock> _cleanEpub(List<RawBlock> blocks) => CleanupPipeline.forFormat(
  'epub',
  testFrequencies,
).run(blocks, CleanupStats());

(int, int, ImageFormat)? _dims(SizedImage? s) =>
    s == null ? null : (s.width, s.height, s.format);
