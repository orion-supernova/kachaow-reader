import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/notifications.dart';
import '../../data/repositories/stats_repository.dart';
import '../../providers.dart';
import 'celebration.dart';

/// The goals feature's clock; tests override it to cross midnight.
final goalClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Everything celebrated so far (oldest first), live: recording a new
/// celebration updates every listener (the Stats history card).
class CelebrationsNotifier extends Notifier<List<Celebration>> {
  late CelebrationLedger _ledger;
  late GoalDetector _detector;

  @override
  List<Celebration> build() {
    _ledger = CelebrationLedger(ref.watch(sharedPrefsProvider));
    _detector = GoalDetector(_ledger, now: ref.watch(goalClockProvider));
    return _ledger.load();
  }

  /// New goal / streak celebrations earned by [totals] (see
  /// [GoalDetector.check]); recorded before they're returned.
  List<Celebration> check({
    required List<DayTotal> totals,
    required int goalMinutes,
    String? bookId,
    String? bookTitle,
  }) {
    final earned = _detector.check(
      totals: totals,
      goalMinutes: goalMinutes,
      bookId: bookId,
      bookTitle: bookTitle,
    );
    if (earned.isNotEmpty) state = _ledger.load();
    return earned;
  }

  Celebration? bookFinished({
    required String bookId,
    required String bookTitle,
    required List<DayTotal> totals,
    required int goalMinutes,
  }) {
    final c = _detector.bookFinished(
      bookId: bookId,
      bookTitle: bookTitle,
      totals: totals,
      goalMinutes: goalMinutes,
    );
    if (c != null) state = _ledger.load();
    return c;
  }

  Celebration? byKey(String key) {
    for (final c in state.reversed) {
      if (c.key == key) return c;
    }
    return null;
  }
}

final celebrationsProvider =
    NotifierProvider<CelebrationsNotifier, List<Celebration>>(
      CelebrationsNotifier.new,
    );

/// Smallest and largest daily goal the picker offers, in minutes.
const kMinDailyGoal = 5;
const kMaxDailyGoal = 240;

/// Saves a new daily goal. Setting a goal is the moment a reminder makes
/// sense, so this is where the notification permission is first asked
/// (once — [AppNotifications.requestPermission] never nags).
void saveDailyGoal(WidgetRef ref, int minutes) {
  final m = minutes.clamp(kMinDailyGoal, kMaxDailyGoal);
  ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(dailyGoalMinutes: m));
  unawaited(AppNotifications.instance.requestPermission());
}
