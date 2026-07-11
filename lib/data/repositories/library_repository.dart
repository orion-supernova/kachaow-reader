import 'dart:io';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
import 'cover_paths.dart';
import 'token_cache_store.dart';

/// CRUD + reactive streams over the books table.
class LibraryRepository {
  LibraryRepository(this._db, this._cache);

  final AppDatabase _db;
  final TokenCacheStore _cache;

  Stream<List<Book>> watchBooks() {
    final query = _db.select(_db.books)
      ..orderBy([
        (b) => OrderingTerm.desc(_db.books.lastOpenedAt),
        (b) => OrderingTerm.desc(_db.books.importedAt),
      ]);
    return query.watch();
  }

  Future<Book?> getBook(String id) =>
      (_db.select(_db.books)..where((b) => b.id.equals(id))).getSingleOrNull();

  /// A book that looks like the same import: same title (case-insensitive),
  /// format, and token count. Used to warn before importing twice.
  Future<Book?> findDuplicate({
    required String title,
    required String format,
    required int tokenCount,
  }) async {
    final query = _db.select(_db.books)
      ..where(
        (b) =>
            b.title.lower().equals(title.toLowerCase()) &
            b.format.equals(format) &
            b.tokenCount.equals(tokenCount),
      )
      ..limit(1);
    return query.getSingleOrNull();
  }

  Future<void> insertBook(BooksCompanion book) =>
      _db.into(_db.books).insertOnConflictUpdate(book);

  Future<void> savePosition(String id, int tokenIndex) async {
    await (_db.update(_db.books)..where((b) => b.id.equals(id))).write(
      BooksCompanion(currentToken: Value(tokenIndex)),
    );
  }

  Future<void> renameBook(String id, String title) async {
    await (_db.update(_db.books)..where((b) => b.id.equals(id))).write(
      BooksCompanion(title: Value(title)),
    );
  }

  Future<void> touchOpened(String id) async {
    await (_db.update(_db.books)..where((b) => b.id.equals(id))).write(
      BooksCompanion(lastOpenedAt: Value(DateTime.now())),
    );
  }

  // ---- Bookmarks (Normal reading mode) --------------------------------

  Stream<List<Bookmark>> watchBookmarks(String bookId) {
    final query = _db.select(_db.bookmarks)
      ..where((b) => b.bookId.equals(bookId))
      ..orderBy([(b) => OrderingTerm.asc(b.tokenIndex)]);
    return query.watch();
  }

  Future<void> addBookmark({
    required String bookId,
    required int tokenIndex,
    required String preview,
  }) => _db
      .into(_db.bookmarks)
      .insert(
        BookmarksCompanion.insert(
          bookId: bookId,
          tokenIndex: tokenIndex,
          preview: Value(preview),
          createdAt: DateTime.now(),
        ),
      );

  Future<void> removeBookmark(int id) =>
      (_db.delete(_db.bookmarks)..where((b) => b.id.equals(id))).go();

  Future<void> deleteBook(Book book) async {
    // DB rows go atomically; file cleanup is best-effort afterwards so a
    // locked file can't leave a half-deleted row behind.
    await _db.transaction(() async {
      await (_db.delete(_db.books)..where((b) => b.id.equals(book.id))).go();
      await (_db.delete(_db.bookmarks)
            ..where((b) => b.bookId.equals(book.id)))
          .go();
    });
    try {
      await _cache.delete(book.id);
      final cover = CoverPaths.resolve(book.coverPath);
      if (cover != null) {
        final file = File(cover);
        if (await file.exists()) await file.delete();
      }
    } catch (_) {
      // Orphaned cache/cover files are harmless; never fail the delete.
    }
  }
}
