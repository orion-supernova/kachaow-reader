import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';

/// Recreates a v4 database by hand (the schema before stats/collections),
/// then opens it with the real AppDatabase and verifies the 4→5 migration
/// creates the new tables without touching existing rows.
void main() {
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
