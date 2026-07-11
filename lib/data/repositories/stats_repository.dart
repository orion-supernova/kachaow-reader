import 'package:drift/drift.dart';

import '../db/app_database.dart';

/// Aggregated reading for one local calendar day.
class DayTotal {
  const DayTotal({
    required this.dayKey,
    required this.seconds,
    required this.words,
  });

  /// Local yyyyMMdd, e.g. 20260711.
  final int dayKey;
  final int seconds;
  final int words;
}

/// Lifetime totals for a single book.
class BookTotal {
  const BookTotal({
    required this.seconds,
    required this.words,
    required this.sessions,
  });

  final int seconds;
  final int words;
  final int sessions;
}

/// Reading time per book, joined with whatever book metadata still exists
/// (null title = the book was deleted; history is kept).
class BookTime {
  const BookTime({required this.bookId, required this.seconds, this.title});

  final String bookId;
  final int seconds;
  final String? title;
}

/// Reads and writes [ReadingSessions]; all streak/goal math lives in the
/// pure ReadingStats model on top of [watchDayTotals].
class StatsRepository {
  StatsRepository(this._db);

  final AppDatabase _db;

  static int dayKeyOf(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

  Future<int> startSession({
    required String bookId,
    required DateTime startedAt,
  }) {
    return _db
        .into(_db.readingSessions)
        .insert(
          ReadingSessionsCompanion.insert(
            bookId: bookId,
            dayKey: dayKeyOf(startedAt),
            startedAt: startedAt,
          ),
        );
  }

  /// Writes the session's cumulative totals (not deltas) so a repeated
  /// flush is idempotent.
  Future<void> updateSession(
    int id, {
    required int seconds,
    required int words,
  }) async {
    await (_db.update(_db.readingSessions)..where((s) => s.id.equals(id)))
        .write(
          ReadingSessionsCompanion(
            seconds: Value(seconds),
            wordsRead: Value(words),
          ),
        );
  }

  Stream<List<DayTotal>> watchDayTotals({int lastNDays = 400}) {
    final query = _db.customSelect(
      'SELECT day_key, SUM(seconds) AS total_seconds, '
      'SUM(words_read) AS total_words '
      'FROM reading_sessions '
      'GROUP BY day_key ORDER BY day_key DESC LIMIT ?',
      variables: [Variable.withInt(lastNDays)],
      readsFrom: {_db.readingSessions},
    );
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => DayTotal(
              dayKey: r.read<int>('day_key'),
              seconds: r.read<int>('total_seconds'),
              words: r.read<int>('total_words'),
            ),
          )
          .toList(),
    );
  }

  Stream<BookTotal> watchBookTotals(String bookId) {
    final query = _db.customSelect(
      'SELECT COALESCE(SUM(seconds), 0) AS total_seconds, '
      'COALESCE(SUM(words_read), 0) AS total_words, '
      'COUNT(*) AS session_count '
      'FROM reading_sessions WHERE book_id = ?',
      variables: [Variable.withString(bookId)],
      readsFrom: {_db.readingSessions},
    );
    return query.watchSingle().map(
      (r) => BookTotal(
        seconds: r.read<int>('total_seconds'),
        words: r.read<int>('total_words'),
        sessions: r.read<int>('session_count'),
      ),
    );
  }

  /// Books ranked by lifetime reading time. Sessions of deleted books
  /// surface with a null title.
  Stream<List<BookTime>> watchTimePerBook({int limit = 20}) {
    final query = _db.customSelect(
      'SELECT s.book_id, SUM(s.seconds) AS total_seconds, b.title '
      'FROM reading_sessions s LEFT JOIN books b ON b.id = s.book_id '
      'GROUP BY s.book_id ORDER BY total_seconds DESC LIMIT ?',
      variables: [Variable.withInt(limit)],
      readsFrom: {_db.readingSessions, _db.books},
    );
    return query.watch().map(
      (rows) => rows
          .map(
            (r) => BookTime(
              bookId: r.read<String>('book_id'),
              seconds: r.read<int>('total_seconds'),
              title: r.read<String?>('title'),
            ),
          )
          .toList(),
    );
  }

  /// Count of books read to the end (still in the library).
  Stream<int> watchBooksFinished() {
    final query = _db.customSelect(
      'SELECT COUNT(*) AS finished FROM books '
      'WHERE token_count > 1 AND current_token >= token_count - 1',
      readsFrom: {_db.books},
    );
    return query.watchSingle().map((r) => r.read<int>('finished'));
  }
}
