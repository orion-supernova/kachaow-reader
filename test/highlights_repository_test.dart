import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/models/token.dart';

class _NoCache extends TokenCacheStore {
  @override
  Future<List<Token>> read(String bookId) async => const [];
  @override
  Future<void> write(String bookId, List<Token> t) async {}
  @override
  Future<void> delete(String bookId) async {}
}

void main() {
  late AppDatabase db;
  late LibraryRepository repo;

  Future<Book> seedBook(String id) async {
    await repo.insertBook(
      BooksCompanion.insert(
        id: id,
        title: 'Book $id',
        format: 'txt',
        tokenCount: 500,
        sentenceCount: 10,
        paragraphCount: 10,
        importedAt: DateTime(2026),
      ),
    );
    return (await repo.getBook(id))!;
  }

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = LibraryRepository(db, _NoCache());
  });
  tearDown(() => db.close());

  test('add, update and remove a highlight', () async {
    await seedBook('b1');
    final id = await repo.addHighlight(
      bookId: 'b1',
      startToken: 10,
      endToken: 14,
      color: HighlightColor.blue,
    );
    var h = (await repo.getHighlight(id))!;
    expect((h.startToken, h.endToken), (10, 14));
    expect(h.color, HighlightColor.blue);
    expect(h.underline, isFalse);
    expect(h.note, isNull);

    await repo.updateHighlight(
      id,
      color: HighlightColor.pink,
      underline: true,
      note: const Value('  Worth rereading.  '),
    );
    h = (await repo.getHighlight(id))!;
    expect(h.color, HighlightColor.pink);
    expect(h.underline, isTrue);
    expect(h.note, 'Worth rereading.');

    // A blank note clears it; other fields stay.
    await repo.updateHighlight(id, note: const Value('   '));
    h = (await repo.getHighlight(id))!;
    expect(h.note, isNull);
    expect(h.color, HighlightColor.pink);

    await repo.removeHighlight(id);
    expect(await repo.getHighlight(id), isNull);
  });

  test('overlapping highlights merge into one, keeping every note', () async {
    await seedBook('b1');
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 5,
      endToken: 10,
      color: HighlightColor.yellow,
      note: 'first',
    );
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 20,
      endToken: 25,
      color: HighlightColor.green,
      note: 'second',
    );
    // Untouched neighbour: starts exactly where the new one ends.
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 30,
      endToken: 32,
      color: HighlightColor.blue,
    );
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 8,
      endToken: 30,
      color: HighlightColor.purple,
    );
    final all = await repo.watchHighlights('b1').first;
    expect(all, hasLength(2));
    expect((all[0].startToken, all[0].endToken), (5, 30));
    expect(all[0].color, HighlightColor.purple);
    expect(all[0].note, 'first\n\nsecond');
    expect((all[1].startToken, all[1].endToken), (30, 32));
  });

  test('watch per book and across the library', () async {
    await seedBook('b1');
    await seedBook('b2');
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 40,
      endToken: 41,
      color: HighlightColor.yellow,
    );
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 2,
      endToken: 3,
      color: HighlightColor.yellow,
    );
    await repo.addHighlight(
      bookId: 'b2',
      startToken: 0,
      endToken: 1,
      color: HighlightColor.green,
    );
    final b1 = await repo.watchHighlights('b1').first;
    expect(b1.map((h) => h.startToken), [2, 40], reason: 'reading order');
    expect(await repo.watchAllHighlights().first, hasLength(3));
  });

  test('deleting a book deletes its highlights', () async {
    final b1 = await seedBook('b1');
    await seedBook('b2');
    await repo.addHighlight(
      bookId: 'b1',
      startToken: 1,
      endToken: 2,
      color: HighlightColor.yellow,
    );
    await repo.addHighlight(
      bookId: 'b2',
      startToken: 1,
      endToken: 2,
      color: HighlightColor.yellow,
    );
    await repo.deleteBook(b1);
    final left = await repo.watchAllHighlights().first;
    expect(left.single.bookId, 'b2');
  });
}
