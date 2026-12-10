import 'dart:io';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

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
  ///
  /// Titles are compared in Dart: SQLite's `lower()` only folds ASCII, so
  /// "ÉTUDES" and "études" would never match there.
  Future<Book?> findDuplicate({
    required String title,
    required String format,
    required int tokenCount,
  }) async {
    final query = _db.select(_db.books)
      ..where((b) => b.format.equals(format) & b.tokenCount.equals(tokenCount));
    final wanted = _foldTitle(title);
    final candidates = await query.get();
    return candidates.where((b) => _foldTitle(b.title) == wanted).firstOrNull;
  }

  /// Unicode lowercase, plus folding of the Turkish dotted/dotless i pair:
  /// Dart's locale-free lowercasing maps "I" to "i" and "İ" to "i" + U+0307,
  /// so "ÇALIŞMA" would otherwise never equal "çalışma".
  static String _foldTitle(String title) => title
      .toLowerCase()
      .replaceAll('i\u{307}', 'i')
      .replaceAll('\u{131}', 'i');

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

  // ---- Highlights & notes ----------------------------------------------

  /// A book's highlights in reading order.
  Stream<List<Highlight>> watchHighlights(String bookId) {
    final query = _db.select(_db.highlights)
      ..where((h) => h.bookId.equals(bookId))
      ..orderBy([
        (h) => OrderingTerm.asc(h.startToken),
        (h) => OrderingTerm.asc(h.endToken),
      ]);
    return query.watch();
  }

  /// Every highlight in the library, newest first.
  Stream<List<Highlight>> watchAllHighlights() {
    final query = _db.select(_db.highlights)
      ..orderBy([(h) => OrderingTerm.desc(h.updatedAt)]);
    return query.watch();
  }

  Future<Highlight?> getHighlight(int id) => (_db.select(
    _db.highlights,
  )..where((h) => h.id.equals(id))).getSingleOrNull();

  /// Highlights [startToken, endToken) and returns the new row's id.
  ///
  /// Like a real highlighter pass, marking over existing highlights merges
  /// with them: every highlight the new range overlaps is absorbed into one
  /// row spanning the union, taking the new colour and style. Their notes
  /// are kept, joined in reading order, so no writing is ever lost.
  Future<int> addHighlight({
    required String bookId,
    required int startToken,
    required int endToken,
    required HighlightColor color,
    bool underline = false,
    String? note,
  }) {
    assert(endToken > startToken, 'a highlight spans at least one token');
    return _db.transaction(() async {
      final overlapping =
          await (_db.select(_db.highlights)
                ..where(
                  (h) =>
                      h.bookId.equals(bookId) &
                      h.startToken.isSmallerThanValue(endToken) &
                      h.endToken.isBiggerThanValue(startToken),
                )
                ..orderBy([(h) => OrderingTerm.asc(h.startToken)]))
              .get();
      var start = startToken, end = endToken;
      final notes = <String>[];
      var created = DateTime.now();
      for (final h in overlapping) {
        if (h.startToken < start) start = h.startToken;
        if (h.endToken > end) end = h.endToken;
        final n = h.note?.trim();
        if (n != null && n.isNotEmpty) notes.add(n);
        if (h.createdAt.isBefore(created)) created = h.createdAt;
      }
      final own = note?.trim();
      if (own != null && own.isNotEmpty) notes.add(own);
      if (overlapping.isNotEmpty) {
        await (_db.delete(
          _db.highlights,
        )..where((h) => h.id.isIn(overlapping.map((h) => h.id)))).go();
      }
      return _db
          .into(_db.highlights)
          .insert(
            HighlightsCompanion.insert(
              bookId: bookId,
              startToken: start,
              endToken: end,
              color: color,
              underline: Value(underline),
              note: Value(notes.isEmpty ? null : notes.join('\n\n')),
              createdAt: created,
              updatedAt: DateTime.now(),
            ),
          );
    });
  }

  /// Changes a highlight's colour, style and/or note. Pass `note:
  /// const Value(null)` to clear the note; an all-blank note clears it too.
  Future<void> updateHighlight(
    int id, {
    HighlightColor? color,
    bool? underline,
    Value<String?> note = const Value.absent(),
  }) async {
    var n = note;
    if (n.present && (n.value?.trim().isEmpty ?? true)) n = const Value(null);
    if (n.present && n.value != null) n = Value(n.value!.trim());
    await (_db.update(_db.highlights)..where((h) => h.id.equals(id))).write(
      HighlightsCompanion(
        color: color == null ? const Value.absent() : Value(color),
        underline: underline == null ? const Value.absent() : Value(underline),
        note: n,
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> removeHighlight(int id) =>
      (_db.delete(_db.highlights)..where((h) => h.id.equals(id))).go();

  Future<void> deleteBook(Book book) async {
    // DB rows go atomically; file cleanup is best-effort afterwards so a
    // locked file can't leave a half-deleted row behind. Reading sessions
    // are deliberately kept — streaks and history survive deletion.
    await _db.transaction(() async {
      await (_db.delete(_db.books)..where((b) => b.id.equals(book.id))).go();
      await (_db.delete(
        _db.bookmarks,
      )..where((b) => b.bookId.equals(book.id))).go();
      await (_db.delete(
        _db.collectionBooks,
      )..where((c) => c.bookId.equals(book.id))).go();
      await (_db.delete(
        _db.highlights,
      )..where((h) => h.bookId.equals(book.id))).go();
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

  // ---- Collections ------------------------------------------------------

  static const _uuid = Uuid();

  Stream<List<Collection>> watchCollections() {
    final query = _db.select(_db.collections)
      ..orderBy([
        (c) => OrderingTerm.asc(c.sortIndex),
        (c) => OrderingTerm.asc(c.createdAt),
      ]);
    return query.watch();
  }

  Future<String> createCollection(String name) async {
    final id = _uuid.v4();
    final maxSort = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_index), -1) AS m FROM collections',
          readsFrom: {_db.collections},
        )
        .getSingle();
    await _db
        .into(_db.collections)
        .insert(
          CollectionsCompanion.insert(
            id: id,
            name: name,
            colorSeed: Value(name.hashCode),
            sortIndex: Value(maxSort.read<int>('m') + 1),
            createdAt: DateTime.now(),
          ),
        );
    return id;
  }

  Future<void> renameCollection(String id, String name) async {
    await (_db.update(_db.collections)..where((c) => c.id.equals(id))).write(
      CollectionsCompanion(name: Value(name), colorSeed: Value(name.hashCode)),
    );
  }

  /// Removes the collection and its links; the books themselves stay.
  Future<void> deleteCollection(String id) async {
    await _db.transaction(() async {
      await (_db.delete(_db.collections)..where((c) => c.id.equals(id))).go();
      await (_db.delete(
        _db.collectionBooks,
      )..where((c) => c.collectionId.equals(id))).go();
    });
  }

  Future<void> addToCollection(String collectionId, String bookId) => _db
      .into(_db.collectionBooks)
      .insert(
        CollectionBooksCompanion.insert(
          collectionId: collectionId,
          bookId: bookId,
          addedAt: DateTime.now(),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  Future<void> removeFromCollection(String collectionId, String bookId) =>
      (_db.delete(_db.collectionBooks)..where(
            (c) =>
                c.collectionId.equals(collectionId) & c.bookId.equals(bookId),
          ))
          .go();

  Stream<Set<String>> watchBookIdsInCollection(String collectionId) {
    final query = _db.select(_db.collectionBooks)
      ..where((c) => c.collectionId.equals(collectionId));
    return query.watch().map((rows) => rows.map((r) => r.bookId).toSet());
  }

  Stream<Set<String>> watchCollectionIdsForBook(String bookId) {
    final query = _db.select(_db.collectionBooks)
      ..where((c) => c.bookId.equals(bookId));
    return query.watch().map((rows) => rows.map((r) => r.collectionId).toSet());
  }
}
