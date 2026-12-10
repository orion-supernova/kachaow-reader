import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../engine/rsvp_controller.dart';

/// Sleep-timer choices for audio mode. Minute presets count down in real
/// time; [endOfChapter] arms a watch on the pace cursor and fires when it
/// crosses the next chapter heading.
enum SleepPreset { off, m5, m15, m30, m60, endOfChapter }

/// What the sleep timer is doing, for surfaces that only need the kind
/// (the Live Activity, the media notification).
enum SleepMode { off, countdown, endOfChapter }

/// Owns the countdown for audio mode's sleep timer. The host creates one per
/// reader session, listens to [remaining]/[preset] for the chip UI, and gets
/// [onFire] when the timer elapses (it should pause playback).
///
/// This is the ONE sleep-timer state: the in-app chip and sheet, the iOS
/// Live Activity and the Android media notification all read it (via
/// [changes]) and edit it ([start], [adjust], [cancel]) — the lock-screen
/// +/− buttons land here through the Listen session.
class SleepTimerController {
  SleepTimerController({required this.controller, required this.onFire});

  final RsvpController controller;
  final VoidCallback onFire;

  /// Time left on a minute preset; null when off or when the end-of-chapter
  /// watch is armed (that one has no clock — see [preset]).
  final ValueNotifier<Duration?> remaining = ValueNotifier<Duration?>(null);
  final ValueNotifier<SleepPreset> preset = ValueNotifier<SleepPreset>(
    SleepPreset.off,
  );

  Timer? _ticker;
  int? _chapterBoundary;
  bool _watchingChapter = false;

  bool get isArmed => preset.value != SleepPreset.off;

  /// Estimates the listening time left in the chapter (set by the Listen
  /// session, which knows the pace); lets [adjust] turn "end of chapter"
  /// into a countdown from the right place.
  Duration Function()? chapterRemainingEstimate;

  /// The +/− step of the lock-screen and sheet fine-tune buttons.
  static const Duration adjustStep = Duration(minutes: 5);

  /// Longest countdown [adjust] will build.
  static const Duration maxCountdown = Duration(hours: 4);

  /// Fires on any change of [preset] or [remaining].
  Listenable get changes => Listenable.merge([preset, remaining]);

  SleepMode get mode => switch (preset.value) {
    SleepPreset.off => SleepMode.off,
    SleepPreset.endOfChapter => SleepMode.endOfChapter,
    _ => SleepMode.countdown,
  };

  /// When a countdown will fire (wall clock), or null when not counting.
  DateTime? endsAt({DateTime? now}) {
    final left = remaining.value;
    if (left == null) return null;
    return (now ?? DateTime.now()).add(left);
  }

  static Duration? durationOf(SleepPreset p) => switch (p) {
    SleepPreset.m5 => const Duration(minutes: 5),
    SleepPreset.m15 => const Duration(minutes: 15),
    SleepPreset.m30 => const Duration(minutes: 30),
    SleepPreset.m60 => const Duration(minutes: 60),
    SleepPreset.off || SleepPreset.endOfChapter => null,
  };

  void start(SleepPreset p) {
    cancel();
    if (p == SleepPreset.off) return;
    preset.value = p;
    if (p == SleepPreset.endOfChapter) {
      _armChapterWatch();
      return;
    }
    _startCountdown(durationOf(p)!);
  }

  /// Nudges the timer by [delta] (± [adjustStep] from the lock screen):
  ///  * off → a countdown of [delta] (if positive);
  ///  * countdown → its remaining time ± [delta]; at or below zero it
  ///    switches off;
  ///  * end of chapter → a countdown from the chapter's time left
  ///    ([chapterRemaining], rounded up to the minute) ± [delta].
  /// The chip's [preset] follows the nearest minute preset so the sheet's
  /// check mark stays meaningful.
  void adjust(Duration delta, {Duration? chapterRemaining}) {
    final Duration base = switch (mode) {
      SleepMode.off => Duration.zero,
      SleepMode.countdown => remaining.value ?? Duration.zero,
      SleepMode.endOfChapter => _roundUpToMinute(
        chapterRemaining ?? chapterRemainingEstimate?.call() ?? Duration.zero,
      ),
    };
    var next = base + delta;
    if (next <= Duration.zero) {
      cancel();
      return;
    }
    if (next > maxCountdown) next = maxCountdown;
    final keepTicker = mode == SleepMode.countdown && _ticker != null;
    if (!keepTicker) {
      cancel();
      _startCountdown(next);
    } else {
      remaining.value = next;
    }
    preset.value = _nearestMinutePreset(next);
  }

  static Duration _roundUpToMinute(Duration d) {
    final mins = (d.inSeconds / 60).ceil();
    return Duration(minutes: mins);
  }

  static SleepPreset _nearestMinutePreset(Duration d) {
    const presets = [
      SleepPreset.m5,
      SleepPreset.m15,
      SleepPreset.m30,
      SleepPreset.m60,
    ];
    var best = presets.first;
    var bestDiff = 1 << 30;
    for (final p in presets) {
      final diff = (durationOf(p)!.inSeconds - d.inSeconds).abs();
      if (diff < bestDiff) {
        best = p;
        bestDiff = diff;
      }
    }
    return best;
  }

  void _startCountdown(Duration duration) {
    if (preset.value == SleepPreset.off) {
      preset.value = _nearestMinutePreset(duration);
    }
    remaining.value = duration;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final left = remaining.value;
      if (left == null) return;
      final next = left - const Duration(seconds: 1);
      if (next <= Duration.zero) {
        _fire();
      } else {
        remaining.value = next;
      }
    });
  }

  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    if (_watchingChapter) {
      controller.currentIndex.removeListener(_onAdvance);
      _watchingChapter = false;
    }
    _chapterBoundary = null;
    remaining.value = null;
    preset.value = SleepPreset.off;
  }

  /// First token index of the next chapter heading strictly after the current
  /// position, or null when the book has no further headings (then the timer
  /// simply runs to the end of the book).
  void _armChapterWatch() {
    final tokens = controller.tokens;
    int? boundary;
    for (var i = controller.index + 1; i < tokens.length; i++) {
      if (tokens[i].isHeading && !tokens[i - 1].isHeading) {
        boundary = i;
        break;
      }
    }
    _chapterBoundary = boundary ?? controller.length - 1;
    _watchingChapter = true;
    controller.currentIndex.addListener(_onAdvance);
  }

  void _onAdvance() {
    final boundary = _chapterBoundary;
    if (boundary != null && controller.index >= boundary) _fire();
  }

  void _fire() {
    cancel();
    onFire();
  }

  void dispose() {
    cancel();
    remaining.dispose();
    preset.dispose();
  }
}
