import 'dart:typed_data';

import 'raw_block.dart';

/// What an extractor recovers from a source file, before cleanup.
class ExtractionResult {
  const ExtractionResult({
    required this.blocks,
    this.title,
    this.author,
    this.coverBytes,
    this.pageCount,
    this.language,
    this.publisher,
    this.description,
    this.warnings = const [],
  });

  final List<RawBlock> blocks;
  final String? title;
  final String? author;

  /// Embedded cover image (EPUB), if present.
  final Uint8List? coverBytes;

  /// The source's true page count when the format has one (PDF). Null for
  /// reflowable formats (EPUB/TXT/MD/DOCX), which have no fixed pages.
  final int? pageCount;

  /// Declared metadata where the format carries it (EPUB dc:*, PDF info).
  final String? language;
  final String? publisher;
  final String? description;

  /// Extractor-level caveats for the import report (e.g. a fixed-layout
  /// book whose text had to be pieced together).
  final List<String> warnings;
}

/// Thrown when a file cannot be imported at all (encrypted, scanned-only,
/// malformed beyond recovery). The message is shown to the user verbatim.
class ExtractionException implements Exception {
  const ExtractionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One per supported format. Extractors run inside the ingestion isolate
/// and must be pure Dart. Async because some parsers (EPUB) are.
// ignore: one_member_abstracts
abstract interface class Extractor {
  Future<ExtractionResult> extract(Uint8List bytes, {required String fileName});
}
