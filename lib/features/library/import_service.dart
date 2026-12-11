import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:drift/drift.dart' show Value;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/token_cache_store.dart';
import '../../ingestion/extractors/extractor.dart';
import '../../ingestion/extractors/pdf/pdf_import.dart' show PdfImportProgress;
import '../../ingestion/ingestion_service.dart';
import '../../providers.dart';
import 'cover_service.dart';
import 'position_remap.dart';

final ingestionServiceProvider = Provider<IngestionService>(
  (ref) => IngestionService(),
);

final importServiceProvider = Provider<ImportService>(
  (ref) => ImportService(ref),
);

/// A file the user chose but which hasn't been parsed yet.
class PickedFile {
  const PickedFile({required this.name, required this.bytes, this.hash});

  final String name;
  final Uint8List bytes;

  /// SHA-256 of [bytes] (lowercase hex) once computed; see
  /// [ImportService.hashed].
  final String? hash;

  PickedFile withHash(String hash) =>
      PickedFile(name: name, bytes: bytes, hash: hash);
}

/// How sure a duplicate match is.
enum DuplicateKind {
  /// The very same file, byte for byte (same SHA-256).
  exact,

  /// A different file with the same title, format and (nearly) the same
  /// length — almost certainly the same book from another source.
  similar,
}

/// A library book an import would duplicate.
class DuplicateMatch {
  const DuplicateMatch(this.book, this.kind);

  final Book book;
  final DuplicateKind kind;
}

/// What "Replace" did with the book's saved positions.
class ReplaceOutcome {
  const ReplaceOutcome({required this.bookId, required this.positionsExact});

  final String bookId;

  /// True when the reading position, bookmarks and highlights were all
  /// found again on the text itself; false when some were placed by
  /// proportion (the passage changed or the old cache was unreadable).
  final bool positionsExact;
}

/// A parsed-but-not-yet-committed import, held while the user reviews the
/// quality report. Keeps the raw bytes so a PDF cover can be rendered at
/// commit time (on the main isolate).
class PendingImport {
  const PendingImport({
    required this.fileName,
    required this.bytes,
    required this.result,
    this.contentHash,
  });

  final String fileName;
  final Uint8List bytes;
  final IngestionResult result;

  /// SHA-256 of [bytes], stored on the book row for exact-duplicate checks.
  final String? contentHash;
}

class ImportService {
  ImportService(this._ref);

  final Ref _ref;
  static const _uuid = Uuid();

