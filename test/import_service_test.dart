import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/import_quality.dart';
import 'package:kachaow_reader/providers.dart';

/// A library whose insert always fails, as a full disk or locked DB would.
class _FailingLibrary extends LibraryRepository {
  _FailingLibrary(super.db, super.cache);

  @override
  Future<void> insertBook(BooksCompanion book) async =>
      throw StateError('database is locked');
}

void main() {
  late Directory dir;
  late AppDatabase db;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('kachow_import_test');
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('a failed commit removes the token cache it already wrote', () async {
    final cache = TokenCacheStore(booksDir: dir);
    final container = ProviderContainer(
      overrides: [
        tokenCacheStoreProvider.overrideWithValue(cache),
        libraryRepositoryProvider.overrideWithValue(_FailingLibrary(db, cache)),
      ],
    );
    addTearDown(container.dispose);

    final tokens = Tokenizer(
      FrequencySet.empty(),
    ).tokenize([RawBlock('A short book with a few words.')]);
    final pending = PendingImport(
      fileName: 'book.txt',
      bytes: Uint8List(0),
      result: IngestionResult(
        tokens: tokens,
        quality: const ImportQuality(),
        title: 'Book',
        author: '',
      ),
    );

    await expectLater(
      container.read(importServiceProvider).commit(pending),
      throwsStateError,
    );
    expect(dir.listSync(), isEmpty);
  });
}
