import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../engine/rsvp_controller.dart';

/// Sleep-timer choices for audio mode. Minute presets count down in real
/// time; [endOfChapter] arms a watch on the pace cursor and fires when it
/// crosses the next chapter heading.
enum SleepPreset { off, m5, m15, m30, m60, endOfChapter }

/// Owns the countdown for audio mode's sleep timer. The host creates one per
/// reader session, listens to [remaining]/[preset] for the chip UI, and gets
/// [onFire] when the timer elapses (it should pause playback).
class SleepTimerController {
  SleepTimerController({required this.controller, required this.onFire});

  final RsvpController controller;
  final VoidCallback onFire;

  /// Time left on a minute preset; null when off or when the end-of-chapter
  /// watch is armed (that one has no clock — see [preset]).
  final ValueNotifier<Duration?> remaining = ValueNotifier<Duration?>(null);
  final ValueNotifier<SleepPreset> preset =
      ValueNotifier<SleepPreset>(SleepPreset.off);

  Timer? _ticker;
  int? _chapterBoundary;
  bool _watchingChapter = false;

  bool get isArmed => preset.value != SleepPreset.off;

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
    remaining.value = durationOf(p);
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
