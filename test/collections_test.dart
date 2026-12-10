import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';

void main() {
  late AppDatabase db;
  late LibraryRepository library;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    library = LibraryRepository(db, TokenCacheStore());
  });

  tearDown(() => db.close());

  Future<void> insertBook(String id) => library.insertBook(
    BooksCompanion.insert(
      id: id,
      title: 'Book $id',
      format: 'epub',
      tokenCount: 100,
      sentenceCount: 10,
      paragraphCount: 5,
      importedAt: DateTime(2026, 7, 1),
    ),
  );

  test('create, rename, and watch collections in sort order', () async {
    final first = await library.createCollection('Fiction');
    final second = await library.createCollection('Research');

    var all = await library.watchCollections().first;
    expect(all.map((c) => c.name), ['Fiction', 'Research']);
    expect(all.first.id, first);

    await library.renameCollection(second, 'Deep work');
    all = await library.watchCollections().first;
    expect(all.map((c) => c.name), ['Fiction', 'Deep work']);
  });

  test('books link both ways and unlink cleanly', () async {
    await insertBook('b1');
    await insertBook('b2');
    final c = await library.createCollection('Fiction');

    await library.addToCollection(c, 'b1');
    await library.addToCollection(c, 'b2');
    await library.addToCollection(c, 'b1'); // duplicate is a no-op

    expect(await library.watchBookIdsInCollection(c).first, {'b1', 'b2'});
    expect(await library.watchCollectionIdsForBook('b1').first, {c});

    await library.removeFromCollection(c, 'b1');
    expect(await library.watchBookIdsInCollection(c).first, {'b2'});
  });

  test('deleting a collection keeps the books', () async {
    await insertBook('b1');
    final c = await library.createCollection('Doomed');
    await library.addToCollection(c, 'b1');

    await library.deleteCollection(c);

    expect(await library.watchCollections().first, isEmpty);
    expect(await library.getBook('b1'), isNotNull);
    expect(await library.watchCollectionIdsForBook('b1').first, isEmpty);
  });

  test('deleting a book unlinks it from all collections', () async {
    await insertBook('b1');
    final c1 = await library.createCollection('One');
    final c2 = await library.createCollection('Two');
    await library.addToCollection(c1, 'b1');
    await library.addToCollection(c2, 'b1');

    final book = await library.getBook('b1');
    await library.deleteBook(book!);

    expect(await library.watchBookIdsInCollection(c1).first, isEmpty);
    expect(await library.watchBookIdsInCollection(c2).first, isEmpty);
  });

  test('findDuplicate matches case-insensitive title + format + length',
      () async {
    await insertBook('b1');

    expect(
      await library.findDuplicate(
        title: 'BOOK B1',
        format: 'epub',
        tokenCount: 100,
      ),
      isNotNull,
    );
    expect(
      await library.findDuplicate(
        title: 'Book b1',
        format: 'pdf',
        tokenCount: 100,
      ),
      isNull,
    );
    expect(
      await library.findDuplicate(
        title: 'Book b1',
        format: 'epub',
        tokenCount: 999,
      ),
      isNull,
    );
  });

  test('findDuplicate folds non-ASCII case, Turkish i included', () async {
    for (final (id, title) in [('e', 'Études'), ('t', 'çalışma İzni')]) {
      await library.insertBook(
        BooksCompanion.insert(
          id: id,
          title: title,
          format: 'epub',
          tokenCount: 42,
          sentenceCount: 1,
          paragraphCount: 1,
          importedAt: DateTime(2026, 7, 1),
        ),
      );
    }
    final etudes = await library.findDuplicate(
      title: 'ÉTUDES',
      format: 'epub',
      tokenCount: 42,
    );
    expect(etudes?.id, 'e');
    final turkish = await library.findDuplicate(
      title: 'ÇALIŞMA izni',
      format: 'epub',
      tokenCount: 42,
    );
    expect(turkish?.id, 't');
  });
}
