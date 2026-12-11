import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pipeline.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';

/// Shared harness for the per-format torture suites: runs a file through
/// extract → cleanup → tokenize exactly as the app does, and renders
/// blocks compactly so expectations read like the book.

final FrequencySet testFrequencies = FrequencySet(const [
  'the', 'of', 'and', 'to', 'a', 'in', 'is', 'it', 'was', 'he', 'she', //
  'understand', 'reading', 'sentence', 'wrapped', 'lines', 'paragraph',
]);

class Ingested {
  Ingested(this.extraction, this.blocks, this.tokens);

  final ExtractionResult extraction;
  final List<RawBlock> blocks;
  final List<Token> tokens;

  List<String> get texts => [for (final b in blocks) b.text];

  /// One line per block: `H2 Title`, `P[q c b] text` (q = quote,
  /// c = centered, b = break before).
  List<String> get described => [for (final b in blocks) describe(b)];
}

String describe(RawBlock b) {
  final flags = [
    if (b.quote) 'q',
    if (b.centered) 'c',
    if (b.breakBefore) 'b',
  ].join(' ');
  final kind = switch (b.kind) {
    BlockKind.heading => 'H${b.level ?? 1}',
    BlockKind.paragraph => 'P',
    BlockKind.line => 'L',
    BlockKind.figure => 'F',
  };
  return '$kind${flags.isEmpty ? '' : '[$flags]'} ${b.text}';
}

Future<Ingested> ingest(
  Extractor extractor,
  Uint8List bytes, {
  required String format,
  String? fileName,
}) async {
  final extraction = await extractor.extract(
    bytes,
    fileName: fileName ?? 'book.$format',
  );
  final blocks = CleanupPipeline.forFormat(
    format,
    testFrequencies,
  ).run(extraction.blocks, CleanupStats());
  final tokens = Tokenizer(testFrequencies).tokenize(blocks);
  return Ingested(extraction, blocks, tokens);
}

Uint8List utf8Bytes(String s) => Uint8List.fromList(utf8.encode(s));

Uint8List zipOf(Map<String, Object> files) {
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = content is String
        ? utf8.encode(content)
        : content as List<int>;
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// Tokens of the first block whose text starts with [prefix].
List<Token> tokensOfParagraph(Ingested ing, String prefix) {
  final index = ing.blocks.indexWhere((b) => b.text.startsWith(prefix));
  if (index < 0) throw StateError('no block starting "$prefix"');
  return ing.tokens.where((t) => t.paragraphIndex == index).toList();
}
