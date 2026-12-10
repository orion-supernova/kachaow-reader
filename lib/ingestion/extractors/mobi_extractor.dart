import 'dart:convert';
import 'dart:typed_data';

import 'package:html/parser.dart' as html_parser;

import '../cleanup/cleanup_pass.dart';
import '../cleanup/line_merge_pass.dart';
import 'extractor.dart';
import 'html_blocks.dart';
import 'raw_block.dart';
import 'text_decoding.dart';
import 'txt_extractor.dart' show PlainTextStructurer, titleFromFileName;

/// Kindle books: `.mobi`, `.azw`, `.azw3`, `.prc` (and plain PalmDOC
/// `.pdb`) — unencrypted only.
///
/// All are Palm databases: a header, a record table, then records.
/// Record 0 holds the PalmDOC header (compression, text length, record
/// count, encryption) followed by the MOBI header and its EXTH metadata
/// (title 503, author 100, language 524, publisher 101, description 103,
/// cover 201). Text records follow, each compressed on its own (PalmDOC
/// LZ77, or HUFF/CDIC Huffman dictionaries) and padded with trailing
/// entries the `extra_flags` field says how to strip.
///
/// * **MOBI 6** text is one HTML-ish stream: `<mbp:pagebreak/>` separates
///   chapters, `filepos` links point into it. Each chapter goes through
///   the shared XHTML converter; a navigation page made of `filepos` links
///   is dropped.
/// * **KF8** (AZW3, or the second half of a "joint" MOBI after a
///   `BOUNDARY` record) stores its XHTML files as skeletons plus fragments
///   (SKEL/FRAG indexes) inside the first flow of the FDST table; files are
///   reassembled the way Kindle does before conversion. If the indexes are
///   unreadable, the flow is split at its `<html>` starts instead.
class MobiExtractor implements Extractor {
  const MobiExtractor();

  @override
  Future<ExtractionResult> extract(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final db = _PalmDb.parse(bytes);
    if (db.type == 'TEXtREAd') return _palmDoc(db, fileName);
    if (db.type != 'BOOKMOBI') {
      throw ExtractionException(
        'This Palm e-book format (${db.type.trim()}) is not supported.',
      );
    }

    final header = _MobiHeader.parse(db, 0);
    if (header.encryption != 0) {
      throw const ExtractionException(
        'This Kindle book is DRM-protected and cannot be imported.',
      );
    }

    // Prefer the KF8 half of a joint file: it carries real XHTML.
    var content = header;
    if (header.version < 8) {
      final boundary = db.boundaryIndex();
      if (boundary != null && boundary + 1 < db.count) {
        try {
          final kf8 = _MobiHeader.parse(db, boundary + 1);
          if (kf8.version >= 8 && kf8.encryption == 0) content = kf8;
        } on FormatException {
          content = header;
        }
      }
    }

    List<RawBlock> blocks;
    try {
      final raw = content.text(db);
      blocks = content.version >= 8
          ? _kf8Blocks(db, content, raw)
          : _mobi6Blocks(content.decode(raw));
    } on FormatException catch (e) {
      throw ExtractionException(
        'This Kindle book is damaged and could not be read. (${e.message})',
      );
    }
    blocks = PlainTextStructurer.stripGutenbergBlocks(blocks);
    if (blocks.isEmpty) {
      throw const ExtractionException(
        'No readable text was found in this book.',
      );
    }

    final exth = header.exth.isNotEmpty ? header.exth : content.exth;
    String? exthString(int type) {
      final values = exth[type];
      if (values == null || values.isEmpty) return null;
      final s = header.decode(values.first).trim();
      return s.isEmpty ? null : s;
    }

    final authors = [
      for (final a in exth[100] ?? const <Uint8List>[]) header.decode(a).trim(),
    ].where((a) => a.isNotEmpty).toList();

    return ExtractionResult(
      blocks: blocks,
      title:
          exthString(503) ??
          (header.fullName.isNotEmpty ? header.fullName : null) ??
          titleFromFileName(fileName),
      author: authors.isEmpty ? null : authors.join(', '),
      language: exthString(524),
      publisher: exthString(101),
      description: exthString(103),
      coverBytes: _cover(db, header),
    );
  }

