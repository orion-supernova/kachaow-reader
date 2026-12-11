import 'dart:async';

/// Notices the UI thread stalling: a periodic tick (and, wired up by
/// [installHangDetector], every frame) is a heartbeat; when the gap between
/// two beats exceeds [threshold] while the app is in the foreground, the
/// thread was busy for that long and [onHang] hears the gap.
///
/// Time comes from [clock], so tests drive it with a fake one.
class HangDetector {
  HangDetector({
    required this.onHang,
    DateTime Function()? clock,
    this.threshold = const Duration(seconds: 2),
    this.tick = const Duration(milliseconds: 500),
  }) : _clock = clock ?? DateTime.now;

  final void Function(Duration gap) onHang;
  final DateTime Function() _clock;
  final Duration threshold;
  final Duration tick;

  DateTime? _last;
  bool _foreground = false;
  Timer? _timer;

  bool get foreground => _foreground;

  /// In the foreground beats are measured and the tick runs; in the
  /// background (where the OS suspends the app) nothing is measured, and
  /// coming back starts a fresh gap.
  set foreground(bool value) {
    if (value == _foreground) return;
    _foreground = value;
    _last = value ? _clock() : null;
    _timer?.cancel();
    _timer = value ? Timer.periodic(tick, (_) => beat()) : null;
  }

  /// One heartbeat: a tick or a frame.
  void beat() {
    if (!_foreground) return;
    final now = _clock();
    final last = _last;
    _last = now;
    if (last == null) return;
    final gap = now.difference(last);
    if (gap > threshold) onHang(gap);
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _foreground = false;
  }
}
