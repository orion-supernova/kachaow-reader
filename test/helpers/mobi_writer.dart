import 'dart:convert';
import 'dart:typed_data';

/// A minimal writer for synthetic Kindle/Palm files, so the MOBI reader
/// is tested against byte layouts built from the format description rather
/// than against binaries of unknown provenance.

void _u16(BytesBuilder b, int v) => b.add([(v >> 8) & 0xFF, v & 0xFF]);
void _u32(BytesBuilder b, int v) =>
    b.add([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);

Uint8List _pad(List<int> bytes, int length) {
  final out = Uint8List(length);
  out.setRange(0, bytes.length, bytes);
  return out;
}

/// A Palm database with [records].
Uint8List palmDb(String name, String typeCreator, List<List<int>> records) {
  final b = BytesBuilder();
  b.add(_pad(latin1.encode(name), 32));
  _u16(b, 0); // attributes
  _u16(b, 0); // version
  for (var i = 0; i < 6; i++) {
    _u32(b, 0); // dates, modnum, appinfo, sortinfo
  }
  b.add(latin1.encode(typeCreator));
  _u32(b, 0); // unique id seed
  _u32(b, 0); // next record list
  _u16(b, records.length);
  var offset = 78 + records.length * 8 + 2;
  for (var i = 0; i < records.length; i++) {
    _u32(b, offset);
    _u32(b, i * 2); // attributes + unique id
    offset += records[i].length;
  }
  _u16(b, 0);
  for (final r in records) {
    b.add(r);
  }
  return b.takeBytes();
}

/// Greedy PalmDOC LZ77 compressor (format-correct, not size-optimal):
/// back-references, the space+letter byte pair, and literal escapes.
Uint8List palmDocCompress(List<int> src) {
  final out = <int>[];
  var i = 0;
  while (i < src.length) {
    // Back-reference of 3..10 bytes within 2047.
    var bestLength = 0;
    var bestDistance = 0;
    final windowStart = i - 2047 < 0 ? 0 : i - 2047;
    for (var j = windowStart; j < i; j++) {
      var l = 0;
      while (l < 10 && i + l < src.length && src[j + l] == src[i + l]) {
        l++;
      }
      if (l > bestLength) {
        bestLength = l;
        bestDistance = i - j;
      }
    }
    if (bestLength >= 3) {
      final pair = 0x8000 | (bestDistance << 3) | (bestLength - 3);
      out
        ..add(pair >> 8)
        ..add(pair & 0xFF);
      i += bestLength;
      continue;
    }
    final c = src[i];
    if (c == 0x20 &&
        i + 1 < src.length &&
        src[i + 1] >= 0x40 &&
        src[i + 1] <= 0x7F) {
      out.add(src[i + 1] ^ 0x80);
      i += 2;
    } else if (c == 0 || (c >= 0x09 && c <= 0x7F)) {
      out.add(c);
      i++;
    } else {
      out
        ..add(1)
        ..add(c);
      i++;
    }
  }
  return Uint8List.fromList(out);
}

/// Record 0: PalmDOC header + MOBI header + optional EXTH + full name.
Uint8List mobiRecord0({
  int compression = 2,
  required int textLength,
  required int textRecords,
  int encryption = 0,
  int encoding = 65001,
  int version = 6,
  int extraFlags = 0,
  String fullName = 'Synthetic Book',
  Map<int, List<List<int>>> exth = const {},
  int firstImage = 0xFFFFFFFF,
  int huffOffset = 0,
  int huffCount = 0,
  int fdst = 0xFFFFFFFF,
  int skeleton = 0xFFFFFFFF,
  int fragment = 0xFFFFFFFF,
}) {
  const headerLength = 264;
  final r = Uint8List(16 + headerLength);
  final v = ByteData.sublistView(r);
  v
    ..setUint16(0, compression)
    ..setUint32(4, textLength)
    ..setUint16(8, textRecords)
    ..setUint16(10, 4096)
    ..setUint16(12, encryption);
  r.setRange(16, 20, latin1.encode('MOBI'));
  v
    ..setUint32(20, headerLength)
    ..setUint32(24, 2)
    ..setUint32(28, encoding)
    ..setUint32(36, version)
    ..setUint32(80, textRecords + 1)
    ..setUint32(108, firstImage)
    ..setUint32(112, huffOffset)
    ..setUint32(116, huffCount)
    ..setUint32(128, exth.isEmpty ? 0 : 0x40)
    ..setUint32(0xC0, fdst)
    ..setUint16(0xF2, extraFlags)
    ..setUint32(0xF8, fragment)
    ..setUint32(0xFC, skeleton);

  final exthBytes = BytesBuilder();
  if (exth.isNotEmpty) {
    final recs = BytesBuilder();
    var count = 0;
    exth.forEach((type, values) {
      for (final value in values) {
        _u32(recs, type);
        _u32(recs, value.length + 8);
        recs.add(value);
        count++;
      }
    });
    final body = recs.takeBytes();
    exthBytes.add(latin1.encode('EXTH'));
    _u32(exthBytes, 12 + body.length);
    _u32(exthBytes, count);
    exthBytes.add(body);
    while (exthBytes.length % 4 != 0) {
      exthBytes.addByte(0);
    }
  }
  final exthData = exthBytes.takeBytes();
  final name = utf8.encode(fullName);
  v
    ..setUint32(84, r.length + exthData.length)
    ..setUint32(88, name.length);
  return Uint8List.fromList([...r, ...exthData, ...name, 0, 0]);
}

/// Splits [text] into compressed text records with trailing entries: a
/// multibyte byte (0 = no overlap) and one 3-byte TBS entry, as flagged by
/// `extraFlags = 3`.
List<Uint8List> textRecords(
  List<int> text, {
  int chunk = 64,
  bool compress = true,
  bool trailing = true,
}) {
  final out = <Uint8List>[];
  for (var i = 0; i < text.length; i += chunk) {
    final part = text.sublist(
      i,
      i + chunk > text.length ? text.length : i + chunk,
    );
    final body = compress ? palmDocCompress(part) : part;
    out.add(
      Uint8List.fromList([
        ...body,
        if (trailing) ...[0x00, 0x01, 0x02, 0x83],
      ]),
    );
  }
  return out;
}

List<int> varint(int value) {
  final groups = <int>[value & 0x7F];
  var v = value >> 7;
  while (v > 0) {
    groups.insert(0, v & 0x7F);
    v >>= 7;
  }
  groups[groups.length - 1] |= 0x80;
  return groups;
}

/// An INDX index as two records (main header with TAGX, one data record).
/// [tags] are (tag, values per entry, mask, end flag); each entry is
/// (label, control byte, values).
List<Uint8List> indx(
  List<(int, int, int, int)> tags,
  List<(String, int, List<int>)> entries,
) {
  const headerLength = 192;
  Uint8List header({required int start, required int count}) {
    final h = Uint8List(headerLength);
    final v = ByteData.sublistView(h);
    h.setRange(0, 4, latin1.encode('INDX'));
    v
      ..setUint32(4, headerLength)
      ..setUint32(20, start)
      ..setUint32(24, count)
      ..setUint32(28, 65001)
      ..setUint32(36, entries.length);
    return h;
  }

  final tagx = BytesBuilder()..add(latin1.encode('TAGX'));
  _u32(tagx, 12 + tags.length * 4);
  _u32(tagx, 1);
  for (final (t, n, m, e) in tags) {
    tagx.add([t, n, m, e]);
  }
  final main = [...header(start: 0, count: 1), ...tagx.takeBytes()];

  final body = BytesBuilder();
  final positions = <int>[];
  for (final (label, control, values) in entries) {
    positions.add(headerLength + body.length);
    final l = latin1.encode(label);
    body
      ..addByte(l.length)
      ..add(l)
      ..addByte(control);
    for (final value in values) {
      body.add(varint(value));
    }
  }
  final entryBytes = body.takeBytes();
  final idxtOffset = headerLength + entryBytes.length;
  final idxt = BytesBuilder()..add(latin1.encode('IDXT'));
  for (final p in positions) {
    _u16(idxt, p);
  }
  final data = [
    ...header(start: idxtOffset, count: entries.length),
    ...entryBytes,
    ...idxt.takeBytes(),
  ];
  return [Uint8List.fromList(main), Uint8List.fromList(data)];
}

/// The FDST record for [flows] (start, end) byte ranges.
Uint8List fdst(List<(int, int)> flows) {
  final b = BytesBuilder()..add(latin1.encode('FDST'));
  _u32(b, 12);
  _u32(b, flows.length);
  for (final (s, e) in flows) {
    _u32(b, s);
    _u32(b, e);
  }
  return b.takeBytes();
}

/// A KF8 book half: record 0, text records, FDST, SKEL and FRAG indexes.
/// Each file is (skeleton, fragments): fragments are inserted, in order,
/// at the skeleton's `<!--i-->` marker, or else just before `</body>`.
List<Uint8List> kf8Records(
  List<(String, List<String>)> files, {
  String css = 'p { margin: 0 }',
  Map<int, List<List<int>>> exth = const {},
  bool withIndexes = true,
}) {
  final raw = BytesBuilder();
  final skelEntries = <(String, int, List<int>)>[];
  final fragEntries = <(String, int, List<int>)>[];
  var fileNumber = 0;
  for (final (skeleton, fragments) in files) {
    final skelBytes = utf8.encode(skeleton);
    final skelStart = raw.length;
    raw.add(skelBytes);
    final mark = skeleton.contains('<!--i-->')
        ? skeleton.indexOf('<!--i-->')
        : skeleton.indexOf('</body>');
    var insertAt = skelStart + utf8.encode(skeleton.substring(0, mark)).length;
    for (final fragment in fragments) {
      final f = utf8.encode(fragment);
      fragEntries.add((
        '$insertAt'.padLeft(10, '0'),
        0x0F,
        [0, fileNumber, fragEntries.length, raw.length, f.length],
      ));
      raw.add(f);
      insertAt += f.length;
    }
    skelEntries.add((
      'SKEL${fileNumber.toString().padLeft(10, '0')}',
      0x05,
      [fragments.length, skelStart, skelBytes.length],
    ));
    fileNumber++;
  }
  final flow0 = raw.takeBytes();
  final cssBytes = utf8.encode(css);
  final text = [...flow0, ...cssBytes];
  final records = textRecords(text, chunk: 100);

  final fdstIndex = records.length + 1;
  final skel = indx([
    (1, 1, 0x03, 0),
    (6, 2, 0x0C, 0),
    (0, 0, 0, 1),
  ], skelEntries);
  final frag = indx([
    (2, 1, 0x01, 0),
    (3, 1, 0x02, 0),
    (4, 1, 0x04, 0),
    (6, 2, 0x08, 0),
    (0, 0, 0, 1),
  ], fragEntries);
  final record0 = mobiRecord0(
    textLength: text.length,
    textRecords: records.length,
    version: 8,
    extraFlags: 3,
    exth: exth,
    fdst: fdstIndex,
    skeleton: withIndexes ? fdstIndex + 1 : 0xFFFFFFFF,
    fragment: withIndexes ? fdstIndex + 3 : 0xFFFFFFFF,
  );
  return [
    record0,
    ...records,
    fdst([(0, flow0.length), (flow0.length, text.length)]),
    ...skel,
    ...frag,
  ];
}
