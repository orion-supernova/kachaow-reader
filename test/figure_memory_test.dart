import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/ingestion/extractors/epub/epub_archive.dart';
import 'package:kachaow_reader/ingestion/extractors/epub_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/models/book_figure.dart';

/// A PNG whose pixels are noise, so it neither compresses away in the zip
/// nor comes out the same size as its neighbours by accident.
Uint8List _noisyPng(int w, int h, int seed) {
  final rnd = Random(seed);
  final image = img.Image(width: w, height: h);
  for (final p in image) {
    p
      ..r = rnd.nextInt(256)
      ..g = rnd.nextInt(256)
      ..b = rnd.nextInt(256);
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _random(int length, int seed) {
  final rnd = Random(seed);
  return Uint8List.fromList(List.generate(length, (_) => rnd.nextInt(256)));
}

/// A zip of [files]; names in [stored] are kept uncompressed.
EpubArchive _archive(
  Map<String, Uint8List> files, {
  Set<String> stored = const {},
}) {
  final archive = Archive();
  files.forEach((name, bytes) {
    archive.addFile(
      stored.contains(name)
          ? ArchiveFile.noCompress(name, bytes.length, bytes)
          : ArchiveFile(name, bytes.length, bytes),
    );
  });
  return EpubArchive.open(Uint8List.fromList(ZipEncoder().encode(archive)))!;
}

void main() {
  group('EPUB archive', () {
    test('reads entries without caching them, and can read them again', () {
      final deflated = _random(5000, 1);
      final stored = _random(3000, 2);
      final archive = _archive(
        {'a.bin': deflated, 'b.bin': stored},
        stored: {'b.bin'},
      );
      expect(archive.declaredSize('a.bin'), 5000);
      expect(archive.declaredSize('B.BIN'), 3000);
      expect(archive.declaredSize('missing'), isNull);
      for (var i = 0; i < 2; i++) {
        expect(archive.bytes('a.bin'), deflated);
        expect(archive.bytes('b.bin'), stored);
      }
      expect(archive.debugReads, ['a.bin', 'b.bin', 'a.bin', 'b.bin']);
    });
  });

  group('figure budget', () {
    final pictures = {
      for (var i = 0; i < 10; i++) 'img$i.png': _noisyPng(64, 64, i),
    };
    EpubArchive archive() => _archive(pictures);

    List<RawFigure> resolveAll(EpubFigureResolver r) => [
      for (var i = 0; i < 10; i++) r.resolve('', RawFigure(src: 'img$i.png')),
    ];

    test('stops decompressing once the book is past its budget', () {
      final a = archive();
      // Room for exactly three of the ten pictures.
      final budget = [
        for (var i = 0; i < 3; i++) pictures['img$i.png']!.length,
      ].reduce((x, y) => x + y);
      final resolver = EpubFigureResolver(a, maxTotalBytes: budget);
      final out = resolveAll(resolver);

      expect(out.where((f) => f.bytes != null).length, 3);
      expect(resolver.keptBytes, budget);
      // Nothing past the budget was even decompressed.
      expect(a.debugReads, ['img0.png', 'img1.png', 'img2.png']);
    });

    test('the picture-count cap also stops reading', () {
      final a = archive();
      final resolver = EpubFigureResolver(a, maxFigures: 4);
      final out = resolveAll(resolver);
      expect(out.where((f) => f.bytes != null).length, 4);
      expect(a.debugReads.length, 4);
    });

    test('an oversize picture is skipped unread; smaller ones still fit', () {
      final big = _noisyPng(200, 200, 99);
      final small = pictures['img0.png']!;
      final a = _archive({'big.png': big, 'small.png': small});
      final resolver = EpubFigureResolver(
        a,
        maxImageBytes: (big.length + small.length) ~/ 2,
      );
      expect(resolver.resolve('', RawFigure(src: 'big.png')).bytes, isNull);
      expect(resolver.resolve('', RawFigure(src: 'small.png')).bytes, small);
      expect(a.debugReads, ['small.png']);
    });

    test('a picture shown twice is read once', () {
      final a = archive();
      final resolver = EpubFigureResolver(a);
      final first = resolver.resolve('', RawFigure(src: 'img5.png'));
      final again = resolver.resolve('', RawFigure(src: 'img5.png'));
      expect(identical(first.bytes, again.bytes), isTrue);
      expect(a.debugReads, ['img5.png']);
    });
  });

  group('figure pack writing', () {
    // One picture several chunks long, one small, one exactly a chunk.
    final figures = [
      IngestedFigure(
        anchor: 2,
        bytes: _random(FigureCodec.chunkBytes * 3 + 123, 7),
        width: 3000,
        height: 2000,
        caption: 'Plate I',
      ),
      IngestedFigure(
        anchor: 5,
        bytes: _random(700, 8),
        width: 40,
        height: 40,
        alt: 'a map',
      ),
      IngestedFigure(
        anchor: 9,
        bytes: _random(FigureCodec.chunkBytes, 9),
        width: 800,
        height: 600,
      ),
    ];

    test('streams views of the pictures, never a concatenated pack', () {
      final chunks = FigureCodec.encodeChunks(figures).toList();
      final head = FigureCodec.encodeHead(figures);
      expect(chunks.first, head);
      expect(head[4], FigureCodec.version); // the format is unchanged

      // Every later piece is a bounded view of a figure's own buffer.
      final data = chunks.skip(1).toList();
      expect(data.length, 4 + 1 + 1);
      for (final c in data) {
        expect(c.length, lessThanOrEqualTo(FigureCodec.chunkBytes));
        expect(
          figures.any((f) => c.buffer == f.bytes.buffer),
          isTrue,
          reason: 'picture data must not be copied',
        );
      }
      final total = chunks.fold<int>(0, (n, c) => n + c.length);
      expect(
        total,
        head.length + figures.fold<int>(0, (n, f) => n + f.bytes.length),
      );
    });

    test('the written pack is byte-for-byte the codec format', () async {
      final dir = await Directory.systemTemp.createTemp('figs');
      addTearDown(() => dir.delete(recursive: true));
      final store = TokenCacheStore(booksDir: dir);
      await store.writeFigures('book', figures);

      final file = await store.figuresFileFor('book');
      final onDisk = file.readAsBytesSync();
      expect(onDisk, FigureCodec.encode(figures));
      expect(File('${file.path}.tmp').existsSync(), isFalse);

      final read = await store.readFigures('book');
      expect(read.figures.map((f) => f.anchor), [2, 5, 9]);
      expect(read.figures[0].caption, 'Plate I');
      expect(read.figures[1].alt, 'a map');
      for (var i = 0; i < figures.length; i++) {
        final f = read.figures[i];
        expect(
          Uint8List.sublistView(onDisk, f.offset, f.offset + f.length),
          figures[i].bytes,
        );
      }
      // Decoding the whole file agrees with the store's index read.
      expect(
        FigureCodec.decode(onDisk).map((f) => (f.offset, f.length)),
        read.figures.map((f) => (f.offset, f.length)),
      );
    });
  });
}
