import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/goals/celebration.dart';
import 'package:shared_preferences/shared_preferences.dart';

DayTotal _day(DateTime d, int minutes) => DayTotal(
  dayKey: StatsRepository.dayKeyOf(d),
  seconds: minutes * 60,
  words: 0,
);

void main() {
  late SharedPreferences prefs;
  late DateTime now;
  late GoalDetector detector;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    now = DateTime(2026, 7, 11, 21, 30);
    detector = GoalDetector(CelebrationLedger(prefs), now: () => now);
  });

  group('daily goal', () {
    test('fires when today reaches the goal, not before', () {
      expect(
        detector.check(totals: [_day(now, 14)], goalMinutes: 15),
        isEmpty,
      );
      final earned = detector.check(
        totals: [_day(now, 15)],
        goalMinutes: 15,
        bookId: 'b1',
        bookTitle: 'Dune',
      );
      expect(earned, hasLength(1));
      final c = earned.single;
      expect(c.kind, CelebrationKind.dailyGoal);
      expect(c.dayKey, 20260711);
      expect(c.minutes, 15);
      expect(c.goalMinutes, 15);
      expect(c.bookId, 'b1');
    });

    test('fires only once per day, across detector instances', () {
      expect(detector.check(totals: [_day(now, 20)], goalMinutes: 15), hasLength(1));
      expect(detector.check(totals: [_day(now, 40)], goalMinutes: 15), isEmpty);
      // A restart reads the same ledger back.
      final again = GoalDetector(CelebrationLedger(prefs), now: () => now);
      expect(again.check(totals: [_day(now, 60)], goalMinutes: 15), isEmpty);
    });

    test('midnight rollover: the new day can be celebrated again', () {
      expect(detector.check(totals: [_day(now, 20)], goalMinutes: 15), hasLength(1));
      // Just past midnight, yesterday's reading doesn't count for today.
      now = DateTime(2026, 7, 12, 0, 5);
      final yesterday = DateTime(2026, 7, 11);
      expect(
        detector.check(
          totals: [_day(yesterday, 20), _day(now, 3)],
          goalMinutes: 15,
        ),
        isEmpty,
      );
      final earned = detector.check(
        totals: [_day(yesterday, 20), _day(now, 16)],
        goalMinutes: 15,
      );
      expect(earned.single.dayKey, 20260712);
    });

    test('raising the goal after reaching it does not fire again', () {
      expect(detector.check(totals: [_day(now, 20)], goalMinutes: 15), hasLength(1));
      expect(detector.check(totals: [_day(now, 31)], goalMinutes: 30), isEmpty);
    });

    test('lowering the goal below what was read fires once', () {
      expect(detector.check(totals: [_day(now, 20)], goalMinutes: 30), isEmpty);
      final earned = detector.check(totals: [_day(now, 20)], goalMinutes: 15);
      expect(earned.single.goalMinutes, 15);
      expect(detector.check(totals: [_day(now, 20)], goalMinutes: 10), isEmpty);
    });

    test('a zero goal never fires', () {
      expect(detector.check(totals: [_day(now, 90)], goalMinutes: 0), isEmpty);
    });
  });

  group('streak milestones', () {
    List<DayTotal> run(int days, {int todayMinutes = 5}) => [
      for (var i = days - 1; i >= 1; i--)
        _day(DateTime(now.year, now.month, now.day - i), 5),
      _day(now, todayMinutes),
    ];

    test('fire on the day the streak reaches 7, once', () {
      expect(detector.check(totals: run(6), goalMinutes: 60), isEmpty);
      final earned = detector.check(totals: run(7), goalMinutes: 60);
      expect(earned.single.kind, CelebrationKind.streak);
      expect(earned.single.streak, 7);
      expect(detector.check(totals: run(7), goalMinutes: 60), isEmpty);
    });

    test('a streak anchored on yesterday is not a milestone today', () {
      final totals = run(8)..removeLast();
      expect(detector.check(totals: totals, goalMinutes: 60), isEmpty);
    });

    test('goal and milestone can land together', () {
      final earned = detector.check(
        totals: run(30, todayMinutes: 20),
        goalMinutes: 15,
      );
      expect(earned.map((c) => c.kind), [
        CelebrationKind.dailyGoal,
        CelebrationKind.streak,
      ]);
    });
  });

  group('book finished', () {
    test('fires once per book', () {
      final c = detector.bookFinished(
        bookId: 'b1',
        bookTitle: 'Dune',
        totals: [_day(now, 5)],
        goalMinutes: 15,
      );
      expect(c?.kind, CelebrationKind.bookFinished);
      expect(c?.bookTitle, 'Dune');
      now = DateTime(2026, 8, 1);
      expect(
        detector.bookFinished(
          bookId: 'b1',
          bookTitle: 'Dune',
          totals: const [],
          goalMinutes: 15,
        ),
        isNull,
      );
    });

    test('isAtBookEnd needs the last stretch, not just the second half', () {
      expect(isAtBookEnd(999, 1000), isTrue);
      expect(isAtBookEnd(920, 1000), isTrue);
      expect(isAtBookEnd(850, 1000), isFalse);
      // A phone page (~300 words) before the end of a long book.
      expect(isAtBookEnd(99700, 100000), isTrue);
      expect(isAtBookEnd(99000, 100000), isFalse);
      expect(isAtBookEnd(29500, 30000), isTrue);
      expect(isAtBookEnd(29000, 30000), isFalse);
      expect(isAtBookEnd(0, 1), isFalse);
    });
  });

  group('ledger', () {
    test('round-trips through JSON and keeps order', () {
      final ledger = CelebrationLedger(prefs);
      final a = Celebration(
        kind: CelebrationKind.dailyGoal,
        dayKey: 20260710,
        at: DateTime(2026, 7, 10, 20),
        minutes: 22,
        goalMinutes: 20,
        streak: 3,
        bookId: 'b1',
        bookTitle: 'Dune',
      );
      final b = Celebration(
        kind: CelebrationKind.streak,
        dayKey: 20260711,
        at: DateTime(2026, 7, 11, 20),
        streak: 7,
      );
      expect(ledger.record(a), isTrue);
      expect(ledger.record(b), isTrue);
      expect(ledger.record(a), isFalse);
      final back = CelebrationLedger(prefs).load();
      expect(back, [a, b]);
      expect(back.first.bookTitle, 'Dune');
      expect(back.first.streak, 3);
    });

    test('survives corrupt storage', () async {
      SharedPreferences.setMockInitialValues({
        CelebrationLedger.prefKey: '{not json',
      });
      final p = await SharedPreferences.getInstance();
      expect(CelebrationLedger(p).load(), isEmpty);
    });

    test('is capped', () {
      final ledger = CelebrationLedger(prefs);
      for (var i = 0; i < CelebrationLedger.maxEntries + 5; i++) {
        ledger.record(
          Celebration(
            kind: CelebrationKind.bookFinished,
            dayKey: 20260101,
            at: DateTime(2026),
            bookId: 'b$i',
          ),
        );
      }
      final all = ledger.load();
      expect(all, hasLength(CelebrationLedger.maxEntries));
      expect(all.last.bookId, 'b${CelebrationLedger.maxEntries + 4}');
    });

    test('notification payload points back at the celebration', () {
      final c = Celebration(
        kind: CelebrationKind.dailyGoal,
        dayKey: 20260711,
        at: now,
      );
      expect(Celebration.keyFromPayload(c.payload), c.key);
      expect(Celebration.keyFromPayload('garbage'), isNull);
      expect(c.notificationId, isNonNegative);
    });
  });

  group('week summary', () {
    test('Monday-first, with goal / read / none / future days', () {
      // 2026-07-11 is a Saturday.
      final s = WeekSummary.of(
        [
          _day(DateTime(2026, 7, 6), 20), // Mon: goal
          _day(DateTime(2026, 7, 7), 5), // Tue: read
          _day(DateTime(2026, 7, 11), 16), // Sat (today): goal
        ],
        goalMinutes: 15,
        now: now,
      );
      expect(s.todayIndex, 5);
      expect(s.days, [
        WeekDayState.goal,
        WeekDayState.read,
        WeekDayState.none,
        WeekDayState.none,
        WeekDayState.none,
        WeekDayState.goal,
        WeekDayState.future,
      ]);
      expect(s.goalDays, 2);
      expect(s.dates.first, DateTime(2026, 7, 6));
    });
  });
}
