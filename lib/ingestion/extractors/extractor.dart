import 'dart:typed_data';

import '../../models/import_issue.dart';
import 'raw_block.dart';

export '../../models/import_issue.dart';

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
    this.sourceUrl,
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

  /// Where the text came from, for web articles (the page's address).
  final String? sourceUrl;

  /// Extractor-level caveats for the import report (e.g. a fixed-layout
  /// book whose text had to be pieced together), as codes the UI
  /// localizes.
  final List<ImportIssue> warnings;
}

/// Thrown when a file cannot be imported at all (encrypted, scanned-only,
/// malformed beyond recovery).
///
/// Carries an [ImportIssueCode] (plus count/detail) that the import flow
/// localizes; [message] is the English fallback for logs and tests.
class ExtractionException implements Exception {
  /// A coded failure. [detail] is context for logs (a parser error, an
  /// extension) and [count] the number the message refers to, if any.
  const ExtractionException(this.code, {this.count = 0, this.detail});

  final ImportIssueCode code;
  final int count;
  final String? detail;

  /// The coded issue, for localization.
  ImportIssue get issue => ImportIssue(code, count: count, detail: detail);

  /// English wording, unchanged from before codes existed.
  String get message => issue.message;

  @override
  String toString() => message;
}

/// One per supported format. Extractors run inside the ingestion isolate
/// and must be pure Dart. Async because some parsers (EPUB) are.
// ignore: one_member_abstracts
abstract interface class Extractor {
  Future<ExtractionResult> extract(Uint8List bytes, {required String fileName});
}