  /// Plain PalmDOC: compressed text, no markup.
  ExtractionResult _palmDoc(_PalmDb db, String fileName) {
    final header = _MobiHeader.parse(db, 0);
    if (header.encryption != 0) {
      throw const ExtractionException(
        'This e-book is DRM-protected and cannot be imported.',
      );
    }
    final text = decodeTextBytes(header.text(db));
    final structured = PlainTextStructurer.structure(text);
    // The cleanup chain for this format is the paragraph one, so the
    // physical lines are merged here.
    final blocks = const LineMergePass().run(structured.blocks, CleanupStats());
    final name = db.name.isNotEmpty ? db.name : null;
    return ExtractionResult(
      blocks: blocks,
      title: structured.title ?? name ?? titleFromFileName(fileName),
      author: structured.author,
    );
  }

  static Uint8List? _cover(_PalmDb db, _MobiHeader header) {
    final offset = header.exth[201]?.firstOrNull;
    if (offset == null || offset.length < 4) return null;
    final index =
        header.firstImageIndex + ByteData.sublistView(offset).getUint32(0);
    if (header.firstImageIndex <= 0 || index >= db.count) return null;
    final data = db.record(index);
    final isImage =
        data.length > 4 &&
        ((data[0] == 0xFF && data[1] == 0xD8) ||
            (data[0] == 0x89 && data[1] == 0x50) ||
            (data[0] == 0x47 && data[1] == 0x49));
    return isImage ? Uint8List.fromList(data) : null;
  }

  // -----------------------------------------------------------------
  // MOBI 6
  // -----------------------------------------------------------------

  static final RegExp _pageBreak = RegExp(
    r'<mbp:pagebreak\s*/?>',
    caseSensitive: false,
  );

  static List<RawBlock> _mobi6Blocks(String html) {
    final chapters = html.split(_pageBreak);
    final blocks = <RawBlock>[];
    for (final chapter in chapters) {
      if (_isNavigationPage(chapter, 'filepos')) continue;
      _appendChapter(blocks, const HtmlBlockConverter().convert(chapter));
    }
    return blocks;
  }

  /// Appends a chapter's blocks; a chapter after the first starts with a
  /// section break unless it opens with a heading (which marks it).
  static void _appendChapter(List<RawBlock> out, List<RawBlock> chapter) {
    if (chapter.isEmpty) return;
    var first = chapter.first;
    if (out.isNotEmpty && first.kind != BlockKind.heading) {
      first = first.withStructure(breakBefore: true);
    }
    out
      ..add(first)
      ..addAll(chapter.skip(1));
  }

  /// A page that is mostly links into the book (an inline table of
  /// contents): `filepos` links in MOBI 6, `kindle:pos` links in KF8.
  static bool _isNavigationPage(String html, String marker) {
    if (!html.contains(marker)) return false;
    final document = html_parser.parse(html);
    final body = document.body;
    if (body == null) return false;
    final total = body.text.replaceAll(RegExp(r'\s+'), '').length;
    if (total == 0) return false;
    var linked = 0;
    var links = 0;
    for (final a in body.querySelectorAll('a')) {
      final target =
          '${a.attributes['filepos'] ?? ''}${a.attributes['href'] ?? ''}';
      if (marker == 'filepos'
          ? a.attributes.containsKey('filepos')
          : target.contains(marker)) {
        links++;
        linked += a.text.replaceAll(RegExp(r'\s+'), '').length;
      }
    }
    return links >= 3 && linked * 10 >= total * 7;
  }

  // -----------------------------------------------------------------
  // KF8
  // -----------------------------------------------------------------

