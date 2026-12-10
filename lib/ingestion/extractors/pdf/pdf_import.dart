import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;

import '../../cancellable_isolate.dart';
import '../../cleanup/text_hygiene.dart';
import '../../enrichment/frequency_set.dart';
import '../../ingestion_service.dart';
import '../extractor.dart';
import '../pdf_extractor.dart';
import 'ocr_channel.dart';
import 'page_analyzer.dart';
import 'pdf_engines.dart';
import 'pdf_layout.dart';
import 'pdfrx_fallback.dart';

/// Which slow step a PDF import is in.
enum PdfImportPhase {
  /// Reading the text layer page by page.
  reading,

  /// Running on-device text recognition on scanned pages.
  recognizing,

  /// Cleanup and tokenization.
  repairing,
}

/// Progress of a PDF import, for a determinate progress bar during OCR.
class PdfImportProgress {
  const PdfImportProgress(this.phase, {this.done = 0, this.total = 0});

  final PdfImportPhase phase;
  final int done;
  final int total;

  double? get fraction => total > 0 ? done / total : null;
}

/// Imports a PDF in three hops:
///
///  1. **Isolate** — Syncfusion reads and analyzes every page
///     ([scanPdf]); nothing platform-specific.
///  2. **Main isolate** — repairs that need native code:
///     * the file won't open (damaged xref) → read it with pdfium instead;
///     * garbled pages (fonts without a ToUnicode map) → re-read with
///       pdfium and keep whichever engine yields more plausible words;
///     * image-only pages (scans) → render at ~2× and run on-device OCR,
///       feeding the recognized lines back through the same layout
///       analyzer so columns, drop caps and headings still work.
///  3. **Isolate** — assembly, cleanup, tokenization.
///
/// OCR is capped at [maxOcrPages] (with a warning) and checks
/// [isCancelled] between pages. Without OCR, a scanned PDF fails with a
/// clear message instead of importing an empty book.
Future<IngestionResult> ingestPdf({
  required Uint8List bytes,
  required String fileName,
  required String frequencyText,
  PdfFallbackEngine? fallback = const PdfrxFallbackEngine(),
  OcrEngine? ocr = const PlatformOcrEngine(),
  List<String>? ocrLanguages,
  int maxOcrPages = 500,
  void Function(PdfImportProgress progress)? onProgress,
  bool Function()? isCancelled,
  bool useIsolates = true,
}) async {
  onProgress?.call(const PdfImportProgress(PdfImportPhase.reading));
  final outcome = useIsolates
      ? await _scanInIsolate(bytes, isCancelled)
      : _scanOutcome(bytes);
  void checkCancelled() {
    if (isCancelled?.call() ?? false) {
      throw const ExtractionException(ImportIssueCode.importCancelled);
    }
  }

  checkCancelled();

  PdfFallbackDocument? alt;
  Future<PdfFallbackDocument?> altDoc() async =>
      alt ??= fallback == null ? null : await fallback.open(bytes);

  try {
    var scan = outcome.scan;
    final warnings = <ImportIssue>[];
    if (scan == null) {
      if (outcome.kind == _Failure.encrypted) {
        throw const EncryptedPdfException();
      }
      if (outcome.kind != _Failure.damaged) throw outcome.failure();
      // Damaged for the primary parser: pdfium is far more lenient.
      final doc = await altDoc();
      scan = doc == null ? null : await _scanWith(doc);
      if (scan == null || scan.pageCount == 0) throw outcome.failure();
      warnings.add(const ImportIssue(ImportIssueCode.pdfRecovered));
    }

    final frequency = FrequencySet.fromAssetText(frequencyText);
    final replacements = <int, AnalyzedPage>{};
    final unreadable = <int>{};

    // --- garbled pages: second engine --------------------------------
    final garbled = scan.garbledPages;
    if (garbled.isNotEmpty) {
      final doc = await altDoc();
      for (final index in garbled) {
        checkCancelled();
        final primary = scan.pages[index];
        final input = doc == null ? null : await doc.readText(index);
        final candidate = input == null
            ? null
            : const PdfPageAnalyzer().analyze(input);
        final better =
            candidate != null &&
            candidate.garbageRatio <= kGarbledPageRatio &&
            TextHygiene.plausibleWordCount(candidate.plainText, frequency) >
                TextHygiene.plausibleWordCount(primary.plainText, frequency);
        if (better) {
          replacements[index] = candidate;
        } else {
          unreadable.add(index);
        }
      }
    }

    // --- image-only pages: OCR ------------------------------------------
    final imageOnly = scan.imageOnlyPages;
    final scanned = scan.looksScanned;
    final manyImages =
        imageOnly.length >= 3 && imageOnly.length >= scan.pageCount * 0.2;
    final toRecognize = <int>[
      if (scanned || manyImages) ...imageOnly,
      ...unreadable,
    ]..sort();
    var recognized = 0;
    if (toRecognize.isNotEmpty) {
      final available = ocr != null && await ocr.isAvailable();
      if (!available) {
        if (scanned) throw ScannedPdfException(scan);
        if (manyImages) {
          warnings.add(
            ImportIssue(
              ImportIssueCode.pdfImagePagesSkipped,
              count: imageOnly.length,
            ),
          );
        }
      } else {
        final doc = await altDoc();
        if (doc == null && scanned) throw ScannedPdfException(scan);
        final pages = toRecognize.take(maxOcrPages).toList();
        if (toRecognize.length > maxOcrPages) {
          warnings.add(
            ImportIssue(ImportIssueCode.pdfOcrCapped, count: maxOcrPages),
          );
        }
        final languages = ocrLanguages ?? _defaultLanguages();
        for (var n = 0; n < pages.length && doc != null; n++) {
          checkCancelled();
          onProgress?.call(
            PdfImportProgress(
              PdfImportPhase.recognizing,
              done: n,
              total: pages.length,
            ),
          );
          final index = pages[n];
          final raster = await doc.render(index);
          if (raster == null) continue;
          final lines = await ocr.recognize(raster, languages: languages);
          final page = const PdfPageAnalyzer().analyze(
            ocrPageInput(index, raster.pageWidth, raster.pageHeight, lines),
          );
          if (page.charCount > 0) {
            replacements[index] = page;
            unreadable.remove(index);
            recognized++;
          }
        }
        onProgress?.call(
          PdfImportProgress(
            PdfImportPhase.recognizing,
            done: pages.length,
            total: pages.length,
          ),
        );
        if (scanned && recognized == 0) {
          throw const ExtractionException(
            ImportIssueCode.pdfScannedNothingRecognized,
          );
        }
        if (recognized > 0) {
          warnings.add(
            ImportIssue(ImportIssueCode.pdfOcrPages, count: recognized),
          );
        }
      }
    }

    final repaired = replacements.isEmpty
        ? scan
        : scan.replacing(replacements);
    checkCancelled();
    onProgress?.call(const PdfImportProgress(PdfImportPhase.repairing));
    final job = _ProcessJob(
      repaired,
      fileName,
      frequencyText,
      recognized,
      unreadable.toList(),
      warnings,
    );
    return useIsolates
        ? await _processInIsolate(job, isCancelled)
        : job.run();
  } finally {
    await alt?.close();
  }
}

