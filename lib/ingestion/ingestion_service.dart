import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;

import '../models/book_figure.dart';
import '../models/import_quality.dart';
import '../models/token.dart';
import 'cancellable_isolate.dart';
import 'cleanup/cleanup_pass.dart';
import 'cleanup/cleanup_pipeline.dart';
import 'enrichment/frequency_set.dart';
import 'extractors/docx_extractor.dart';
import 'extractors/epub_extractor.dart';
import 'extractors/extractor.dart';
import 'extractors/html_extractor.dart';
import 'extractors/fb2_extractor.dart';
import 'extractors/markdown_extractor.dart';
import 'extractors/mobi_extractor.dart';
import 'extractors/odt_extractor.dart';
import 'extractors/pdf/pdf_import.dart';
import 'extractors/pdf_extractor.dart';
import 'extractors/rtf_extractor.dart';
import 'extractors/txt_extractor.dart';
import 'extractors/web/web_bundle.dart' show kWebArticleFormat;
import 'extractors/web/web_extractor.dart';
import 'tokenizer/tokenizer.dart';

/// Everything the import flow needs to preview and commit a book.
class IngestionResult {
  const IngestionResult({
    required this.tokens,
    required this.quality,
    required this.title,
    required this.author,
    this.coverBytes,
    this.pageCount,
    this.chapterCount,
    this.language,
    this.publisher,
    this.description,
    this.sourceUrl,
    this.figures = const [],
  });

  final List<Token> tokens;

  /// The book's illustrations, anchored between tokens (see [BookFigure]).
  final List<IngestedFigure> figures;
  final ImportQuality quality;
  final String title;
  final String author;
  final Uint8List? coverBytes;

  /// True page count from the source (PDF); null for reflowable formats.
  final int? pageCount;

  /// Number of heading-led sections found in the text; null when the source
  /// has no recognizable headings.
  final int? chapterCount;

  /// Declared source metadata (EPUB dc:*, PDF document info), if any.
  final String? language;
  final String? publisher;
  final String? description;

  /// The web page a saved article came from; null for files.
  final String? sourceUrl;

  TokenizedBook get book => TokenizedBook(tokens: tokens);
}

/// Runs extract → cleanup → tokenize off the main thread. Extractor
/// registration for the richer formats (EPUB/DOCX/PDF) happens via
/// [registerExtractor] as those phases land, keeping this service stable.
class IngestionService {
  IngestionService();

  static final Map<String, Extractor Function()> _extractors = {
    'txt': () => const TxtExtractor(),
    'md': () => const MarkdownExtractor(),
    'markdown': () => const MarkdownExtractor(),
    'epub': () => const EpubExtractor(),
    'docx': () => const DocxExtractor(),
    'docm': () => const DocxExtractor(),
    'dotx': () => const DocxExtractor(),
    'dotm': () => const DocxExtractor(),
    'pdf': () => const PdfExtractor(),
    'html': () => const HtmlExtractor(),
    'htm': () => const HtmlExtractor(),
    'xhtml': () => const HtmlExtractor(),
    'rtf': () => const RtfExtractor(),
    'odt': () => const OdtExtractor(),
    'ott': () => const OdtExtractor(),
    'fodt': () => const OdtExtractor(),
    'fb2': () => const Fb2Extractor(),
    'fbz': () => const Fb2Extractor(),
    // A bare .zip is only accepted as a zipped FB2 (the extractor says so
    // clearly when it isn't one); "x.fb2.zip" resolves to fb2 below.
    'zip': () => const Fb2Extractor(),
    'mobi': () => const MobiExtractor(),
    'azw': () => const MobiExtractor(),
    'azw3': () => const MobiExtractor(),
    'prc': () => const MobiExtractor(),
    'pdb': () => const MobiExtractor(),
    // A fetched web article (see WebBundle); never offered in the picker.
    kWebArticleFormat: () => const WebArticleExtractor(),
  };

  static void registerExtractor(
    String extension,
    Extractor Function() factory,
  ) {
    _extractors[extension] = factory;
  }

  static bool supports(String extension) =>
      _extractors.containsKey(extension.toLowerCase());

  String? _frequencyAssetCache;

