import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/txt_extractor.dart';

void main() {
  group('decodeTextBytes', () {
    test('plain UTF-8, with and without a BOM', () {
      final body = utf8.encode('Çağrı “quoted”');
      expect(decodeTextBytes(Uint8List.fromList(body)), 'Çağrı “quoted”');
      expect(
        decodeTextBytes(Uint8List.fromList([0xEF, 0xBB, 0xBF, ...body])),
        'Çağrı “quoted”',
      );
    });

    test('UTF-16LE with a BOM', () {
      const text = 'Hello ığş — 📖';
      final bytes = <int>[0xFF, 0xFE];
      for (final unit in text.codeUnits) {
        bytes
          ..add(unit & 0xFF)
          ..add(unit >> 8);
      }
      expect(decodeTextBytes(Uint8List.fromList(bytes)), text);
    });

    test('UTF-16BE with a BOM', () {
      const text = 'Big end';
      final bytes = <int>[0xFE, 0xFF];
      for (final unit in text.codeUnits) {
        bytes
          ..add(unit >> 8)
          ..add(unit & 0xFF);
      }
      expect(decodeTextBytes(Uint8List.fromList(bytes)), text);
    });

    test('Windows-1252 curly quotes, dashes and ellipsis', () {
      // “Hi” – café… (0x93 0x94 0x96 0xE9 0x85)
      final bytes = Uint8List.fromList([
        0x93, 0x48, 0x69, 0x94, 0x20, 0x96, 0x20, //
        0x63, 0x61, 0x66, 0xE9, 0x85,
      ]);
      expect(decodeTextBytes(bytes), '“Hi” – café…');
    });

    test('Windows-1254 Turkish letters', () {
      // "ığşİ Işık" in Windows-1254.
      final bytes = Uint8List.fromList([
        0xFD, 0xF0, 0xFE, 0xDD, 0x20, //
        0x49, 0xFE, 0xFD, 0x6B,
      ]);
      expect(decodeTextBytes(bytes), 'ığşİ Işık');
    });

    test('Icelandic-looking text stays Windows-1252', () {
      // "Þór á ðá" — þ/ð alongside acute vowels.
      final bytes = Uint8List.fromList([
        0xDE, 0xF3, 0x72, 0x20, 0xE1, 0x20, 0xF0, 0xE1, //
      ]);
      expect(decodeTextBytes(bytes), 'Þór á ðá');
    });
  });
}
