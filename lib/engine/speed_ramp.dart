import 'dart:math' as math;

/// A resume speed ramp: after the reader unpauses, playback rewinds a few
/// words and eases back up to the target WPM over [rampSeconds] so the
/// visual cortex isn't slammed with full-speed delivery cold.
class SpeedRamp {
  SpeedRamp({required this.targetWpm, required this.rampSeconds})
    : startWpm = math.max(100.0, 0.5 * targetWpm);

  final double targetWpm;
  final double rampSeconds;
  final double startWpm;

  /// Effective WPM [elapsedSeconds] into the ramp. Uses an ease-in (quad)
  /// curve: slow start, accelerating toward target.
  double wpmAt(double elapsedSeconds) {
    if (rampSeconds <= 0) return targetWpm;
    final frac = (elapsedSeconds / rampSeconds).clamp(0.0, 1.0);
    final eased = frac * frac;
    return startWpm + (targetWpm - startWpm) * eased;
  }

  bool isComplete(double elapsedSeconds) => elapsedSeconds >= rampSeconds;
}
