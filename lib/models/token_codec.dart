import 'dart:convert';
import 'dart:typed_data';

import 'token.dart';

/// Compact binary codec for token streams.
///
/// Only `text`, `flags`, `orpIndex` and `bionicBoldEnd` are stored per
/// token; paragraph/sentence indices are reconstructed from the
/// `paragraphStart` and `sentenceEnd` flags in a single decode pass, and
/// sentence lengths are backfilled per sentence. A 200k-token book decodes
/// in well under a second and stays a few MB on disk.
///
/// Layout (little-endian):
///   magic 'KCHW' (4 bytes) | version u8 | tokenCount u32
///   per token: textLen varint | utf8 bytes | flags u16 | orp u8 | bionic u8
abstract final class TokenCodec {
  static const int _version = 1;
  static const List<int> _magic = [0x4B, 0x43, 0x48, 0x57]; // KCHW

  static Uint8List encode(List<Token> tokens) {
    final builder = BytesBuilder(copy: false);
    builder.add(_magic);
    builder.addByte(_version);
    builder.add(_u32(tokens.length));
    for (final t in tokens) {
      final bytes = utf8.encode(t.text);
      _writeVarint(builder, bytes.length);
      builder.add(bytes);
      builder.add(_u16(t.flags));
      builder.addByte(t.orpIndex.clamp(0, 255));
      builder.addByte(t.bionicBoldEnd.clamp(0, 255));
    }
    return builder.takeBytes();
  }

  /// Smallest possible encoded token: 1-byte length varint + flags u16 +
  /// orp u8 + bionic u8 (an empty text).
  static const int _minTokenBytes = 5;
  static const int _headerBytes = 9;

  /// Decodes a cache written by [encode]. A corrupt or truncated file
  /// throws [FormatException] — never a [RangeError], and never a giant
  /// allocation from a garbage token count.
  static List<Token> decode(Uint8List data) {
    try {
      return _decode(data);
    } on RangeError {
      throw const FormatException('Truncated KaChow token cache file');
    }
  }

  static List<Token> _decode(Uint8List data) {
    final view = ByteData.sublistView(data);
    var offset = 0;
    for (final b in _magic) {
      if (offset >= data.length || data[offset++] != b) {
        throw const FormatException('Not a KaChow token cache file');
      }
    }
    if (data.length < _headerBytes) {
      throw const FormatException('Truncated KaChow token cache file');
    }
    final version = data[offset++];
    if (version != _version) {
      throw FormatException('Unsupported token cache version $version');
    }
    final count = view.getUint32(offset, Endian.little);
    offset += 4;
    if (count > (data.length - offset) ~/ _minTokenBytes) {
      throw FormatException(
        'Corrupt token cache: header claims $count tokens but only '
        '${data.length - offset} bytes follow',
      );
    }

    final tokens = List<Token?>.filled(count, null, growable: false);
    var paragraphIndex = -1;
    var sentenceIndex = 0;
    var indexInSentence = 0;
    var sentenceStart = 0;
    var prevSentenceEnd = false;

    void backfill(int start, int endExclusive) {
      final length = endExclusive - start;
      for (var i = start; i < endExclusive; i++) {
        tokens[i] = tokens[i]!.copyWith(sentenceLength: length);
      }
    }

    for (var i = 0; i < count; i++) {
      final (textLen, next) = _readVarint(data, offset);
      offset = next;
      final text = utf8.decode(
        Uint8List.sublistView(data, offset, offset + textLen),
      );
      offset += textLen;
      final flags = view.getUint16(offset, Endian.little);
      offset += 2;
      final orp = data[offset++];
      final bionic = data[offset++];

      if (prevSentenceEnd || flags & TokenFlags.paragraphStart != 0) {
        if (i > sentenceStart) backfill(sentenceStart, i);
        if (i > 0) sentenceIndex++;
        indexInSentence = 0;
        sentenceStart = i;
      }
      if (flags & TokenFlags.paragraphStart != 0) paragraphIndex++;
      if (paragraphIndex < 0) paragraphIndex = 0;

      tokens[i] = Token(
        text: text,
        flags: flags,
        orpIndex: orp,
        bionicBoldEnd: bionic,
        paragraphIndex: paragraphIndex,
        sentenceIndex: sentenceIndex,
        indexInSentence: indexInSentence,
      );
      indexInSentence++;
      prevSentenceEnd = flags & TokenFlags.sentenceEnd != 0;
    }
    if (count > sentenceStart) backfill(sentenceStart, count);
    return tokens.cast<Token>();
  }

  static Uint8List _u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    return b.buffer.asUint8List();
  }

  static Uint8List _u16(int v) {
    final b = ByteData(2)..setUint16(0, v, Endian.little);
    return b.buffer.asUint8List();
  }

  static void _writeVarint(BytesBuilder builder, int value) {
    var v = value;
    while (v >= 0x80) {
      builder.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    builder.addByte(v);
  }

  static (int, int) _readVarint(Uint8List data, int offset) {
    var result = 0;
    var shift = 0;
    var pos = offset;
    while (true) {
      final byte = data[pos++];
      result |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) break;
      shift += 7;
      if (shift > 28) throw const FormatException('Corrupt varint');
    }
    return (result, pos);
  }
}
