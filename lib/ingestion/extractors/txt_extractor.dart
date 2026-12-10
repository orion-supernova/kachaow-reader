import 'dart:convert';
import 'dart:typed_data';

import 'extractor.dart';
import 'raw_block.dart';

/// Plain text. Emits one [BlockKind.line] per physical line so the
/// line-merge pass can decide paragraph boundaries — plain text in the
/// wild is frequently hard-wrapped at ~70 columns.
class TxtExtractor implements Extractor {
  const TxtExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final text = decodeTextBytes(bytes);
    final lines = text.split(RegExp(r'\r\n|\r|\n'));
    final blocks = <RawBlock>[
      for (final line in lines) RawBlock(line, kind: BlockKind.line),
    ];
    return ExtractionResult(blocks: blocks, title: titleFromFileName(fileName));
  }
}

/// Decodes text bytes: honours UTF-8 and UTF-16 (LE/BE) byte-order marks,
/// then tries strict UTF-8, and finally falls back to the legacy Windows
/// code page the bytes most likely came from — Windows-1254 when the
/// Turkish-only letters show up inside words, else Windows-1252 (a
/// superset of Latin-1 that also maps the curly quotes, dashes and
/// ellipsis Word-era files are full of).
String decodeTextBytes(Uint8List bytes) {
  var data = bytes;
  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    data = Uint8List.sublistView(data, 3);
  } else if (data.length >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
    return _decodeUtf16(Uint8List.sublistView(data, 2), Endian.little);
  } else if (data.length >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
    return _decodeUtf16(Uint8List.sublistView(data, 2), Endian.big);
  }
  try {
    return utf8.decode(data);
  } on FormatException {
    return _looksTurkish(data) ? _decodeCp1254(data) : _decodeCp1252(data);
  }
}

String _decodeUtf16(Uint8List data, Endian endian) {
  final units = Uint16List(data.length ~/ 2);
  final view = ByteData.sublistView(data);
  for (var i = 0; i < units.length; i++) {
    units[i] = view.getUint16(i * 2, endian);
  }
  // String code units are UTF-16 already; surrogate pairs carry through.
  return String.fromCharCodes(units);
}

/// Windows-1252 for 0x80–0x9F (where it departs from Latin-1). Positions
/// the code page leaves undefined pass through as their C1 code point.
const List<int> _cp1252High = [
  0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F, //
  0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178, //
];

/// Where Windows-1254 (Turkish) differs from Windows-1252: no Ž/ž in the
/// 0x80 row, and six Latin-1 letters replaced by Ğ İ Ş ğ ı ş.
const Map<int, int> _cp1254Overrides = {
  0x8E: 0x008E,
  0x9E: 0x009E,
  0xD0: 0x011E, // Ğ
  0xDD: 0x0130, // İ
  0xDE: 0x015E, // Ş
  0xF0: 0x011F, // ğ
  0xFD: 0x0131, // ı
  0xFE: 0x015F, // ş
};

int _cp1252(int byte) =>
    byte >= 0x80 && byte <= 0x9F ? _cp1252High[byte - 0x80] : byte;

String _decodeCp1252(Uint8List data) =>
    String.fromCharCodes([for (final b in data) _cp1252(b)]);

String _decodeCp1254(Uint8List data) => String.fromCharCodes([
  for (final b in data) _cp1254Overrides[b] ?? _cp1252(b),
]);

/// Bytes that are Turkish letters in 1254 but rare Icelandic/Latin-1
/// letters (ð Ý Þ ý þ Ð) in 1252.
const Set<int> _turkishBytes = {0xD0, 0xDD, 0xDE, 0xF0, 0xFD, 0xFE};

/// Acute vowels (á é í ó ú, upper and lower) — common in the languages
/// that do use ð/þ/ý (Icelandic, Faroese), essentially absent in Turkish.
const Set<int> _acuteVowelBytes = {
  0xC1, 0xC9, 0xCD, 0xD3, 0xDA, //
  0xE1, 0xE9, 0xED, 0xF3, 0xFA, //
};

bool _isLetterByte(int b) =>
    (b >= 0x41 && b <= 0x5A) ||
    (b >= 0x61 && b <= 0x7A) ||
    (b >= 0xC0 && b != 0xD7 && b != 0xF7);

/// Heuristic: the Turkish-only bytes appear inside words (next to other
/// letters) at least as often as Icelandic-style acute vowels do.
bool _looksTurkish(Uint8List data) {
  var turkish = 0;
  var acute = 0;
  for (var i = 0; i < data.length; i++) {
    final b = data[i];
    if (_acuteVowelBytes.contains(b)) {
      acute++;
    } else if (_turkishBytes.contains(b)) {
      final before = i > 0 && _isLetterByte(data[i - 1]);
      final after = i + 1 < data.length && _isLetterByte(data[i + 1]);
      if (before || after) turkish++;
    }
  }
  return turkish > 0 && turkish >= acute;
}

String titleFromFileName(String fileName) {
  var name = fileName;
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  if (slash >= 0) name = name.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  return name.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
}
