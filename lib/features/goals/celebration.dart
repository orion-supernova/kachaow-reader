import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/stats_repository.dart';
import '../../models/reading_stats.dart';

/// What a celebration marks.
enum CelebrationKind {
  /// Today's reading reached the daily goal.
  dailyGoal,

  /// The reading streak reached one of [kStreakMilestones].
  streak,

  /// A book was read to its last page.
  bookFinished,
}

/// Streak lengths worth a celebration of their own.
const kStreakMilestones = [7, 30, 100, 365];

/// One moment worth celebrating, as recorded in the [CelebrationLedger].
@immutable
class Celebration {
  const Celebration({
    required this.kind,
    required this.dayKey,
    required this.at,
    this.minutes = 0,
    this.goalMinutes = 0,
    this.streak = 0,
    this.bookId,
    this.bookTitle,
  });

  final CelebrationKind kind;

  /// Local yyyyMMdd of the day it happened.
  final int dayKey;
  final DateTime at;

  /// Minutes read that day when it happened.
  final int minutes;

  /// The goal in force when it happened (a later change of goal doesn't
  /// rewrite history).
  final int goalMinutes;

  /// The streak in days when it happened.
  final int streak;

  /// The book being read (and, for [CelebrationKind.bookFinished], the
  /// book finished).
  final String? bookId;
  final String? bookTitle;

  /// Stable identity: at most one of each per day (goal), per streak run
  /// length per day (milestone), per book (finished).
  String get key => switch (kind) {
    CelebrationKind.dailyGoal => 'goal:$dayKey',
    CelebrationKind.streak => 'streak:$streak:$dayKey',
    CelebrationKind.bookFinished => 'book:$bookId',
  };

  /// Notification id, stable per celebration so a re-show replaces.
  int get notificationId => key.hashCode & 0x7fffffff;

  /// Opaque tap payload for a notification (see [fromPayload]).
  String get payload => jsonEncode({'celebration': key});

