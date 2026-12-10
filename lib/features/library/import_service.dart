import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../data/db/app_database.dart';
import '../../ingestion/extractors/extractor.dart';
import '../../ingestion/extractors/pdf/pdf_import.dart' show PdfImportProgress;
import '../../ingestion/ingestion_service.dart';
import '../../providers.dart';
import 'cover_service.dart';

final ingestionServiceProvider = Provider<IngestionService>(
  (ref) => IngestionService(),
);

final importServiceProvider = Provider<ImportService>(
  (ref) => ImportService(ref),
);

/// A file the user chose but which hasn't been parsed yet.
class PickedFile {
  const PickedFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

/// A parsed-but-not-yet-committed import, held while the user reviews the
/// quality report. Keeps the raw bytes so a PDF cover can be rendered at
/// commit time (on the main isolate).
class PendingImport {
  const PendingImport({
    required this.fileName,
    required this.bytes,
    required this.result,
  });

  final String fileName;
  final Uint8List bytes;
  final IngestionResult result;
}

class ImportService {
  ImportService(this._ref);

  final Ref _ref;
  static const _uuid = Uuid();

  /// Opens the platform file picker and reads the chosen file's bytes.
  /// Returns null if the user cancelled. Does no parsing — kept separate so
  /// the "reading & repairing" progress UI only shows during actual work.
  Future<PickedFile?> pickFile() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kSupportedExtensions.toList(),
      withData: kIsWeb,
    );
    if (picked == null || picked.files.isEmpty) return null;

    final file = picked.files.single;
    final Uint8List bytes;
    if (file.bytes != null) {
      bytes = file.bytes!;
    } else if (file.path != null) {
      try {
        bytes = await File(file.path!).readAsBytes();
      } finally {
        await _clearPickerCache();
      }
    } else {
      throw const ExtractionException(ImportIssueCode.fileUnreadable);
    }
    return PickedFile(name: file.name, bytes: bytes);
  }

  /// On Android and iOS the picker copies the chosen file into the app's
  /// cache before handing over a path. The bytes are in memory now, so the
  /// copy (which can be hundreds of MB for a scanned PDF) is removed at
  /// once — whether the import then succeeds, fails or is cancelled.
  /// Desktop pickers return the original path and keep no copy.
  Future<void> _clearPickerCache() async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await FilePicker.clearTemporaryFiles();
    } catch (_) {
      // Best effort: the OS purges the cache directory eventually anyway.
    }
  }

  /// Runs the cleanup + tokenization pipeline on an already-picked file.
  ///
  /// [onProgress] reports the PDF phases (reading → recognizing page x of
  /// y → repairing); other formats run in one isolate hop and never call
  /// it. [isCancelled] is polled while the work runs: the ingestion
  /// isolate is killed as soon as it flips (any format), PDFs also check
  /// it between OCR pages, and a cancelled import throws an
  /// [ExtractionException] with [ImportIssueCode.importCancelled]. Nothing
  /// is written to disk before [commit], so an abandoned ingest needs no
  /// cleanup (the picker's own cache copy is cleared in [pickFile]).
  Future<PendingImport> ingest(
    PickedFile file, {
    void Function(PdfImportProgress progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final result = await _ref
        .read(ingestionServiceProvider)
        .ingest(
          fileName: file.name,
          bytes: file.bytes,
          onPdfProgress: onProgress,
          isCancelled: isCancelled,
        );
    return PendingImport(
      fileName: file.name,
      bytes: file.bytes,
      result: result,
    );
  }

  /// A library book that looks like the same import (same title/format/
  /// length), or null. Checked before commit so the user can bail out.
  Future<Book?> checkDuplicate(PendingImport pending, {String? titleOverride}) {
    final override = titleOverride?.trim();
    final title = (override != null && override.isNotEmpty)
        ? override
        : pending.result.title;
    return _ref
        .read(libraryRepositoryProvider)
        .findDuplicate(
          title: title,
          format: _extension(pending.fileName),
          tokenCount: pending.result.book.tokenCount,
        );
  }

  /// Persists a reviewed import: token cache, cover file, library row.
  /// [titleOverride] lets the user rename the book in the preview sheet.
  Future<String> commit(PendingImport pending, {String? titleOverride}) async {
    final id = _uuid.v4();
    final result = pending.result;
    final override = titleOverride?.trim();
    final title = (override != null && override.isNotEmpty)
        ? override
        : result.title;
    final format = _extension(pending.fileName);
    final cache = _ref.read(tokenCacheStoreProvider);

    // Files written so far, removed again if a later step fails so a
    // failed import leaves no orphans behind.
    File? coverFile;
    try {
      await cache.write(id, result.tokens);

      // Cover: embedded (EPUB) if present, else a rendered PDF page-1
      // thumbnail. Both run on the main isolate; failures fall back to a
      // generated cover.
      var coverBytes = result.coverBytes;
      if (coverBytes == null && format == 'pdf' && !kIsWeb) {
        coverBytes = await const CoverService().renderPdfCover(pending.bytes);
      }

      String? coverPath;
      if (coverBytes != null && !kIsWeb) {
        final dir = await cache.coversDir();
        final file = File('${dir.path}${Platform.pathSeparator}$id.img');
        coverFile = file;
        await file.writeAsBytes(coverBytes, flush: true);
        // Store only the file name: the containing directory's absolute
        // path changes across iOS app updates. See [CoverPaths].
        coverPath = '$id.img';
      }

      final book = result.book;
      await _ref
          .read(libraryRepositoryProvider)
          .insertBook(
            BooksCompanion.insert(
              id: id,
              title: title,
              author: Value(result.author),
              format: format,
              coverPath: Value(coverPath),
              coverSeed: Value(title.hashCode),
              tokenCount: book.tokenCount,
              sentenceCount: book.sentenceCount,
              paragraphCount: book.paragraphCount,
              pageCount: Value(result.pageCount),
              chapterCount: Value(result.chapterCount),
              language: Value(result.language),
              publisher: Value(result.publisher),
              description: Value(result.description),
              importedAt: DateTime.now(),
              qualityJson: Value(result.quality.encode()),
            ),
          );
      return id;
    } catch (_) {
      // Best-effort cleanup; the original error is what the user sees.
      try {
        await cache.delete(id);
      } catch (_) {}
      try {
        if (await coverFile?.exists() ?? false) await coverFile!.delete();
      } catch (_) {}
      rethrow;
    }
  }

  /// The stored format: the lowercase extension, with "x.fb2.zip" kept
  /// as `fb2` (as the ingestion service reads it).
  String _extension(String fileName) {
    if (fileName.toLowerCase().endsWith('.fb2.zip')) return 'fb2';
    final dot = fileName.lastIndexOf('.');
    return dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
  }
}
