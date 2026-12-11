import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';

/// Recreates a v4 database by hand (the schema before stats/collections),
/// then opens it with the real AppDatabase and verifies the 4→5 migration
/// creates the new tables without touching existing rows.
void main() {
  _v5ToV6();
  _v6ToV7();
  _v7ToV8();
  test('migrating a v4 database to v5 keeps books and adds new tables',
      () async {
    final dir = await Directory.systemTemp.createTemp('kachow_migration');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v4.sqlite');

    // Build the v4 schema manually, then release the file.
    final raw = _RawDb(NativeDatabase(file));
    await raw.customStatement('''
      CREATE TABLE books (
        id TEXT NOT NULL PRIMARY KEY,
        title TEXT NOT NULL,
        author TEXT NOT NULL DEFAULT '',
        format TEXT NOT NULL,
        cover_path TEXT NULL,
        cover_seed INTEGER NOT NULL DEFAULT 0,
        token_count INTEGER NOT NULL,
        sentence_count INTEGER NOT NULL,
        paragraph_count INTEGER NOT NULL,
        page_count INTEGER NULL,
        chapter_count INTEGER NULL,
        language TEXT NULL,
        publisher TEXT NULL,
        description TEXT NULL,
        current_token INTEGER NOT NULL DEFAULT 0,
        imported_at INTEGER NOT NULL,
        last_opened_at INTEGER NULL,
        quality_json TEXT NOT NULL DEFAULT '{}'
      )
    ''');
    await raw.customStatement('''
      CREATE TABLE bookmarks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        book_id TEXT NOT NULL,
        token_index INTEGER NOT NULL,
        preview TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL
      )
    ''');
    await raw.customStatement(
      "INSERT INTO books (id, title, format, token_count, sentence_count, "
      "paragraph_count, imported_at) "
      "VALUES ('b1', 'Kept book', 'epub', 100, 10, 5, 1751328000)",
    );
    await raw.customStatement('PRAGMA user_version = 4');
    await raw.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    // Any query triggers open + migration.
    final books = await db.select(db.books).get();
    expect(books.single.title, 'Kept book');

    // New tables exist and accept rows.
    await db
        .into(db.readingSessions)
        .insert(
          ReadingSessionsCompanion.insert(
            bookId: 'b1',
            dayKey: 20260711,
            startedAt: DateTime(2026, 7, 11),
          ),
        );
    await db
        .into(db.collections)
        .insert(
          CollectionsCompanion.insert(
            id: 'c1',
            name: 'Fiction',
            createdAt: DateTime(2026, 7, 11),
          ),
        );
    await db
        .into(db.collectionBooks)
        .insert(
          CollectionBooksCompanion.insert(
            collectionId: 'c1',
            bookId: 'b1',
            addedAt: DateTime(2026, 7, 11),
          ),
        );

    expect(await db.select(db.readingSessions).get(), hasLength(1));
    expect(await db.select(db.collections).get(), hasLength(1));
    expect(await db.select(db.collectionBooks).get(), hasLength(1));
    await db.close();
  });
}

/// v5 → v6 adds the highlights table (with its book index) and leaves
/// books and bookmarks untouched.
void _v5ToV6() {
  test('migrating a v5 database to v6 adds highlights', () async {
    final dir = await Directory.systemTemp.createTemp('kachow_migration6');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v5.sqlite');

    // Produce a genuine v5 file: let the real database create everything,
    // then drop the v6 table and rewind the version — exactly what an
    // install from before highlights holds.
    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh
        .into(fresh.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Kept book',
            format: 'epub',
            tokenCount: 100,
            sentenceCount: 10,
            paragraphCount: 5,
            importedAt: DateTime(2026, 7, 1),
          ),
        );
    await fresh
        .into(fresh.bookmarks)
        .insert(
          BookmarksCompanion.insert(
            bookId: 'b1',
            tokenIndex: 7,
            createdAt: DateTime(2026, 7, 1),
          ),
        );
    await fresh.customStatement('DROP INDEX IF EXISTS idx_highlights_book');
    await fresh.customStatement('DROP TABLE highlights');
    await _dropContentHash(fresh);
    await fresh.customStatement('PRAGMA user_version = 5');
    await fresh.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    expect((await db.select(db.books).get()).single.title, 'Kept book');
    expect((await db.select(db.bookmarks).get()).single.tokenIndex, 7);

    await db
        .into(db.highlights)
        .insert(
          HighlightsCompanion.insert(
            bookId: 'b1',
            startToken: 3,
            endToken: 9,
            color: HighlightColor.green,
            note: const Value('A thought'),
            createdAt: DateTime(2026, 7, 2),
            updatedAt: DateTime(2026, 7, 2),
          ),
        );
    final h = (await db.select(db.highlights).get()).single;
    expect((h.startToken, h.endToken), (3, 9));
    expect(h.color, HighlightColor.green);
    expect(h.underline, isFalse);
    expect(h.note, 'A thought');

    final index = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'idx_highlights_book'",
        )
        .get();
    expect(index, hasLength(1));
    await db.close();
  });
}