List<String> _defaultLanguages() {
  final tags = <String>[];
  try {
    for (final l in PlatformDispatcher.instance.locales) {
      tags.add(l.toLanguageTag());
    }
  } catch (_) {}
  tags.addAll(['en-US', 'tr-TR']);
  return tags.toSet().toList();
}

/// Reads every page with the fallback engine (damaged files).
Future<PdfScan?> _scanWith(PdfFallbackDocument doc) async {
  final pages = <AnalyzedPage>[];
  final failed = <int>[];
  for (var i = 0; i < doc.pageCount; i++) {
    final input = await doc.readText(i);
    if (input == null) {
      failed.add(i);
      pages.add(
        AnalyzedPage(pageIndex: i, width: 0, height: 0, lines: const []),
      );
      continue;
    }
    pages.add(const PdfPageAnalyzer().analyze(input));
  }
  return PdfScan(pages: pages, pageCount: doc.pageCount, failedPages: failed);
}

// ---------------------------------------------------------------------
// Isolate hops. Each helper takes only sendable values so the closure it
// hands to runCancellable captures nothing else (a closure's context can
// otherwise drag along callbacks that can't cross isolates).
// ---------------------------------------------------------------------

enum _Failure { encrypted, damaged, other }

class _ScanOutcome {
  const _ScanOutcome.ok(PdfScan this.scan) : kind = null, issue = null;
  const _ScanOutcome.failed(_Failure this.kind, this.issue) : scan = null;

  final PdfScan? scan;
  final _Failure? kind;

  /// Why the scan failed (plain data, so it crosses the isolate).
  final ImportIssue? issue;

  /// The exception to surface when no fallback rescues the file.
  ExtractionException failure() {
    final i = issue ?? const ImportIssue(ImportIssueCode.pdfUnreadable);
    return ExtractionException(i.code, count: i.count, detail: i.detail);
  }
}

_ScanOutcome _scanOutcome(Uint8List bytes) {
  try {
    return _ScanOutcome.ok(scanPdf(bytes));
  } on EncryptedPdfException catch (e) {
    return _ScanOutcome.failed(_Failure.encrypted, e.issue);
  } on PdfOpenException catch (e) {
    return _ScanOutcome.failed(_Failure.damaged, e.issue);
  } on ExtractionException catch (e) {
    return _ScanOutcome.failed(_Failure.other, e.issue);
  } catch (e) {
    // A parser crash mid-document: let the fallback engine try.
    return const _ScanOutcome.failed(
      _Failure.damaged,
      ImportIssue(ImportIssueCode.pdfDamaged),
    );
  }
}

Future<_ScanOutcome> _scanInIsolate(
  Uint8List bytes,
  bool Function()? isCancelled,
) => runCancellable(() => _scanOutcome(bytes), isCancelled: isCancelled);

class _ProcessJob {
  const _ProcessJob(
    this.scan,
    this.fileName,
    this.frequencyText,
    this.recognized,
    this.unreadable,
    this.warnings,
  );

  final PdfScan scan;
  final String fileName;
  final String frequencyText;
  final int recognized;
  final List<int> unreadable;
  final List<ImportIssue> warnings;

  IngestionResult run() => processExtraction(
    extraction: buildPdfResult(
      scan,
      fileName: fileName,
      pagesRecognized: recognized,
      unreadable: unreadable,
      extraWarnings: warnings,
    ),
    format: 'pdf',
    fileName: fileName,
    frequencyText: frequencyText,
  );
}

Future<IngestionResult> _processInIsolate(
  _ProcessJob job,
  bool Function()? isCancelled,
) => runCancellable(job.run, isCancelled: isCancelled);
