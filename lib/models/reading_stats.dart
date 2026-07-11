import '../data/repositories/stats_repository.dart';

/// Derived reading statistics — pure math over per-day totals so it can be
/// unit-tested with fabricated days.
class ReadingStats {
  const ReadingStats({
    required this.minutesToday,
    required this.wordsToday,
    required this.currentStreak,
    required this.longestStreak,
    required this.totalMinutes,
    required this.totalWords,
    required this.avgWpm,
    required this.last14Days,
  });

  /// A day keeps the streak alive with at least this much reading.
  static const int streakThresholdSeconds = 60;

  factory ReadingStats.fromDayTotals(
    List<DayTotal> totals, {
    required DateTime now,
  }) {
    final byDay = {for (final t in totals) t.dayKey: t};

    final today = DateTime(now.year, now.month, now.day);
    final todayTotal = byDay[StatsRepository.dayKeyOf(today)];

    // Current streak: walk back day by day. An empty *today* doesn't break
    // it (there's still time to read before midnight) — it just doesn't
    // count, so the walk anchors on yesterday instead.
    bool counts(DateTime day) =>
        (byDay[StatsRepository.dayKeyOf(day)]?.seconds ?? 0) >=
        streakThresholdSeconds;

    var currentStreak = 0;
    var cursor = counts(today)
        ? today
        : today.subtract(const Duration(days: 1));
    while (counts(cursor)) {
      currentStreak++;
      cursor = cursor.subtract(const Duration(days: 1));
    }

    // Longest streak: scan all qualifying days as calendar dates.
    final qualifying =
        totals
            .where((t) => t.seconds >= streakThresholdSeconds)
            .map((t) => t.dayKey)
            .toList()
          ..sort();
    var longest = 0;
    var run = 0;
    int? prev;
    for (final key in qualifying) {
      if (prev != null && _isNextDay(prev, key)) {
        run++;
      } else {
        run = 1;
      }
      if (run > longest) longest = run;
      prev = key;
    }
    if (currentStreak > longest) longest = currentStreak;

    final totalSeconds = totals.fold(0, (sum, t) => sum + t.seconds);
    final totalWords = totals.fold(0, (sum, t) => sum + t.words);

    // Zero-filled window for the daily bar chart, oldest first.
    final last14 = <DayTotal>[
      for (var i = 13; i >= 0; i--)
        () {
          final day = today.subtract(Duration(days: i));
          final key = StatsRepository.dayKeyOf(day);
          return byDay[key] ?? DayTotal(dayKey: key, seconds: 0, words: 0);
        }(),
    ];

    return ReadingStats(
      minutesToday: (todayTotal?.seconds ?? 0) ~/ 60,
      wordsToday: todayTotal?.words ?? 0,
      currentStreak: currentStreak,
      longestStreak: longest,
      totalMinutes: totalSeconds ~/ 60,
      totalWords: totalWords,
      avgWpm: totalSeconds >= 60 ? totalWords / (totalSeconds / 60) : 0,
      last14Days: last14,
    );
  }

  final int minutesToday;
  final int wordsToday;
  final int currentStreak;
  final int longestStreak;
  final int totalMinutes;
  final int totalWords;

  /// Lifetime average across engine-driven reading (Normal-mode minutes
  /// carry no word counts, so this understates slightly for mixed use).
  final double avgWpm;

  /// Oldest → newest, zero-filled.
  final List<DayTotal> last14Days;

  static bool _isNextDay(int fromKey, int toKey) {
    final from = _fromKey(fromKey);
    return StatsRepository.dayKeyOf(from.add(const Duration(days: 1))) ==
        toKey;
  }

  static DateTime _fromKey(int key) =>
      DateTime(key ~/ 10000, (key ~/ 100) % 100, key % 100);
}
