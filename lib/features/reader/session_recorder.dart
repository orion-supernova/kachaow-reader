import 'dart:async';

import '../../data/repositories/stats_repository.dart';

/// Accumulates actual reading time and words for one open book and flushes
/// them to [StatsRepository] as a reading session.
///
/// Time accrues while the engine is playing ([onPlayingChanged]) or, in
/// Normal (self-paced) mode, for up to two minutes after each interaction
/// ([touch]) — a page left open on a table shouldn't farm the streak.
/// A periodic flush bounds what a hard kill can lose to ~30 seconds.
///
/// A new session row starts after a >5-minute idle gap or on a new
/// calendar day, so daily attribution stays clean. The clock is
/// injectable for tests.
class SessionRecorder {
  SessionRecorder({
    required StatsRepository stats,
    required this.bookId,
    DateTime Function()? now,
  }) : _stats = stats,
       _now = now ?? DateTime.now;

  final String bookId;
  final StatsRepository _stats;
  final DateTime Function() _now;

  static const flushEvery = Duration(seconds: 30);
  static const idleGap = Duration(minutes: 5);
  static const normalModeIdle = Duration(minutes: 2);

  _SessionSlot? _slot;
  DateTime? _activeSince;
  DateTime? _lastActiveAt;

  Timer? _flushTimer;
  Timer? _normalIdleTimer;
  bool _disposed = false;

  /// All DB writes chain here so a flush can never overtake the insert
  /// that creates its row.
  Future<void> _writes = Future.value();

  void onPlayingChanged(bool playing) {
    if (playing) {
      _normalIdleTimer?.cancel();
      _begin();
    } else {
      _end();
    }
  }

  /// One engine advance while playing = one word read.
  void onWordAdvanced() {
    if (_activeSince != null) _slot?.words++;
  }

  /// Normal-mode interaction (tap, scroll): keeps the clock running for
  /// [normalModeIdle] longer. Word counts stay untouched — self-paced
  /// reading speed is unknown.
  void touch() {
    if (_disposed) return;
    _begin();
    _normalIdleTimer?.cancel();
    _normalIdleTimer = Timer(normalModeIdle, _end);
  }

  void _begin() {
    if (_disposed || _activeSince != null) return;
    final now = _now();

    final slot = _slot;
    final gapExceeded =
        _lastActiveAt != null && now.difference(_lastActiveAt!) > idleGap;
    final dayRolled =
        slot != null &&
        StatsRepository.dayKeyOf(now) !=
            StatsRepository.dayKeyOf(slot.startedAt);
    if (slot == null || gapExceeded || dayRolled) {
      _slot = _SessionSlot(startedAt: now);
    }

    _activeSince = now;
    _flushTimer ??= Timer.periodic(flushEvery, (_) => flush());
  }

  void _end() {
    if (_activeSince == null) return;
    _harvest();
    _activeSince = null;
    _lastActiveAt = _now();
    _flushTimer?.cancel();
    _flushTimer = null;
    _commit();
  }

  /// Moves wall-clock elapsed into the slot; keeps accruing if active.
  ///
  /// Reading that runs on past midnight is split there: the old day keeps
  /// what was read before it (its row is committed as final), and the rest
  /// opens a fresh row on the new day — so today's goal and streak see
  /// time read after midnight even without a pause.
  void _harvest() {
    final since = _activeSince;
    final slot = _slot;
    if (since == null || slot == null) return;
    final now = _now();
    if (StatsRepository.dayKeyOf(now) !=
        StatsRepository.dayKeyOf(slot.startedAt)) {
      final midnight = DateTime(now.year, now.month, now.day);
      final splitAt = since.isBefore(midnight) ? midnight : since;
      slot.millis += splitAt.difference(since).inMilliseconds;
      _commit();
      final fresh = _SessionSlot(startedAt: midnight);
      fresh.millis += now.difference(splitAt).inMilliseconds;
      _slot = fresh;
      _activeSince = now;
      return;
    }
    slot.millis += now.difference(since).inMilliseconds;
    _activeSince = now;
  }

  /// Persists the current slot's cumulative totals. Safe to call any time.
  Future<void> flush() {
    _harvest();
    _commit();
    return _writes;
  }

  void _commit() {
    final slot = _slot;
    if (slot == null) return;
    final seconds = slot.millis ~/ 1000;
    if (seconds <= 0 && slot.words <= 0) return;
    final words = slot.words;
    _writes = _writes.then((_) async {
      slot.id ??= await _stats.startSession(
        bookId: bookId,
        startedAt: slot.startedAt,
      );
      await _stats.updateSession(slot.id!, seconds: seconds, words: words);
    });
  }

  Future<void> dispose() {
    if (_disposed) return _writes;
    _end();
    _disposed = true;
    _normalIdleTimer?.cancel();
    return _writes;
  }
}

/// One reading_sessions row in flight. The recorder swaps slots when a new
/// session should start; in-flight writes keep their own slot so a swap
/// can't cross-wire ids.
class _SessionSlot {
  _SessionSlot({required this.startedAt});

  final DateTime startedAt;
  int? id;
  int millis = 0;
  int words = 0;
}