  /// The celebration [key] a notification payload points at, if any.
  static String? keyFromPayload(String payload) {
    try {
      final m = jsonDecode(payload);
      if (m is Map && m['celebration'] is String) {
        return m['celebration'] as String;
      }
    } catch (_) {}
    return null;
  }

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'day': dayKey,
    'at': at.toIso8601String(),
    if (minutes > 0) 'min': minutes,
    if (goalMinutes > 0) 'goal': goalMinutes,
    if (streak > 0) 'streak': streak,
    'book': ?bookId,
    'title': ?bookTitle,
  };

  static Celebration? fromJson(Object? json) {
    if (json is! Map) return null;
    final kind = CelebrationKind.values.asNameMap()[json['kind']];
    final day = json['day'];
    final at = DateTime.tryParse('${json['at']}');
    if (kind == null || day is! int || at == null) return null;
    int n(Object? v) => v is int ? v : 0;
    return Celebration(
      kind: kind,
      dayKey: day,
      at: at,
      minutes: n(json['min']),
      goalMinutes: n(json['goal']),
      streak: n(json['streak']),
      bookId: json['book'] as String?,
      bookTitle: json['title'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Celebration &&
      other.key == key &&
      other.at == at &&
      other.minutes == minutes;

  @override
  int get hashCode => Object.hash(key, at, minutes);

  @override
  String toString() => 'Celebration($key, ${minutes}min)';
}

/// The record of everything already celebrated: what makes a goal fire
/// once per day and a book once ever, across restarts. Newest last.
///
/// Kept in SharedPreferences (small, and no schema migration), capped at
/// [maxEntries].
class CelebrationLedger {
  CelebrationLedger(this._prefs);

  static const prefKey = 'goals.celebrations.v1';
  static const maxEntries = 500;

  final SharedPreferences _prefs;

  List<Celebration> load() {
    final raw = _prefs.getString(prefKey);
    if (raw == null) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [for (final e in list) ?Celebration.fromJson(e)];
    } catch (_) {
      return const [];
    }
  }

  /// Appends [c] unless one with the same key is already recorded.
  /// Returns whether it was new.
  bool record(Celebration c) {
    final all = load();
    if (all.any((e) => e.key == c.key)) return false;
    final next = [...all, c];
    final kept = next.length > maxEntries
        ? next.sublist(next.length - maxEntries)
        : next;
    _prefs.setString(
      prefKey,
      jsonEncode([for (final e in kept) e.toJson()]),
    );
    return true;
  }

  bool has(String key) => load().any((e) => e.key == key);
}

/// Decides what deserves celebrating, given the reading so far. Pure
/// apart from the ledger, with an injectable clock — the day is always
/// the *local* day at the moment of the check, so a check after midnight
/// (or after flying across time zones) talks about the new day.
///
/// Rules:
///  * The daily goal fires once per local day, the first time today's
///    total reaches the goal in force. Raising the goal afterwards doesn't
///    fire it again; lowering it below what's been read fires it (once)
///    on the next check.
///  * A streak milestone fires on the day the streak (including today)
///    reaches it.
///  * A finished book fires once per book, ever.
class GoalDetector {
  GoalDetector(this._ledger, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final CelebrationLedger _ledger;
  final DateTime Function() _now;

  /// New celebrations earned by [totals] (per-day reading), recorded in
  /// the ledger before they're returned so nothing fires twice — even if
  /// the app dies before showing them.
  List<Celebration> check({
    required List<DayTotal> totals,
    required int goalMinutes,
    String? bookId,
    String? bookTitle,
  }) {
    final now = _now();
    final today = StatsRepository.dayKeyOf(now);
    final todaySeconds = totals
        .where((t) => t.dayKey == today)
        .fold(0, (s, t) => s + t.seconds);
    final minutes = todaySeconds ~/ 60;
    final stats = ReadingStats.fromDayTotals(totals, now: now);
    final readToday = todaySeconds >= ReadingStats.streakThresholdSeconds;
    final streak = readToday ? stats.currentStreak : 0;

    final out = <Celebration>[];
    void earn(Celebration c) {
      if (_ledger.record(c)) out.add(c);
    }

    if (goalMinutes > 0 && todaySeconds >= goalMinutes * 60) {
      earn(
        Celebration(
          kind: CelebrationKind.dailyGoal,
          dayKey: today,
          at: now,
          minutes: minutes,
          goalMinutes: goalMinutes,
          streak: streak,
          bookId: bookId,
          bookTitle: bookTitle,
        ),
      );
    }
    if (kStreakMilestones.contains(streak)) {
      earn(
        Celebration(
          kind: CelebrationKind.streak,
          dayKey: today,
          at: now,
          minutes: minutes,
          goalMinutes: goalMinutes,
          streak: streak,
          bookId: bookId,
          bookTitle: bookTitle,
        ),
      );
    }
    return out;
  }

  /// A finished-book celebration for [bookId], or null if it was already
  /// celebrated.
  Celebration? bookFinished({
    required String bookId,
    required String bookTitle,
    required List<DayTotal> totals,
    required int goalMinutes,
  }) {
    final now = _now();
    final today = StatsRepository.dayKeyOf(now);
    final todaySeconds = totals
        .where((t) => t.dayKey == today)
        .fold(0, (s, t) => s + t.seconds);
    final stats = ReadingStats.fromDayTotals(totals, now: now);
    final c = Celebration(
      kind: CelebrationKind.bookFinished,
      dayKey: today,
      at: now,
      minutes: todaySeconds ~/ 60,
      goalMinutes: goalMinutes,
      streak: stats.currentStreak,
      bookId: bookId,
      bookTitle: bookTitle,
    );
    return _ledger.record(c) ? c : null;
  }
}

/// One day in the weekly row.
enum WeekDayState { future, none, read, goal }

/// The current Monday-first week at a glance, for the celebration's dot
/// row.
@immutable
class WeekSummary {
  const WeekSummary({
    required this.days,
    required this.progress,
    required this.todayIndex,
    required this.dates,
  });

  /// Builds the week containing [now] from per-day totals.
  factory WeekSummary.of(
    List<DayTotal> totals, {
    required int goalMinutes,
    required DateTime now,
  }) {
    final byDay = <int, int>{};
    for (final t in totals) {
      byDay[t.dayKey] = (byDay[t.dayKey] ?? 0) + t.seconds;
    }
    final today = DateTime(now.year, now.month, now.day);
    final goal = goalMinutes * 60;
    final days = <WeekDayState>[];
    final progress = <double>[];
    final dates = <DateTime>[];
    for (var i = 0; i < 7; i++) {
      // Calendar arithmetic, not Duration: DST days aren't 24 h long.
      final d = DateTime(
        today.year,
        today.month,
        today.day - (today.weekday - 1) + i,
      );
      dates.add(d);
      final secs = byDay[StatsRepository.dayKeyOf(d)] ?? 0;
      progress.add(goal <= 0 ? 0 : secs / goal);
      if (d.isAfter(today)) {
        days.add(WeekDayState.future);
      } else if (goal > 0 && secs >= goal) {
        days.add(WeekDayState.goal);
      } else if (secs >= ReadingStats.streakThresholdSeconds) {
        days.add(WeekDayState.read);
      } else {
        days.add(WeekDayState.none);
      }
    }
    return WeekSummary(
      days: days,
      progress: progress,
      todayIndex: today.weekday - 1,
      dates: dates,
    );
  }

  final List<WeekDayState> days;
  final List<double> progress;
  final int todayIndex;
  final List<DateTime> dates;

  int get goalDays => days.where((d) => d == WeekDayState.goal).length;
}

/// Whether reading [index] of [length] tokens means the book is finished:
/// on its last page or two, not merely near the end. The cursor of a paged
/// reader sits on the *first* word of the page shown, so the last page
/// starts a page's worth (a few hundred words; more on a two-page spread)
/// before the end.
bool isAtBookEnd(int index, int length) {
  if (length < 2) return false;
  final left = length - 1 - index;
  final slack = math.min(
    800.0,
    math.max(length * 0.02, math.min(350.0, length * 0.1)),
  );
  return left <= math.max(2.0, slack);
}
