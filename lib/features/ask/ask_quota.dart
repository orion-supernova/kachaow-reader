import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'ask_tier.dart';

/// Questions a free reader may ask each day.
const int kFreeAsksPerDay = 5;

/// The free daily allowance, counted on the device: one counter for the
/// local calendar day, which starts again at midnight. Pro and Ultra are
/// not limited here (the cloud meters Ultra itself).
class AskQuota {
  AskQuota(
    this._prefs, {
    DateTime Function()? now,
    this.limit = kFreeAsksPerDay,
  }) : _now = now ?? DateTime.now;

  static const _key = 'ask.quota';

  final SharedPreferences? _prefs;
  final DateTime Function() _now;
  final int limit;

  String _today() {
    final d = _now();
    return '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  /// Questions asked today (any tier).
  int get usedToday {
    final raw = _prefs?.getString(_key);
    if (raw == null) return 0;
    final cut = raw.lastIndexOf(':');
    if (cut < 0 || raw.substring(0, cut) != _today()) return 0;
    return int.tryParse(raw.substring(cut + 1)) ?? 0;
  }

  /// Questions left today; null when [tier] has no daily limit.
  int? remaining(AskTier tier) =>
      tier.unlimited ? null : math.max(0, limit - usedToday);

  bool canAsk(AskTier tier) => tier.unlimited || usedToday < limit;

  /// Counts one answered question.
  Future<void> record() async {
    await _prefs?.setString(_key, '${_today()}:${usedToday + 1}');
  }
}
