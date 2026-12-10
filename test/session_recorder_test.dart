import 'package:drift/native.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/reader/session_recorder.dart';

void main() {
  late AppDatabase db;
  late StatsRepository stats;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    stats = StatsRepository(db);
  });

  tearDown(() => db.close());

  Future<List<ReadingSession>> sessions() =>
      db.select(db.readingSessions).get();

  test('engine play time and words land in one session row', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 9);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      recorder.onPlayingChanged(true);
      for (var i = 0; i < 500; i++) {
        recorder.onWordAdvanced();
      }
      async.elapse(const Duration(seconds: 90)); // periodic flush at 30/60/90
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      expect(rows, hasLength(1));
      expect(rows.single.seconds, 90);
      expect(rows.single.wordsRead, 500);
      expect(rows.single.dayKey, 20260711);

      recorder.dispose();
      async.flushMicrotasks();
    });
  });

  test('pause stops the clock; resume within idle gap reuses the row', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 9);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      recorder.onPlayingChanged(true);
      async.elapse(const Duration(seconds: 40));
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      // Paused for 2 minutes — under the 5-minute gap.
      async.elapse(const Duration(minutes: 2));
      recorder.onPlayingChanged(true);
      async.elapse(const Duration(seconds: 40));
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      expect(rows, hasLength(1), reason: 'same session across a short pause');
      expect(rows.single.seconds, 80, reason: 'paused time not counted');

      recorder.dispose();
      async.flushMicrotasks();
    });
  });

  test('a long idle gap opens a new session row', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 9);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      recorder.onPlayingChanged(true);
      async.elapse(const Duration(seconds: 61));
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      async.elapse(const Duration(minutes: 10)); // over the 5-minute gap
      recorder.onPlayingChanged(true);
      async.elapse(const Duration(seconds: 61));
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      expect(rows, hasLength(2));
      expect(rows.map((r) => r.seconds), everyElement(61));

      recorder.dispose();
      async.flushMicrotasks();
    });
  });

  test('normal mode counts only while touches keep it alive', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 9);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      recorder.touch();
      async.elapse(const Duration(seconds: 60));
      recorder.touch(); // keep alive
      async.elapse(const Duration(seconds: 60));
      // No further touches: the 2-minute idle timer ends the clock, and
      // the reader sits open for ten more minutes.
      async.elapse(const Duration(minutes: 12));
      recorder.dispose();
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      expect(rows, hasLength(1));
      // Active from the first touch (t=0) until the idle timer fires two
      // minutes after the last touch (t=60) → 180s; the idle ten minutes
      // never count.
      expect(rows.single.seconds, 180);
      expect(rows.single.wordsRead, 0, reason: 'self-paced words unknown');
    });
  });

  test('day rollover after a gap credits the new day', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 23, 50);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      recorder.onPlayingChanged(true);
      async.elapse(const Duration(minutes: 5));
      recorder.onPlayingChanged(false);
      async.flushMicrotasks();

      // Back after midnight, within… no, past the idle gap.
      async.elapse(const Duration(minutes: 20));
      recorder.onPlayingChanged(true);
      async.elapse(const Duration(minutes: 5));
      recorder.onPlayingChanged(false);
      recorder.dispose();
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      expect(rows, hasLength(2));
      expect(rows.first.dayKey, 20260711);
      expect(rows.last.dayKey, 20260712);
    });
  });

  test('reading straight through midnight is split at midnight', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 23, 50);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );

      // Twenty minutes of unbroken listening: 10 before, 10 after midnight.
      recorder.onPlayingChanged(true);
      async.elapse(const Duration(minutes: 20));
      recorder.onPlayingChanged(false);
      recorder.dispose();
      async.flushMicrotasks();

      final rows = _await(sessions(), async)
        ..sort((a, b) => a.dayKey.compareTo(b.dayKey));
      expect(rows, hasLength(2));
      expect(rows.first.dayKey, 20260711);
      expect(rows.first.seconds, 600);
      expect(rows.last.dayKey, 20260712);
      expect(rows.last.seconds, 600);
      expect(rows.last.startedAt, DateTime(2026, 7, 12));
    });
  });

  test('a periodic flush after midnight already credits the new day', () {
    fakeAsync((async) {
      final base = DateTime(2026, 7, 11, 23, 59);
      final recorder = SessionRecorder(
        stats: stats,
        bookId: 'b1',
        now: () => base.add(async.elapsed),
      );
      recorder.onPlayingChanged(true);
      // Still playing two minutes later; only the periodic flush has run.
      async.elapse(const Duration(minutes: 2));
      async.flushMicrotasks();

      final rows = _await(sessions(), async);
      final today = rows.where((r) => r.dayKey == 20260712).toList();
      expect(today, hasLength(1));
      expect(today.single.seconds, 60);

      recorder.dispose();
      async.flushMicrotasks();
    });
  });
}

/// Resolves a future inside fakeAsync by pumping microtasks.
T _await<T>(Future<T> future, FakeAsync async) {
  late T result;
  var done = false;
  Object? error;
  future.then(
    (v) {
      result = v;
      done = true;
    },
    onError: (Object e) {
      error = e;
    },
  );
  async.flushMicrotasks();
  if (error != null) throw error!;
  if (!done) throw StateError('future did not complete');
  return result;
}
