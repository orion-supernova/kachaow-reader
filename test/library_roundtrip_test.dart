import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token_codec.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// Points path_provider at a real temp dir so TokenCacheStore works in
/// tests without a device.
class _TempPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _TempPathProvider(this.root);
  final String root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late TokenCacheStore cache;
  late LibraryRepository library;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kachow_test');
    PathProviderPlatform.instance = _TempPathProvider(tempDir.path);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    cache = TokenCacheStore();
    library = LibraryRepository(db, cache);
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) await tempDir.delete(recursive: true);
  });

  test('commit → stream → resume → delete round-trip', () async {
    final tokens = Tokenizer(FrequencySet(const ['the', 'a', 'of'])).tokenize([
      RawBlock('The reader opens a book. It resumes where they left off.'),
    ]);

    // Write the token cache to the real (temp) filesystem.
    await cache.write('book-1', tokens);
    expect((await cache.fileFor('book-1')).existsSync(), isTrue);

    // Insert a library row.
    await library.insertBook(
      BooksCompanion.insert(
        id: 'book-1',
        title: 'Test Book',
        format: 'txt',
        tokenCount: tokens.length,
        sentenceCount: 2,
        paragraphCount: 1,
        importedAt: DateTime(2026),
      ),
    );

    // Reactive stream emits the book.
    final books = await library.watchBooks().first;
    expect(books.single.title, 'Test Book');
    expect(books.single.currentToken, 0);

    // Persist a resume position and read it back.
    await library.savePosition('book-1', 5);
    final resumed = await library.getBook('book-1');
    expect(resumed!.currentToken, 5);

    // Token cache decodes back to the same stream.
    final reloaded = TokenCodec.decode(
      await (await cache.fileFor('book-1')).readAsBytes(),
    );
    expect(reloaded.length, tokens.length);
    expect(
      reloaded.map((t) => t.text).toList(),
      tokens.map((t) => t.text).toList(),
    );

    // Delete removes the row and the cache file.
    await library.deleteBook(resumed);
    expect(await library.getBook('book-1'), isNull);
    expect((await cache.fileFor('book-1')).existsSync(), isFalse);
  });
}