  /// [onPdfProgress] only matters for PDFs (reading → OCR → repairing).
  /// [isCancelled] is honoured for every format: the extraction runs in a
  /// killable isolate (see [runCancellable]) that is torn down within
  /// [kCancelPollInterval] of the flag flipping, and the call then fails
  /// with [ImportIssueCode.importCancelled]. PDFs additionally check it
  /// between the main-isolate repair steps (second engine, OCR pages).
  Future<IngestionResult> ingest({
    required String fileName,
    required Uint8List bytes,
    void Function(PdfImportProgress progress)? onPdfProgress,
    bool Function()? isCancelled,
  }) async {
    final extension = _extensionOf(fileName);
    final factory = _extractors[extension];
    if (factory == null) {
      throw ExtractionException(
        ImportIssueCode.unsupportedFormat,
        detail: extension,
      );
    }

    _frequencyAssetCache ??= await rootBundle.loadString(
      'assets/data/top_2000_words.txt',
    );
    final frequencyText = _frequencyAssetCache!;

    Future<IngestionResult> run() => runIngestionPipeline(
      extractor: factory(),
      format: extension,
      fileName: fileName,
      bytes: bytes,
      frequencyText: frequencyText,
    );

    // Isolates aren't available on the web; the pipeline runs inline
    // there (best-effort platform by design).
    if (kIsWeb) return run();
    // PDFs may need the platform (second text engine, OCR) between
    // extraction and cleanup, so they run in two isolate hops.
    if (extension == 'pdf') {
      return ingestPdf(
        bytes: bytes,
        fileName: fileName,
        frequencyText: frequencyText,
        onProgress: onPdfProgress,
        isCancelled: isCancelled,
      );
    }
    return runCancellable(run, isCancelled: isCancelled);
  }

  String _extensionOf(String fileName) {
    if (fileName.toLowerCase().endsWith('.fb2.zip')) return 'fb2';
    final dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) return '';
    return fileName.substring(dot + 1).toLowerCase();
  }
}

/// Pure function — safe to call inside `Isolate.run`.
Future<IngestionResult> runIngestionPipeline({
  required Extractor extractor,
  required String format,
  required String fileName,
  required Uint8List bytes,
  required String frequencyText,
}) async {
  final extraction = await extractor.extract(bytes, fileName: fileName);
  return processExtraction(
    extraction: extraction,
    format: format,
    fileName: fileName,
    frequencyText: frequencyText,
  );
}

/// Cleanup → tokenize → quality report for an extraction that already
/// happened. Pure function — safe to call inside `Isolate.run`.
IngestionResult processExtraction({
  required ExtractionResult extraction,
  required String format,
  required String fileName,
  required String frequencyText,
}) {
  final frequencySet = FrequencySet.fromAssetText(frequencyText);
  final stats = CleanupStats();
  if (extraction is PdfExtractionResult) {
    stats.footnoteMarkersStripped += extraction.footnoteMarkersDropped;
    stats.pagesRecognized += extraction.pagesRecognized;
    stats.unreadablePages += extraction.unreadablePages;
  }

  stats.warnings.addAll(extraction.warnings);
  final pipeline = CleanupPipeline.forFormat(format, frequencySet);
  final blocks = pipeline.run(extraction.blocks, stats);
  final (tokens, figures) = Tokenizer(frequencySet).tokenizeBook(blocks);

  if (tokens.isEmpty) {
    throw const ExtractionException(ImportIssueCode.noReadableText);
  }
  if (tokens.length < 40) {
    stats.warnings.add(const ImportIssue(ImportIssueCode.littleText));
  }

  // Chapters = heading-led sections, recognizable in any format that
  // survives tokenization with heading flags intact.
  var chapters = 0;
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].isHeading && (i == 0 || !tokens[i - 1].isHeading)) {
      chapters++;
    }
  }

  return IngestionResult(
    tokens: tokens,
    quality: stats.toQuality(wordsRecovered: tokens.length),
    title: extraction.title ?? titleFromFileName(fileName),
    author: extraction.author ?? '',
    coverBytes: extraction.coverBytes,
    pageCount: extraction.pageCount,
    chapterCount: chapters > 0 ? chapters : null,
    language: extraction.language,
    publisher: extraction.publisher,
    description: extraction.description,
    sourceUrl: extraction.sourceUrl,
    figures: figures,
  );
}