  static List<RawBlock> _kf8Blocks(_PalmDb db, _MobiHeader h, Uint8List raw) {
    // Flow 0 of the FDST is the XHTML; later flows are CSS/SVG.
    var flow = raw;
    if (h.fdstIndex != _none) {
      final fdst = db.record(h.start + h.fdstIndex);
      if (fdst.length >= 12 && ascii.decode(fdst.sublist(0, 4)) == 'FDST') {
        final view = ByteData.sublistView(fdst);
        final sections = view.getUint32(8);
        if (sections >= 1 && fdst.length >= 20) {
          final start = view.getUint32(12);
          final end = view.getUint32(16);
          if (start <= end && end <= raw.length) {
            flow = Uint8List.sublistView(raw, start, end);
          }
        }
      }
    }

    List<Uint8List>? parts;
    try {
      parts = _reassemble(db, h, flow);
    } on Object {
      parts = null;
    }
    final files = parts != null && parts.isNotEmpty
        ? [for (final p in parts) h.decode(p)]
        : _splitFiles(h.decode(flow));

    final blocks = <RawBlock>[];
    for (final file in files) {
      if (_isNavigationPage(file, 'kindle:pos')) continue;
      _appendChapter(blocks, const HtmlBlockConverter().convert(file));
    }
    return blocks;
  }

  /// Rebuilds the XHTML files from skeletons and fragments (as KindleGen
  /// split them): each skeleton gets its fragments inserted, in order, at
  /// the positions the FRAG index records.
  static List<Uint8List>? _reassemble(
    _PalmDb db,
    _MobiHeader h,
    Uint8List text,
  ) {
    if (h.skeletonIndex == _none || h.fragmentIndex == _none) return null;
    final skeletons = _Indx.read(db, h.start + h.skeletonIndex);
    final fragments = _Indx.read(db, h.start + h.fragmentIndex);
    if (skeletons.isEmpty) return null;

    final parts = <Uint8List>[];
    var fragPtr = 0;
    for (final (_, tags) in skeletons) {
      final fragCount = tags[1]?.first ?? 0;
      final pos = tags[6]!;
      final skelStart = pos[0];
      final skelLength = pos[1];
      var skeleton = text.sublist(skelStart, skelStart + skelLength).toList();
      var basePtr = skelStart + skelLength;
      for (var i = 0; i < fragCount && fragPtr < fragments.length; i++) {
        final (label, fragTags) = fragments[fragPtr++];
        final insertPos = int.parse(ascii.decode(label)) - skelStart;
        final length = fragTags[6]![1];
        final slice = text.sublist(basePtr, basePtr + length);
        final at = insertPos.clamp(0, skeleton.length);
        skeleton = [
          ...skeleton.sublist(0, at),
          ...slice,
          ...skeleton.sublist(at),
        ];
        basePtr += length;
      }
      parts.add(Uint8List.fromList(skeleton));
    }
    return parts;
  }

  /// Fallback when the indexes can't be read: the flow is the skeletons
  /// and fragments in file order, so split it at each `<html` start.
  static List<String> _splitFiles(String flow) {
    final starts = RegExp(
      r'<html[\s>]',
      caseSensitive: false,
    ).allMatches(flow).map((m) => m.start).toList();
    if (starts.length <= 1) return [flow];
    return [
      for (var i = 0; i < starts.length; i++)
        flow.substring(
          starts[i],
          i + 1 < starts.length ? starts[i + 1] : flow.length,
        ),
    ];
  }
}

const int _none = 0xFFFFFFFF;

int _u16(Uint8List b, int offset) {
  if (offset < 0 || offset + 2 > b.length) {
    throw const FormatException('truncated header');
  }
  return (b[offset] << 8) | b[offset + 1];
}

int _u32(Uint8List b, int offset) {
  if (offset < 0 || offset + 4 > b.length) {
    throw const FormatException('truncated header');
  }
  return (b[offset] << 24) |
      (b[offset + 1] << 16) |
      (b[offset + 2] << 8) |
      b[offset + 3];
}

/// The Palm database container: name, type/creator, record table.
class _PalmDb {
  _PalmDb(this.bytes, this.name, this.type, this.offsets);

