import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/models/reading_stats.dart';

DayTotal _day(DateTime d, int seconds, {int words = 0}) =>
    DayTotal(dayKey: StatsRepository.dayKeyOf(d), seconds: seconds, words: words);

void main() {
  final now = DateTime(2026, 7, 11, 14, 30); // a Saturday afternoon
  final today = DateTime(2026, 7, 11);

  group('current streak', () {
    test('empty history has no streak', () {
      final s = ReadingStats.fromDayTotals(const [], now: now);
      expect(s.currentStreak, 0);
      expect(s.longestStreak, 0);
      expect(s.minutesToday, 0);
    });

    test('reading today starts a 1-day streak', () {
      final s = ReadingStats.fromDayTotals([_day(today, 300)], now: now);
      expect(s.currentStreak, 1);
    });

    test('an empty today does not break yesterday-anchored streak', () {
      final s = ReadingStats.fromDayTotals([
        _day(today.subtract(const Duration(days: 1)), 300),
        _day(today.subtract(const Duration(days: 2)), 300),
      ], now: now);
      expect(s.currentStreak, 2);
    });

    test('a gap two days ago ends the streak', () {
      final s = ReadingStats.fromDayTotals([
        _day(today, 300),
        // yesterday missing
        _day(today.subtract(const Duration(days: 2)), 300),
      ], now: now);
      expect(s.currentStreak, 1);
    });

    test('below-threshold days do not count', () {
      final s = ReadingStats.fromDayTotals([
        _day(today, 30), // under 60s
        _day(today.subtract(const Duration(days: 1)), 300),
      ], now: now);
      // Today doesn't qualify but doesn't break; yesterday anchors.
      expect(s.currentStreak, 1);
    });

    test('long consecutive run counts fully across month boundary', () {
      final days = [
        for (var i = 0; i < 45; i++)
          _day(today.subtract(Duration(days: i)), 120),
      ];
      final s = ReadingStats.fromDayTotals(days, now: now);
      expect(s.currentStreak, 45);
      expect(s.longestStreak, 45);
    });
  });

  group('longest streak', () {
    test('finds a past run longer than the current one', () {
      final s = ReadingStats.fromDayTotals([
        _day(today, 300),
        // 3-day run last month
        _day(DateTime(2026, 6, 3), 300),
        _day(DateTime(2026, 6, 2), 300),
        _day(DateTime(2026, 6, 1), 300),
      ], now: now);
      expect(s.currentStreak, 1);
      expect(s.longestStreak, 3);
    });
  });

  group('aggregates', () {
    test('totals, avg wpm and zero-filled 14-day window', () {
      final s = ReadingStats.fromDayTotals([
        _day(today, 600, words: 2500),
        _day(today.subtract(const Duration(days: 3)), 1200, words: 5000),
      ], now: now);
      expect(s.minutesToday, 10);
      expect(s.wordsToday, 2500);
      expect(s.totalMinutes, 30);
      expect(s.totalWords, 7500);
      expect(s.avgWpm, closeTo(250, 0.5));
      expect(s.last14Days.length, 14);
      expect(s.last14Days.last.seconds, 600); // today is last
      expect(s.last14Days[10].seconds, 1200); // 3 days ago
      expect(s.last14Days.first.seconds, 0); // zero-filled
    });

    test('avg wpm guards against tiny samples', () {
      final s = ReadingStats.fromDayTotals(
        [_day(today, 10, words: 500)],
        now: now,
      );
      expect(s.avgWpm, 0);
    });
  });
}
