import 'dart:convert';
import 'dart:typed_data';

/// An illustration of a book: a picture that sits *between* paragraphs.
///
/// Figures are deliberately not tokens. The token stream stays exactly the
/// words of the book — RSVP, narration, search, bookmarks, highlights and
/// progress never see a picture — and a figure only records where it goes:
/// [anchor] is the index of the first token after it (the token stream's
/// length for a figure after the last word). Anchors always fall on a
/// paragraph boundary.
class BookFigure {
  const BookFigure({
    required this.anchor,
    required this.width,
    required this.height,
    this.caption,
    this.alt,
    this.offset = 0,
    this.length = 0,
  });

  /// Index of the first token after the figure.
  final int anchor;

  /// Intrinsic size of the stored image, in pixels (always ≥ 1).
  final int width;
  final int height;

  /// The figure's caption (`<figcaption>`, a caption paragraph), if any.
  final String? caption;

  /// The image's alternative text, for accessibility.
  final String? alt;

  /// Where the image's encoded bytes sit in the book's figure file.
  final int offset;
  final int length;

  double get aspect => width / height;

  @override
  String toString() => 'BookFigure(@$anchor ${width}x$height)';
}

/// A figure fresh from ingestion: the figure plus its encoded image bytes
/// (PNG, JPEG, GIF, WebP or BMP — formats every platform decodes).
class IngestedFigure {
  const IngestedFigure({
    required this.anchor,
    required this.bytes,
    required this.width,
    required this.height,
    this.caption,
    this.alt,
  });

  final int anchor;
  final Uint8List bytes;
  final int width;
  final int height;
  final String? caption;
  final String? alt;
}

/// Binary pack of a book's figures: `<bookId>.figs`, next to its token
/// cache. The index comes first so a reader can load it without touching
/// the (much larger) image data, which is then read one picture at a time.
///
/// Layout (little-endian):
///   magic 'KFIG' | version u8 | count u32 | indexBytes u32
///   index, per figure: anchor u32 | width u32 | height u32 |
///     dataOffset u32 (from the start of the data) | dataLength u32 |
///     captionLen varint | utf8 | altLen varint | utf8
///   data: the images' bytes, back to back
abstract final class FigureCodec {
  static const int version = 1;
  static const List<int> _magic = [0x4B, 0x46, 0x49, 0x47]; // KFIG

  /// Bytes of the fixed header ([decodeHeader] needs this many).
  static const int headerBytes = 13;

  /// The whole pack in one buffer (tests, small books). Stores write
  /// [encodeChunks] to disk instead, never holding a second copy of the
  /// pictures.
  static Uint8List encode(List<IngestedFigure> figures) {
    final out = BytesBuilder(copy: false);
    for (final chunk in encodeChunks(figures)) {
      out.add(chunk);
    }
    return out.takeBytes();
  }

  /// Largest piece of a picture [encodeChunks] yields at once.
  static const int chunkBytes = 1 << 20;

  /// The pack as consecutive pieces whose concatenation is [encode]'s
  /// output: the header and index (small, freshly built), then each
  /// picture's bytes as views of the figure's own buffer — at most
  /// [chunkBytes] each, so a writer never copies more than that at once.
  static Iterable<Uint8List> encodeChunks(List<IngestedFigure> figures) sync* {
    yield encodeHead(figures);
    for (final f in figures) {
      final bytes = f.bytes;
      for (var o = 0; o < bytes.length; o += chunkBytes) {
        final end = o + chunkBytes < bytes.length
            ? o + chunkBytes
            : bytes.length;
        yield Uint8List.sublistView(bytes, o, end);
      }
    }
  }

  /// Header and index: everything before the pictures' data.
  static Uint8List encodeHead(List<IngestedFigure> figures) {
    final index = BytesBuilder(copy: false);
    var dataOffset = 0;
    for (final f in figures) {
      index
        ..add(_u32(f.anchor))
        ..add(_u32(f.width))
        ..add(_u32(f.height))
        ..add(_u32(dataOffset))
        ..add(_u32(f.bytes.length));
      _writeString(index, f.caption);
      _writeString(index, f.alt);
      dataOffset += f.bytes.length;
    }
    final indexBytes = index.takeBytes();
    return (BytesBuilder(copy: false)
          ..add(_magic)
          ..addByte(version)
          ..add(_u32(figures.length))
          ..add(_u32(indexBytes.length))
          ..add(indexBytes))
        .takeBytes();
  }