  final Uint8List bytes;
  final String name;
  final String type;
  final List<int> offsets;

  int get count => offsets.length;

  static _PalmDb parse(Uint8List bytes) {
    if (bytes.length < 86) {
      throw const ExtractionException(
        'This file is too short to be an e-book.',
      );
    }
    final nameEnd = bytes.sublist(0, 32).indexOf(0);
    final name = latin1
        .decode(bytes.sublist(0, nameEnd < 0 ? 32 : nameEnd))
        .replaceAll('_', ' ')
        .trim();
    final type = latin1.decode(bytes.sublist(60, 68));
    final count = _u16(bytes, 76);
    if (78 + count * 8 > bytes.length || count == 0) {
      throw const ExtractionException(
        'This file is not a valid Kindle/Palm e-book.',
      );
    }
    final offsets = [for (var i = 0; i < count; i++) _u32(bytes, 78 + i * 8)];
    return _PalmDb(bytes, name, type, offsets);
  }

  Uint8List record(int index) {
    if (index < 0 || index >= offsets.length) {
      throw FormatException('record $index out of range');
    }
    final start = offsets[index];
    final end = index + 1 < offsets.length ? offsets[index + 1] : bytes.length;
    if (start > end || end > bytes.length) {
      throw FormatException('record $index is corrupt');
    }
    return Uint8List.sublistView(bytes, start, end);
  }

  /// The "BOUNDARY" record that separates the MOBI 6 and KF8 halves of a
  /// joint file.
  int? boundaryIndex() {
    for (var i = 1; i < count; i++) {
      final start = offsets[i];
      if (start + 8 <= bytes.length &&
          bytes[start] == 0x42 && // B
          latin1.decode(bytes.sublist(start, start + 8)) == 'BOUNDARY') {
        return i;
      }
    }
    return null;
  }
}

/// PalmDOC + MOBI + EXTH headers of one book half (record [start]).
class _MobiHeader {
  _MobiHeader._(this.start, this.record0);

  final int start;
  final Uint8List record0;
  int compression = 1;
  int textLength = 0;
  int textRecords = 0;
  int encryption = 0;
  int encoding = 1252;
  int version = 0;
  int extraFlags = 0;
  int huffOffset = 0;
  int huffCount = 0;
  int firstImageIndex = 0;
  int fdstIndex = _none;
  int skeletonIndex = _none;
  int fragmentIndex = _none;
  String fullName = '';
  final Map<int, List<Uint8List>> exth = {};

  static _MobiHeader parse(_PalmDb db, int start) {
    final r = db.record(start);
    final h = _MobiHeader._(start, r)
      ..compression = _u16(r, 0)
      ..textLength = _u32(r, 4)
      ..textRecords = _u16(r, 8)
      ..encryption = _u16(r, 12);
    if (r.length >= 24 && latin1.decode(r.sublist(16, 20)) == 'MOBI') {
      final length = _u32(r, 20);
      h
        ..encoding = _u32(r, 28)
        ..version = _u32(r, 36);
      if (r.length >= 120) {
        h
          ..firstImageIndex = _u32(r, 108)
          ..huffOffset = _u32(r, 112)
          ..huffCount = _u32(r, 116);
      }
      final end = 16 + length;
      if (length >= 0xE4 && r.length >= 0xF4 && h.version >= 5) {
        h.extraFlags = _u16(r, 0xF2);
      }
      if (h.version >= 8) {
        if (end >= 0xC4 && r.length >= 0xC4) h.fdstIndex = _u32(r, 0xC0);
        if (end >= 0x100 && r.length >= 0x100) {
          h
            ..fragmentIndex = _u32(r, 0xF8)
            ..skeletonIndex = _u32(r, 0xFC);
        }
      }
      if (r.length >= 92) {
        final nameOffset = _u32(r, 84);
        final nameLength = _u32(r, 88);
        if (nameOffset + nameLength <= r.length) {
          h.fullName = h
              .decode(r.sublist(nameOffset, nameOffset + nameLength))
              .trim();
        }
      }
      if (r.length >= 132 && _u32(r, 128) & 0x40 != 0) h._readExth(end);
    }
    return h;
  }

