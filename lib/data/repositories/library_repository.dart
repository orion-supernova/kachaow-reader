import 'dart:io';

import 'package:drift/drift.dart';

import '../db/app_database.dart';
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

  Future<void> deleteBook(Book book) async {
    await (_db.delete(_db.books)..where((b) => b.id.equals(book.id))).go();
    await _cache.delete(book.id);
    final cover = book.coverPath;
    if (cover != null) {
      final file = File(cover);
      if (await file.exists()) await file.delete();
    }
  }
}
