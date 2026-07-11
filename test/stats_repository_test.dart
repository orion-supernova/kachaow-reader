import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/library_repository.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:drift/drift.dart' show Value;

void main() {
  late AppDatabase db;
  late StatsRepository stats;
  late LibraryRepository library;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    stats = StatsRepository(db);
    library = LibraryRepository(db, TokenCacheStore());
  });

  tearDown(() => db.close());

  Future<void> insertBook(String id, {int tokens = 1000, int current = 0}) {
    return library.insertBook(
      BooksCompanion.insert(
        id: id,
        title: 'Book $id',
        format: 'epub',
        tokenCount: tokens,
        sentenceCount: 50,
        paragraphCount: 10,
        currentToken: Value(current),
        importedAt: DateTime(2026, 7, 1),
      ),
    );
  }

  test('session insert/update aggregates into day totals', () async {
    final day = DateTime(2026, 7, 11, 9);
    final id = await stats.startSession(bookId: 'b1', startedAt: day);
    await stats.updateSession(id, seconds: 60, words: 250);
    await stats.updateSession(id, seconds: 180, words: 700); // cumulative

    final id2 = await stats.startSession(bookId: 'b2', startedAt: day);
    await stats.updateSession(id2, seconds: 120, words: 400);

    final totals = await stats.watchDayTotals().first;
    expect(totals, hasLength(1));
    expect(totals.single.dayKey, 20260711);
    expect(totals.single.seconds, 300); // 180 + 120, not 60+180+120
    expect(totals.single.words, 1100);
  });

  test('per-book totals and session counts', () async {
    final day = DateTime(2026, 7, 10);
    final a = await stats.startSession(bookId: 'b1', startedAt: day);
    await stats.updateSession(a, seconds: 100, words: 300);
    final b = await stats.startSession(bookId: 'b1', startedAt: day);
    await stats.updateSession(b, seconds: 50, words: 100);

    final totals = await stats.watchBookTotals('b1').first;
    expect(totals.seconds, 150);
    expect(totals.words, 400);
    expect(totals.sessions, 2);
  });

  test('time per book keeps sessions of deleted books (null title)', () async {
    await insertBook('alive');
    final s1 = await stats.startSession(
      bookId: 'alive',
      startedAt: DateTime(2026, 7, 10),
    );
    await stats.updateSession(s1, seconds: 100, words: 10);
    final s2 = await stats.startSession(
      bookId: 'ghost',
      startedAt: DateTime(2026, 7, 10),
    );
    await stats.updateSession(s2, seconds: 999, words: 10);

    final rows = await stats.watchTimePerBook().first;
    expect(rows, hasLength(2));
    expect(rows.first.bookId, 'ghost'); // most time, but deleted
    expect(rows.first.title, isNull);
    expect(rows.last.title, 'Book alive');
  });

  test('books finished counts fully-read books only', () async {
    await insertBook('done', tokens: 100, current: 99);
    await insertBook('half', tokens: 100, current: 50);
    expect(await stats.watchBooksFinished().first, 1);
  });

  test('deleting a book keeps its reading sessions', () async {
    await insertBook('b1');
    final s = await stats.startSession(
      bookId: 'b1',
      startedAt: DateTime(2026, 7, 11),
    );
    await stats.updateSession(s, seconds: 300, words: 900);

    final book = await library.getBook('b1');
    await library.deleteBook(book!);

    final totals = await stats.watchDayTotals().first;
    expect(totals.single.seconds, 300, reason: 'history survives deletion');
  });
}
