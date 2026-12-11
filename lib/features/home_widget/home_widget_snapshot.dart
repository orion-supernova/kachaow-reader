import 'package:flutter/foundation.dart';

import '../../data/db/app_database.dart';
import '../../data/repositories/stats_repository.dart';
import '../../models/reading_stats.dart';
import '../library/library_screen.dart' show continueReadingBook;

/// What the home-screen widgets show, written by the app as JSON into the
/// space it shares with them (the App Group on iOS, the widget's own
/// preferences on Android).
///
/// The widgets never run Dart, and they must turn over at midnight with
/// the app closed. So rather than one "today", the snapshot carries a
/// short run of [days]: today as the app saw it, then the days after it
/// as they'll look if nothing more is read. The native side shows the
/// latest entry whose day has begun (the last one for any day after it):
///
///  * today: the minutes read so far and the current streak;
///  * tomorrow: an empty ring, and the streak only if today already
///    counts toward it (otherwise it ends at midnight);
///  * the day after: an empty ring and no streak.
///
/// Built here, in pure Dart, so the rules live in one tested place and
/// the Swift and Kotlin renderers stay dumb.
@immutable
class HomeWidgetSnapshot {
  const HomeWidgetSnapshot({
    required this.goalMinutes,
    required this.days,
    required this.book,
    required this.labels,
  });

  /// Bumped when the JSON shape changes incompatibly.
  static const int version = 1;

  final int goalMinutes;

  /// Oldest first; always three entries (today, tomorrow, the day after).
  final List<HomeWidgetDay> days;

  /// The book "Continue" opens; null before any book has been opened.
  final HomeWidgetBook? book;

  /// Interface text in the app's language (the widgets can't load the
  /// app's translations).
  final HomeWidgetLabels labels;

  /// Builds the snapshot from the reading log and the library, as of
  /// [now] (local time).
  ///
  /// [coverPathOf] resolves a book's stored cover to a file the native
  /// side can thumbnail (none in tests, or for generated covers).
  factory HomeWidgetSnapshot.build({
    required List<DayTotal> totals,
    required int goalMinutes,
    required List<Book> books,
    required DateTime now,
    required HomeWidgetLabels labels,
    String? Function(Book book)? coverPathOf,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final stats = ReadingStats.fromDayTotals(totals, now: now);
    final todaySeconds =
        totals
            .where((t) => t.dayKey == StatsRepository.dayKeyOf(today))
            .firstOrNull
            ?.seconds ??
        0;
    final todayCounts = todaySeconds >= ReadingStats.streakThresholdSeconds;

    // Calendar days, not 24-hour steps: a DST change must not land
    // "tomorrow" on 23:00 today.
    DateTime dayAfter(int n) => DateTime(today.year, today.month, today.day + n);

    final current = continueReadingBook(books);
    return HomeWidgetSnapshot(
      goalMinutes: goalMinutes,
      days: [
        HomeWidgetDay(
          day: today,
          minutes: stats.minutesToday,
          streak: stats.currentStreak,
        ),
        HomeWidgetDay(
          day: dayAfter(1),
          minutes: 0,
          streak: todayCounts ? stats.currentStreak : 0,
        ),
        HomeWidgetDay(day: dayAfter(2), minutes: 0, streak: 0),
      ],
      book: current == null
          ? null
          : HomeWidgetBook(
              id: current.id,
              title: current.title,
              author: current.author,
              progress: current.tokenCount < 2
                  ? 0
                  : (current.currentToken / (current.tokenCount - 1)).clamp(
                      0.0,
                      1.0,
                    ),
              coverPath: coverPathOf?.call(current),
            ),
      labels: labels,
    );
  }

  Map<String, Object?> toJson() => {
    'v': version,
    'goalMinutes': goalMinutes,
    'days': [for (final d in days) d.toJson(labels)],
    'book': book?.toJson(),
    'labels': labels.toJson(),
  };
}

/// One day as the widgets show it.
@immutable
class HomeWidgetDay {
  const HomeWidgetDay({
    required this.day,
    required this.minutes,
    required this.streak,
  });

  /// Local midnight starting the day.
  final DateTime day;
  final int minutes;
  final int streak;

  /// `yyyy-MM-dd`: compared as a calendar date on the native side, so it
  /// stays right whatever the clock does.
  String get dayKey =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toJson(HomeWidgetLabels labels) => {
    'day': dayKey,
    'minutes': minutes,
    'streak': streak,
    'streakLabel': labels.streakLabel(streak),
  };
}

@immutable
class HomeWidgetBook {
  const HomeWidgetBook({
    required this.id,
    required this.title,
    required this.author,
    required this.progress,
    this.coverPath,
  });

  final String id;
  final String title;
  final String author;

  /// 0..1 through the book.
  final double progress;

  /// Absolute path of the cover image, if it has a real one.
  final String? coverPath;

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'author': author,
    // Whole percent: finer steps would only churn widget reloads.
    'progress': (progress * 100).floor() / 100,
    'coverPath': coverPath,
  };
}

/// The widgets' interface text, already translated.
@immutable
class HomeWidgetLabels {
  const HomeWidgetLabels({
    required this.continueLabel,
    required this.emptyTitle,
    required this.emptyBody,
    required this.openLibrary,
    required this.minuteUnit,
    required this.goalMet,
    required this.noStreak,
    required this.streakDays,
  });

  final String continueLabel;

  /// Shown instead of a book before one has been opened.
  final String emptyTitle;
  final String emptyBody;
  final String openLibrary;

  /// Short minutes unit ("min", "dk").
  final String minuteUnit;
  final String goalMet;

  /// The streak line at zero.
  final String noStreak;

  /// The streak line for a streak of n days.
  final String Function(int days) streakDays;

  String streakLabel(int days) => days > 0 ? streakDays(days) : noStreak;

  Map<String, Object?> toJson() => {
    'continue': continueLabel,
    'emptyTitle': emptyTitle,
    'emptyBody': emptyBody,
    'openLibrary': openLibrary,
    'minuteUnit': minuteUnit,
    'goalMet': goalMet,
  };
}