  void _readExth(int offset) {
    final r = record0;
    if (offset + 12 > r.length ||
        latin1.decode(r.sublist(offset, offset + 4)) != 'EXTH') {
      return;
    }
    final count = _u32(r, offset + 8);
    var p = offset + 12;
    for (var i = 0; i < count && p + 8 <= r.length; i++) {
      final type = _u32(r, p);
      final length = _u32(r, p + 4);
      if (length < 8 || p + length > r.length) break;
      exth.putIfAbsent(type, () => []).add(r.sublist(p + 8, p + length));
      p += length;
    }
  }

  String decode(List<int> bytes) => encoding == 65001
      ? utf8.decode(bytes, allowMalformed: true)
      : decodeWithCharset(Uint8List.fromList(bytes), 'cp$encoding') ??
            decodeSingleByte(bytes, 'cp1252');

  /// All text records, trailing entries stripped, decompressed and
  /// concatenated (as bytes: a character may straddle two records).
  Uint8List text(_PalmDb db) {
    _HuffCdic? huff;
    if (compression == 17480) {
      huff = _HuffCdic.load(db, start + huffOffset, huffCount);
    } else if (compression != 1 && compression != 2) {
      throw const ExtractionException(
        'This MOBI uses an unsupported compression.',
      );
    }
    final out = BytesBuilder(copy: false);
    for (var i = 1; i <= textRecords && start + i < db.count; i++) {
      var data = db.record(start + i);
      data = Uint8List.sublistView(data, 0, data.length - _trailingSize(data));
      out.add(switch (compression) {
        2 => palmDocDecompress(data),
        17480 => huff!.unpack(data),
        _ => data,
      });
    }
    final all = out.takeBytes();
    return textLength > 0 && textLength < all.length
        ? Uint8List.sublistView(all, 0, textLength)
        : all;
  }

  /// Bytes of trailing entries (TBS indexing data, multibyte overlap) at
  /// the end of a text record, as flagged by `extra_flags`.
  int _trailingSize(Uint8List data) {
    var size = 0;
    var flags = extraFlags >> 1;
    while (flags != 0) {
      if (flags & 1 != 0) {
        // A size stored as a forward varint ending at the record's end,
        // its first byte marked with the high bit.
        var value = 0;
        final end = data.length - size;
        for (var k = end - 4 < 0 ? 0 : end - 4; k < end; k++) {
          final v = data[k];
          if (v & 0x80 != 0) value = 0;
          value = (value << 7) | (v & 0x7F);
        }
        size += value;
      }
      flags >>= 1;
    }
    if (extraFlags & 1 != 0 && data.length - size - 1 >= 0) {
      size += (data[data.length - size - 1] & 0x3) + 1;
    }
    return size.clamp(0, data.length);
  }
}

/// PalmDOC LZ77 ("compression 2").
Uint8List palmDocDecompress(Uint8List src) {
  final out = BytesBuilder(copy: false);
  final buffer = <int>[];
  var i = 0;
  final n = src.length;
  while (i < n) {
    final c = src[i++];
    if (c == 0 || (c >= 0x09 && c <= 0x7F)) {
      buffer.add(c);
    } else if (c <= 0x08) {
      for (var k = 0; k < c && i < n; k++) {
        buffer.add(src[i++]);
      }
    } else if (c <= 0xBF) {
      if (i >= n) break;
      final pair = (c << 8) | src[i++];
      final distance = (pair >> 3) & 0x7FF;
      final length = (pair & 0x7) + 3;
      if (distance == 0 || distance > buffer.length) continue;
      for (var k = 0; k < length; k++) {
        buffer.add(buffer[buffer.length - distance]);
      }
    } else {
      buffer
        ..add(0x20)
        ..add(c ^ 0x80);
    }
  }
  out.add(buffer);
  return out.takeBytes();
}