  /// Opens the platform file picker and reads the chosen files' bytes.
  /// Returns an empty list if the user cancelled. Does no parsing — kept
  /// separate so the "reading & repairing" progress UI only shows during
  /// actual work. [allowMultiple] lets the user pick a batch.
  Future<List<PickedFile>> pickFiles({bool allowMultiple = false}) async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kSupportedExtensions.toList(),
      allowMultiple: allowMultiple,
      withData: kIsWeb,
    );
    if (picked == null || picked.files.isEmpty) return const [];

    final out = <PickedFile>[];
    try {
      for (final file in picked.files) {
        if (file.bytes != null) {
          out.add(PickedFile(name: file.name, bytes: file.bytes!));
        } else if (file.path != null) {
          out.add(
            PickedFile(
              name: file.name,
              bytes: await File(file.path!).readAsBytes(),
            ),
          );
        } else {
          throw const ExtractionException(ImportIssueCode.fileUnreadable);
        }
      }
    } finally {
      await _clearPickerCache();
    }
    return out;
  }

  /// SHA-256 (lowercase hex) of [bytes]. Pure; safe on any isolate.
  static String sha256Hex(Uint8List bytes) => sha256.convert(bytes).toString();

  /// [file] with its content hash filled in. Large files hash on a
  /// background isolate (a 100 MB scan takes a few hundred ms).
  Future<PickedFile> hashed(PickedFile file) async {
    if (file.hash != null) return file;
    final bytes = file.bytes;
    final hash = (kIsWeb || bytes.length < 1 << 20)
        ? sha256Hex(bytes)
        : await Isolate.run(() => sha256Hex(bytes));
    return file.withHash(hash);
  }

  /// The library's copy of this exact file, found by hash alone — cheap
  /// enough to run before the slow parse, so the user never waits for an
  /// import they'll throw away.
  Future<DuplicateMatch?> findExactDuplicate(PickedFile file) async {
    final hashedFile = await hashed(file);
    final book = await _ref
        .read(libraryRepositoryProvider)
        .findByContentHash(hashedFile.hash!);
    return book == null ? null : DuplicateMatch(book, DuplicateKind.exact);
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
    final hash = (await hashed(file)).hash;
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
      contentHash: hash,
    );
  }

  /// A library book this import would duplicate, or null: first the exact
  /// same file (by hash), then one that looks like the same book (same
  /// title, format and nearly the same length).
  Future<DuplicateMatch?> checkDuplicate(
    PendingImport pending, {
    String? titleOverride,
  }) async {
    final repo = _ref.read(libraryRepositoryProvider);
    if (pending.contentHash case final hash?) {
      final exact = await repo.findByContentHash(hash);
      if (exact != null) return DuplicateMatch(exact, DuplicateKind.exact);
    }
    final override = titleOverride?.trim();
    final title = (override != null && override.isNotEmpty)
        ? override
        : pending.result.title;
    final similar = await repo.findDuplicate(
      title: title,
      format: _extension(pending.fileName),
      tokenCount: pending.result.book.tokenCount,
    );
    return similar == null
        ? null
        : DuplicateMatch(similar, DuplicateKind.similar);
  }

  /// The title a "Keep both" copy gets: [title] itself when it's free,
  /// else "Title (2)", "Title (3)"…
  Future<String> copyTitle(String title) =>
      _ref.read(libraryRepositoryProvider).uniqueCopyTitle(title);

  /// Re-imports [pending] over [existing] ("Replace"), keeping the book's
  /// identity — id, title, collections, reading history — and carrying its
  /// reading position, bookmarks and highlights into the new text (see
  /// [planReplacement]).
  ///
  /// The new tokens are staged under a scratch id and only moved into
  /// place after the library row is updated, so a failure part-way leaves
  /// the old book exactly as it was.
  Future<ReplaceOutcome> replace(PendingImport pending, Book existing) async {
    final id = existing.id;
    final result = pending.result;
    final format = _extension(pending.fileName);
    final cache = _ref.read(tokenCacheStoreProvider);
    final repo = _ref.read(libraryRepositoryProvider);

    // The old text, to find saved positions again. An unreadable cache
    // degrades to proportional placement rather than failing the replace.
    var oldWords = const <String>[];
    try {
      oldWords = [for (final t in await cache.read(id)) t.text];
    } catch (_) {}
    final newWords = [for (final t in result.tokens) t.text];
    final bookmarks = [
      for (final b in await repo.bookmarksFor(id)) (b.id, b.tokenIndex),
    ];
    final highlights = [
      for (final h in await repo.highlightsFor(id))
        (h.id, h.startToken, h.endToken),
    ];
    final mapped = await _plan(
      oldWords: oldWords,
      oldTokenCount: existing.tokenCount,
      newWords: newWords,
      currentToken: existing.currentToken,
      bookmarks: bookmarks,
      highlights: highlights,
    );

    final stagingId = '$id.replacing';
    File? newCover;
    try {
      await cache.write(stagingId, result.tokens);
      await _writeFigures(cache, stagingId, result);

      var coverBytes = result.coverBytes;
      if (coverBytes == null && format == 'pdf' && !kIsWeb) {
        coverBytes = await const CoverService().renderPdfCover(pending.bytes);
      }
      String? coverPath;
      if (coverBytes != null && !kIsWeb) {
        // A fresh file name: Flutter's image cache keys on the path, so
        // reusing the old one would keep showing the old cover.
        final name = '$id-${_uuid.v4().substring(0, 8)}.img';
        final dir = await cache.coversDir();
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        newCover = file;
        await file.writeAsBytes(coverBytes, flush: true);
        coverPath = name;
      }

      final book = result.book;
      await repo.applyReplacement(
        id,
        BooksCompanion(
          author: Value(result.author),
          format: Value(format),
          // No art in the new file: keep the old cover rather than drop it.
          coverPath: coverPath == null
              ? const Value.absent()
              : Value(coverPath),
          tokenCount: Value(book.tokenCount),
          sentenceCount: Value(book.sentenceCount),
          paragraphCount: Value(book.paragraphCount),
          pageCount: Value(result.pageCount),
          chapterCount: Value(result.chapterCount),
          language: Value(result.language),
          publisher: Value(result.publisher),
          description: Value(result.description),
          sourceUrl: Value(result.sourceUrl),
          currentToken: Value(mapped.currentToken),
          qualityJson: Value(result.quality.encode()),
          contentHash: Value(pending.contentHash),
        ),
        bookmarks: mapped.bookmarks,
        highlights: mapped.highlights,
      );
    } catch (_) {
      try {
        await cache.delete(stagingId);
      } catch (_) {}
      try {
        if (await newCover?.exists() ?? false) await newCover!.delete();
      } catch (_) {}
      rethrow;
    }
    await cache.promote(stagingId, id);

    // The superseded cover, best effort.
    final oldCover = existing.coverPath;
    if (newCover != null && oldCover != null && oldCover.isNotEmpty) {
      try {
        final dir = await cache.coversDir();
        final name = oldCover.split(RegExp(r'[/\\]')).last;
        final file = File('${dir.path}${Platform.pathSeparator}$name');
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    return ReplaceOutcome(bookId: id, positionsExact: mapped.exact);
  }

  /// [planReplacement] on a background isolate (it indexes the whole new
  /// text). A static with plain arguments, so the closure sent to the
  /// isolate captures nothing else.
  static Future<ReplacementPlan> _plan({
    required List<String> oldWords,
    required int oldTokenCount,
    required List<String> newWords,
    required int currentToken,
    required List<(int, int)> bookmarks,
    required List<(int, int, int)> highlights,
  }) {
    ReplacementPlan run() => planReplacement(
      oldWords: oldWords,
      oldTokenCount: oldTokenCount,
      newWords: newWords,
      currentToken: currentToken,
      bookmarks: bookmarks,
      highlights: highlights,
    );
    return kIsWeb ? Future.value(run()) : Isolate.run(run);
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
      await _writeFigures(cache, id, result);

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
              sourceUrl: Value(result.sourceUrl),
              importedAt: DateTime.now(),
              qualityJson: Value(result.quality.encode()),
              contentHash: Value(pending.contentHash),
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

  /// Stores the book's illustrations beside its tokens. Pictures are an
  /// extra: if they can't be written the book still imports, text intact,
  /// and simply reads without them.
  Future<void> _writeFigures(
    TokenCacheStore cache,
    String id,
    IngestionResult result,
  ) async {
    // No pictures, nothing to write (a replace's promote drops the old
    // book's pack by itself).
    if (kIsWeb || result.figures.isEmpty) return;
    try {
      await cache.writeFigures(id, result.figures);
    } catch (_) {
      try {
        await (await cache.figuresFileFor(id)).delete();
      } catch (_) {}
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
