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

/// Decodes text bytes, tolerating a UTF-8 BOM and falling back to Latin-1
/// when the content is not valid UTF-8.
String decodeTextBytes(Uint8List bytes) {
  var data = bytes;
  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    data = Uint8List.sublistView(data, 3);
  }
  try {
    return utf8.decode(data);
  } on FormatException {
    return latin1.decode(data);
  }
}

String titleFromFileName(String fileName) {
  var name = fileName;
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  if (slash >= 0) name = name.substring(slash + 1);
  final dot = name.lastIndexOf('.');
  if (dot > 0) name = name.substring(0, dot);
  return name.replaceAll(RegExp(r'[_\-]+'), ' ').trim();
}