/// MOBI Huffman/dictionary decompression ("compression 17480"): a HUFF
/// record with code tables, CDIC records with the phrase dictionary;
/// phrases may themselves be compressed (expanded lazily, then cached).
class _HuffCdic {
  _HuffCdic(this._dict1, this._minCode, this._maxCode, this._dictionary);

  final List<(int, bool, int)> _dict1;
  final List<int> _minCode;
  final List<int> _maxCode;
  final List<(Uint8List, bool)> _dictionary;

  static _HuffCdic load(_PalmDb db, int huffIndex, int count) {
    final huff = db.record(huffIndex);
    if (huff.length < 24 || latin1.decode(huff.sublist(0, 4)) != 'HUFF') {
      throw const ExtractionException(
        'This MOBI uses an unsupported compression.',
      );
    }
    final off1 = _u32(huff, 8);
    final off2 = _u32(huff, 12);
    final dict1 = <(int, bool, int)>[];
    for (var i = 0; i < 256; i++) {
      final v = _u32(huff, off1 + i * 4);
      final codeLength = v & 0x1F;
      final term = v & 0x80 != 0;
      var maxCode = v >> 8;
      if (codeLength == 0) throw const FormatException('bad HUFF table');
      if (codeLength <= 8 && !term) throw const FormatException('bad HUFF');
      maxCode = ((maxCode + 1) << (32 - codeLength)) - 1;
      dict1.add((codeLength, term, maxCode));
    }
    final minCode = <int>[0];
    final maxCodes = <int>[0];
    for (var l = 1; l <= 32; l++) {
      final min = _u32(huff, off2 + (l - 1) * 8);
      final max = _u32(huff, off2 + (l - 1) * 8 + 4);
      minCode.add(min << (32 - l));
      maxCodes.add(((max + 1) << (32 - l)) - 1);
    }

    final dictionary = <(Uint8List, bool)>[];
    for (var c = 1; c < count; c++) {
      final cdic = db.record(huffIndex + c);
      if (cdic.length < 16 || latin1.decode(cdic.sublist(0, 4)) != 'CDIC') {
        throw const FormatException('bad CDIC record');
      }
      final phrases = _u32(cdic, 8);
      final bits = _u32(cdic, 12);
      final remaining = phrases - dictionary.length;
      final n = remaining < (1 << bits) ? remaining : (1 << bits);
      for (var k = 0; k < n; k++) {
        final off = _u16(cdic, 16 + k * 2);
        final blen = _u16(cdic, 16 + off);
        final len = blen & 0x7FFF;
        final from = 18 + off;
        if (from + len > cdic.length) throw const FormatException('bad CDIC');
        dictionary.add((
          Uint8List.sublistView(cdic, from, from + len),
          blen & 0x8000 != 0,
        ));
      }
    }
    return _HuffCdic(dict1, minCode, maxCodes, dictionary);
  }

  Uint8List unpack(Uint8List data, [int depth = 0]) {
    if (depth > 32) throw const FormatException('HUFF recursion too deep');
    final out = BytesBuilder(copy: false);
    var bitsLeft = data.length * 8;
    var pos = 0; // bit position
    int peek32(int bit) {
      // 32 bits starting at [bit], zero-padded past the end.
      var value = 0;
      final byte = bit >> 3;
      final shift = bit & 7;
      for (var k = 0; k < 5; k++) {
        final b = byte + k < data.length ? data[byte + k] : 0;
        value = (value << 8) | b;
      }
      return (value >> (8 - shift)) & 0xFFFFFFFF;
    }

    while (true) {
      final code = peek32(pos);
      var (codeLength, term, maxCode) = _dict1[code >> 24];
      if (!term) {
        while (codeLength < 32 && code < _minCode[codeLength]) {
          codeLength++;
        }
        maxCode = _maxCode[codeLength];
      }
      pos += codeLength;
      bitsLeft -= codeLength;
      if (bitsLeft < 0) break;
      final r = (maxCode - code) >> (32 - codeLength);
      if (r < 0 || r >= _dictionary.length) {
        throw const FormatException('bad HUFF code');
      }
      var (slice, expanded) = _dictionary[r];
      if (!expanded) {
        slice = unpack(slice, depth + 1);
        _dictionary[r] = (slice, true);
      }
      out.add(slice);
    }
    return out.takeBytes();
  }
}