  /// (count, index length) from the first [headerBytes] bytes. Throws
  /// [FormatException] for anything that isn't a figure pack this version
  /// understands.
  static (int, int) decodeHeader(Uint8List header) {
    if (header.length < headerBytes) {
      throw const FormatException('Truncated figure pack');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (header[i] != _magic[i]) {
        throw const FormatException('Not a figure pack');
      }
    }
    if (header[4] != version) {
      throw FormatException('Unsupported figure pack version ${header[4]}');
    }
    final view = ByteData.sublistView(header);
    return (view.getUint32(5, Endian.little), view.getUint32(9, Endian.little));
  }

  /// The figures listed in [index] (the bytes after the header), with
  /// [BookFigure.offset] made absolute within the file. [fileLength], when
  /// known, drops entries whose data would run past the end of the file
  /// (a truncated pack loses its last pictures, never the book).
  static List<BookFigure> decodeIndex(
    Uint8List index,
    int count, {
    int? fileLength,
  }) {
    final dataStart = headerBytes + index.length;
    final view = ByteData.sublistView(index);
    final out = <BookFigure>[];
    var o = 0;
    try {
      for (var i = 0; i < count; i++) {
        final anchor = view.getUint32(o, Endian.little);
        final width = view.getUint32(o + 4, Endian.little);
        final height = view.getUint32(o + 8, Endian.little);
        final offset = view.getUint32(o + 12, Endian.little);
        final length = view.getUint32(o + 16, Endian.little);
        o += 20;
        final (caption, afterCaption) = _readString(index, o);
        final (alt, afterAlt) = _readString(index, afterCaption);
        o = afterAlt;
        final absolute = dataStart + offset;
        if (width == 0 || height == 0 || length == 0) continue;
        if (fileLength != null && absolute + length > fileLength) continue;
        out.add(
          BookFigure(
            anchor: anchor,
            width: width,
            height: height,
            caption: caption,
            alt: alt,
            offset: absolute,
            length: length,
          ),
        );
      }
    } on RangeError {
      // A damaged index: keep the figures read so far.
    } on FormatException {
      // Same.
    }
    out.sort((a, b) => a.anchor.compareTo(b.anchor));
    return out;
  }

  /// Decodes a whole pack held in memory (tests, small books).
  static List<BookFigure> decode(Uint8List data) {
    final (count, indexLength) = decodeHeader(data);
    if (headerBytes + indexLength > data.length) {
      throw const FormatException('Truncated figure pack');
    }
    return decodeIndex(
      Uint8List.sublistView(data, headerBytes, headerBytes + indexLength),
      count,
      fileLength: data.length,
    );
  }

  static Uint8List _u32(int v) {
    final b = ByteData(4)..setUint32(0, v, Endian.little);
    return b.buffer.asUint8List();
  }

  static void _writeString(BytesBuilder b, String? s) {
    final bytes = s == null || s.isEmpty ? const <int>[] : utf8.encode(s);
    var v = bytes.length;
    while (v >= 0x80) {
      b.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    b.addByte(v);
    b.add(bytes);
  }

  static (String?, int) _readString(Uint8List data, int offset) {
    var length = 0;
    var shift = 0;
    var pos = offset;
    while (true) {
      final byte = data[pos++];
      length |= (byte & 0x7F) << shift;
      if (byte & 0x80 == 0) break;
      shift += 7;
      if (shift > 28) throw const FormatException('Corrupt varint');
    }
    if (length == 0) return (null, pos);
    final s = utf8.decode(
      Uint8List.sublistView(data, pos, pos + length),
      allowMalformed: true,
    );
    return (s, pos + length);
  }
}