/// Removes the v7 content-hash column (and its index) from a freshly
/// created database, rewinding the books table to its v6 shape.
Future<void> _dropContentHash(AppDatabase db) async {
  await _dropSourceUrl(db);
  await db.customStatement('DROP INDEX IF EXISTS idx_books_content_hash');
  await db.customStatement('ALTER TABLE books DROP COLUMN content_hash');
}

/// Removes the v8 source-URL column, rewinding books to its v7 shape.
Future<void> _dropSourceUrl(AppDatabase db) async {
  await db.customStatement('ALTER TABLE books DROP COLUMN source_url');
}

/// v7 → v8 adds the nullable books.source_url column for saved web
/// articles; existing books keep every field and have no source.
void _v7ToV8() {
  test('migrating a v7 database to v8 adds the source URL', () async {
    final dir = await Directory.systemTemp.createTemp('kachow_migration8');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v7.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh
        .into(fresh.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Kept book',
            format: 'epub',
            tokenCount: 100,
            sentenceCount: 10,
            paragraphCount: 5,
            contentHash: const Value('abc'),
            importedAt: DateTime(2026, 7, 1),
          ),
        );
    await _dropSourceUrl(fresh);
    await fresh.customStatement('PRAGMA user_version = 7');
    await fresh.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final book = (await db.select(db.books).get()).single;
    expect(book.contentHash, 'abc');
    expect(book.sourceUrl, isNull);
    await (db.update(db.books)..where((b) => b.id.equals('b1'))).write(
      const BooksCompanion(sourceUrl: Value('https://example.com/a')),
    );
    expect(
      (await db.select(db.books).get()).single.sourceUrl,
      'https://example.com/a',
    );
    expect(db.schemaVersion, 8);
    await db.close();
  });
}

/// v6 → v7 adds the nullable books.content_hash column (plus its index)
/// for exact-duplicate detection; existing books keep every field and
/// simply have no hash yet.
void _v6ToV7() {
  test('migrating a v6 database to v7 adds the content hash', () async {
    final dir = await Directory.systemTemp.createTemp('kachow_migration7');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/v6.sqlite');

    final fresh = AppDatabase.forTesting(NativeDatabase(file));
    await fresh
        .into(fresh.books)
        .insert(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Kept book',
            format: 'pdf',
            tokenCount: 100,
            sentenceCount: 10,
            paragraphCount: 5,
            currentToken: const Value(42),
            importedAt: DateTime(2026, 7, 1),
          ),
        );
    await fresh
        .into(fresh.highlights)
        .insert(
          HighlightsCompanion.insert(
            bookId: 'b1',
            startToken: 3,
            endToken: 9,
            color: HighlightColor.yellow,
            createdAt: DateTime(2026, 7, 2),
            updatedAt: DateTime(2026, 7, 2),
          ),
        );
    await _dropContentHash(fresh);
    await fresh.customStatement('PRAGMA user_version = 6');
    await fresh.close();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    final book = (await db.select(db.books).get()).single;
    expect(book.title, 'Kept book');
    expect(book.currentToken, 42);
    expect(book.contentHash, isNull);
    expect(await db.select(db.highlights).get(), hasLength(1));

    await (db.update(db.books)..where((b) => b.id.equals('b1'))).write(
      const BooksCompanion(contentHash: Value('abc123')),
    );
    final hashed = await (db.select(
      db.books,
    )..where((b) => b.contentHash.equals('abc123'))).getSingle();
    expect(hashed.id, 'b1');

    final index = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'index' "
          "AND name = 'idx_books_content_hash'",
        )
        .get();
    expect(index, hasLength(1));
    expect(db.schemaVersion, greaterThanOrEqualTo(7));
    await db.close();
  });
}

/// Minimal drift shim to run raw DDL against the executor before the real
/// AppDatabase opens it.
class _RawDb extends GeneratedDatabase {
  _RawDb(super.executor);

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration =>
      MigrationStrategy(onCreate: (m) async {});
}