/// A MOBI INDX index: entries of (label, tag → values).
abstract final class _Indx {
  static List<(Uint8List, Map<int, List<int>>)> read(_PalmDb db, int index) {
    final main = db.record(index);
    if (latin1.decode(main.sublist(0, 4)) != 'INDX') {
      throw const FormatException('not an INDX record');
    }
    final headerLength = _u32(main, 4);
    final count = _u32(main, 24);

    // TAGX table: (tag, values per entry, mask, end flag).
    final tags = <(int, int, int, int)>[];
    var controlBytes = 0;
    if (latin1.decode(main.sublist(headerLength, headerLength + 4)) == 'TAGX') {
      final first = _u32(main, headerLength + 4);
      controlBytes = _u32(main, headerLength + 8);
      for (var i = 12; i < first; i += 4) {
        final p = headerLength + i;
        tags.add((main[p], main[p + 1], main[p + 2], main[p + 3]));
      }
    }

    final out = <(Uint8List, Map<int, List<int>>)>[];
    for (var i = index + 1; i <= index + count; i++) {
      final data = db.record(i);
      final idxt = _u32(data, 20);
      final entries = _u32(data, 24);
      final positions = [
        for (var j = 0; j < entries; j++) _u16(data, idxt + 4 + 2 * j),
        idxt,
      ];
      for (var j = 0; j < entries; j++) {
        final start = positions[j];
        final end = positions[j + 1];
        final labelLength = data[start];
        final label = data.sublist(start + 1, start + 1 + labelLength);
        out.add((
          label,
          _tagMap(controlBytes, tags, data, start + 1 + labelLength, end),
        ));
      }
    }
    return out;
  }

  static (int, int) _varint(Uint8List data, int offset) {
    var value = 0;
    var consumed = 0;
    while (true) {
      final v = data[offset + consumed];
      consumed++;
      value = (value << 7) | (v & 0x7F);
      if (v & 0x80 != 0 || consumed >= 5) break;
    }
    return (consumed, value);
  }

  static Map<int, List<int>> _tagMap(
    int controlBytes,
    List<(int, int, int, int)> table,
    Uint8List data,
    int start,
    int end,
  ) {
    final found = <(int, int?, int?, int)>[];
    var control = 0;
    var dataStart = start + controlBytes;
    for (final (tag, perEntry, mask, endFlag) in table) {
      if (endFlag == 1) {
        control++;
        continue;
      }
      var value = data[start + control] & mask;
      if (value == 0) continue;
      if (value == mask) {
        if (_bitCount(mask) > 1) {
          final (consumed, length) = _varint(data, dataStart);
          dataStart += consumed;
          found.add((tag, null, length, perEntry));
        } else {
          found.add((tag, 1, null, perEntry));
        }
      } else {
        var m = mask;
        while (m & 1 == 0) {
          m >>= 1;
          value >>= 1;
        }
        found.add((tag, value, null, perEntry));
      }
    }
    final map = <int, List<int>>{};
    for (final (tag, valueCount, valueBytes, perEntry) in found) {
      final values = <int>[];
      if (valueCount != null) {
        for (var k = 0; k < valueCount * perEntry; k++) {
          final (consumed, v) = _varint(data, dataStart);
          dataStart += consumed;
          values.add(v);
        }
      } else {
        var total = 0;
        while (total < valueBytes! && dataStart < end) {
          final (consumed, v) = _varint(data, dataStart);
          dataStart += consumed;
          total += consumed;
          values.add(v);
        }
      }
      map[tag] = values;
    }
    return map;
  }

  static int _bitCount(int v) {
    var c = 0;
    for (var x = v; x != 0; x >>= 1) {
      c += x & 1;
    }
    return c;
  }
}
