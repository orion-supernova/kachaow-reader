import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../reader/sleep_timer.dart';
import 'listen_media_bridge.dart';
import 'listening_speed.dart';

/// A chapter as the Listen surfaces see it: a title and a token range.
@immutable
class ListenChapter {
  const ListenChapter({
    required this.title,
    required this.startToken,
    required this.endToken,
  });

  final String title;
  final int startToken;

  /// Exclusive.
  final int endToken;
}

/// Pre-localized strings for the lock-screen surfaces.
@immutable
class ListenStrings {
  const ListenStrings({
    required this.chapterOf,
    required this.speed,
    required this.sleepIn,
    required this.sleepAtChapterEnd,
    required this.sleepOff,
    required this.labels,
  });

  factory ListenStrings.of(AppLocalizations l10n) => ListenStrings(
    chapterOf: l10n.au4ChapterOf,
    speed: (v) => formatListenSpeed(v, l10n.localeName),
    sleepIn: l10n.au4SleepIn,
    sleepAtChapterEnd: l10n.au4SleepAtChapterEnd,
    sleepOff: l10n.au4SleepOff,
    labels: ListenLabels(
      play: l10n.au4Play,
      pause: l10n.au4Pause,
      skipBack: l10n.au4SkipBack,
      skipForward: l10n.au4SkipForward,
      sleepMinus: l10n.au4SleepMinus,
      sleepPlus: l10n.au4SleepPlus,
      speed: l10n.au4Speed,
      close: l10n.au4Close,
      channelName: l10n.au4ChannelName,
      sleepTimer: l10n.au4SleepTimer,
    ),
  );

  /// Fallback for tests and pre-localization starts.
  static final ListenStrings english = ListenStrings(
    chapterOf: (c, t) => 'Chapter $c of $t',
    speed: (v) => formatListenSpeed(v, 'en'),
    sleepIn: (m) => 'Sleep in $m min',
    sleepAtChapterEnd: 'Sleeps at chapter end',
    sleepOff: 'No sleep timer',
    labels: const ListenLabels(
      play: 'Play',
      pause: 'Pause',
      skipBack: 'Back 15 seconds',
      skipForward: 'Forward 15 seconds',
      sleepMinus: 'Sleep timer minus 5 minutes',
      sleepPlus: 'Sleep timer plus 5 minutes',
      speed: 'Change speed',
      close: 'Close',
      channelName: 'Listening',
      sleepTimer: 'Sleep timer',
    ),
  );

  final String Function(int current, int total) chapterOf;

  /// The listening speed as shown ("1.25×").
  final String Function(double speed) speed;
  final String Function(int minutes) sleepIn;
  final String sleepAtChapterEnd;
  final String sleepOff;
  final ListenLabels labels;
}

/// Glue between a reader in Listen (audio) mode and the lock-screen
/// surfaces: publishes [ListenSnapshot]s to the [ListenMediaBridge] (the
/// Android media notification; iOS uses the system Now Playing card, fed
/// through [onPublished]) and turns their commands into controller /
/// sleep-timer / speed changes.
///
/// It owns no playback state of its own: the [RsvpController] is the
/// source of truth for position and play/pause, the [SleepTimerController]
/// for the sleep timer and the listening-speed store for the speed.
/// Narration reacts to those as usual (the narrator re-speaks after a seek
/// and retimes after a speed change), so a command from the lock screen
/// behaves exactly like the in-app button.
///
/// The speed here is Listen's own ([ListeningSpeeds]), a multiplier of the
/// voice's natural pace — never the reader's speed-reading WPM.
class ListenSession {
  ListenSession({
    required this.controller,
    required this.sleepTimer,
    required this.bridge,
    required this.bookId,
    required this.title,
    required this.author,
    required this.coverPath,
    required this.chapters,
    required this.listenWpm,
    required this.speed,
    required this.setSpeed,
    required this.speedProfile,
    required this.richControls,
    required this.strings,
    Stream<String>? remoteCommands,
    this.onPublished,
    this.progressInterval = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now {
    sleepTimer.chapterRemainingEstimate = chapterRemaining;
    _commandSub = bridge.commands.listen(handle);
    // iOS Now Playing's skip arrows arrive on the TTS channel.
    _remoteSub = remoteCommands?.listen((command) {
      if (!_active) return;
      switch (command) {
        case 'skipForward':
          handle(ListenCommand.skipForward);
        case 'skipBackward':
          handle(ListenCommand.skipBackward);
      }
    });
  }

  final RsvpController controller;
  final SleepTimerController sleepTimer;
  final ListenMediaBridge bridge;
  final String bookId;
  final String title;
  final String author;
  final String? coverPath;

  /// In reading order; may be empty (a book without headings).
  final List<ListenChapter> chapters;

  /// The pace heard right now, in words a minute (speed × the voice's
  /// natural pace): time estimates and the 15 s skips.
  final int Function() listenWpm;

  /// The listening speed (1.0 = the voice's natural pace) and its setter.
  final double Function() speed;
  final void Function(double speed) setSpeed;

  /// The current voice's speed range (the lock-screen steps stay in it).
  final ListenSpeedProfile Function() speedProfile;

  /// [ProFeature.liveActivity] gate, read live.
  final bool Function() richControls;
  final ListenStrings Function() strings;

  /// Called with every snapshot pushed to the surfaces.
  final void Function(ListenSnapshot snapshot)? onPublished;

  /// Minimum spacing of progress-only pushes (state changes go at once).
  final Duration progressInterval;
  final DateTime Function() _now;

  /// Skip distance of the 15 s buttons.
  static const Duration skipInterval = Duration(seconds: 15);

  /// The lock-screen speed buttons' step.
  static const double speedStep = 0.1;

  StreamSubscription<ListenCommand>? _commandSub;
  StreamSubscription<String>? _remoteSub;
  bool _active = false;
  bool _pausedByInterruption = false;

  ListenSnapshot? _lastSent;
  DateTime? _lastSentAt;
  Timer? _trailing;

  bool get isActive => _active;

  /// The last snapshot pushed (tests, debugging).
  ListenSnapshot? get lastSnapshot => _lastSent;

  /// Enter Listen mode: start the surfaces and follow state.
  void activate() {
    if (_active) return;
    _active = true;
    controller.addListener(_onStateChanged);
    controller.currentIndex.addListener(_onProgress);
    sleepTimer.changes.addListener(_onStateChanged);
    final snap = snapshot();
    _lastSent = snap;
    _lastSentAt = _now();
    unawaited(bridge.start(snap, strings().labels));
    onPublished?.call(snap);
  }

  /// Leave Listen mode: end the surfaces.
  void deactivate() {
    if (!_active) return;
    _active = false;
    _trailing?.cancel();
    _trailing = null;
    controller.removeListener(_onStateChanged);
    controller.currentIndex.removeListener(_onProgress);
    sleepTimer.changes.removeListener(_onStateChanged);
    _lastSent = null;
    unawaited(bridge.stop());
  }

  /// Pushes immediately (e.g. after a Pro status change).
  void refresh() {
    if (_active) _push();
  }

  void dispose() {
    deactivate();
    if (sleepTimer.chapterRemainingEstimate == chapterRemaining) {
      sleepTimer.chapterRemainingEstimate = null;
    }
    _commandSub?.cancel();
    _remoteSub?.cancel();
    bridge.dispose();
  }

  // ---- State → surfaces -------------------------------------------------

  int? _chapterIndexAt(int token) {
    if (chapters.isEmpty) return null;
    for (var i = chapters.length - 1; i >= 0; i--) {
      if (token >= chapters[i].startToken) return i;
    }
    return 0;
  }

  Duration _listeningTime(int tokens) {
    final w = listenWpm();
    final perMinute = w <= 0 ? 175 : w;
    return Duration(milliseconds: (tokens / perMinute * 60000).round());
  }

  /// Estimated listening time left in the current chapter (to the book's
  /// end when there are no chapters).
  Duration chapterRemaining() {
    final i = controller.index;
    final c = _chapterIndexAt(i);
    final end = c == null ? controller.length : chapters[c].endToken;
    return _listeningTime((end - i).clamp(0, controller.length));
  }

  ListenSnapshot snapshot() {
    final s = strings();
    final index = controller.index;
    final length = controller.length;
    final c = _chapterIndexAt(index);
    final chapter = c == null ? null : chapters[c];
    final chapterStart = chapter?.startToken ?? 0;
    final chapterEnd = chapter?.endToken ?? length;
    final chapterSpan = (chapterEnd - chapterStart).clamp(1, 1 << 30);
    final w = listenWpm();
    final v = speed();
    final mode = sleepTimer.mode;
    final chapterLeft = chapterRemaining();
    final Duration? sleepLeft = switch (mode) {
      SleepMode.off => null,
      SleepMode.countdown => sleepTimer.remaining.value,
      SleepMode.endOfChapter => chapterLeft,
    };
    final sleepLabel = switch (mode) {
      SleepMode.off => s.sleepOff,
      SleepMode.countdown => s.sleepIn(
        ((sleepLeft ?? Duration.zero).inSeconds / 60).ceil(),
      ),
      SleepMode.endOfChapter => s.sleepAtChapterEnd,
    };
    return ListenSnapshot(
      bookId: bookId,
      title: title,
      author: author,
      coverPath: coverPath,
      chapterTitle: chapter?.title ?? '',
      chapterLabel: c == null ? '' : s.chapterOf(c + 1, chapters.length),
      bookProgress: length < 2 ? 0 : index / (length - 1),
      chapterProgress: ((index - chapterStart) / chapterSpan).clamp(0.0, 1.0),
      chapterRemaining: chapterLeft,
      elapsed: _listeningTime(index),
      duration: _listeningTime(length),
      isPlaying: controller.isPlaying,
      wpm: w,
      speed: v,
      speedLabel: s.speed(v),
      sleepMode: mode.name,
      sleepRemaining: sleepLeft,
      sleepLabel: sleepLabel,
      richControls: richControls(),
      capturedAt: _now(),
    );
  }

  /// Whether [next] differs from [prev] in anything but steady progress —
  /// those changes are pushed at once; progress alone is throttled.
  static bool _isStateChange(ListenSnapshot prev, ListenSnapshot next) {
    if (prev.isPlaying != next.isPlaying ||
        prev.wpm != next.wpm ||
        prev.speed != next.speed ||
        prev.sleepMode != next.sleepMode ||
        prev.sleepLabel != next.sleepLabel ||
        prev.chapterTitle != next.chapterTitle ||
        prev.chapterLabel != next.chapterLabel ||
        prev.richControls != next.richControls) {
      return true;
    }
    // A countdown edited (+/-) moves its end by minutes; plain ticking
    // keeps the end put (within a couple of seconds of drift).
    final a = prev.sleepEndsAt;
    final b = next.sleepEndsAt;
    if ((a == null) != (b == null)) return true;
    if (a != null && b != null && a.difference(b).abs().inSeconds > 2) {
      return true;
    }
    return false;
  }

  void _onStateChanged() {
    if (!_active) return;
    final next = snapshot();
    final prev = _lastSent;
    if (prev == null || _isStateChange(prev, next)) {
      _push(next);
    } else {
      _scheduleProgress();
    }
  }

  void _onProgress() {
    if (!_active) return;
    final next = snapshot();
    final prev = _lastSent;
    if (prev == null || _isStateChange(prev, next)) {
      _push(next);
      return;
    }
    _scheduleProgress();
  }

  void _scheduleProgress() {
    final lastAt = _lastSentAt;
    final now = _now();
    if (lastAt == null || now.difference(lastAt) >= progressInterval) {
      _push();
      return;
    }
    _trailing ??= Timer(progressInterval - now.difference(lastAt), () {
      _trailing = null;
      if (_active) _push();
    });
  }

  void _push([ListenSnapshot? snap]) {
    final s = snap ?? snapshot();
    _trailing?.cancel();
    _trailing = null;
    _lastSent = s;
    _lastSentAt = _now();
    unawaited(bridge.update(s));
    onPublished?.call(s);
  }

  // ---- Surfaces → state -------------------------------------------------

  /// Applies a lock-screen / notification command.
  void handle(ListenCommand command) {
    if (!_active) return;
    switch (command) {
      case ListenCommand.play:
        controller.play();
      case ListenCommand.pause:
      case ListenCommand.stop:
        controller.pause();
      case ListenCommand.toggle:
        controller.toggle();
      case ListenCommand.skipForward:
        skipBy(skipInterval);
      case ListenCommand.skipBackward:
        skipBy(-skipInterval);
      case ListenCommand.nextSentence:
        controller.skipSentence();
      case ListenCommand.previousSentence:
        controller.rewindSentence();
      case ListenCommand.speedUp:
        _setSpeed(speed() + speedStep);
      case ListenCommand.speedDown:
        _setSpeed(speed() - speedStep);
      case ListenCommand.cycleSpeed:
        _setSpeed(nextListenSpeedPreset(speed(), speedProfile()));
      case ListenCommand.sleepPlus:
        if (richControls()) {
          sleepTimer.adjust(
            SleepTimerController.adjustStep,
            chapterRemaining: chapterRemaining(),
          );
        }
      case ListenCommand.sleepMinus:
        if (richControls()) {
          sleepTimer.adjust(
            -SleepTimerController.adjustStep,
            chapterRemaining: chapterRemaining(),
          );
        }
      case ListenCommand.sleepOff:
        sleepTimer.cancel();
      case ListenCommand.sleepEndOfChapter:
        if (richControls()) sleepTimer.start(SleepPreset.endOfChapter);
      case ListenCommand.interruptionBegan:
        if (controller.isPlaying) {
          _pausedByInterruption = true;
          controller.pause();
        }
      case ListenCommand.interruptionEnded:
        if (_pausedByInterruption) {
          _pausedByInterruption = false;
          controller.play();
        }
    }
    if (command != ListenCommand.interruptionBegan &&
        command != ListenCommand.interruptionEnded) {
      _pausedByInterruption = false;
    }
    // Always confirm to the surface: a pause of an already-paused
    // controller notifies nobody, and the button must not stay stale.
    _push();
  }

  void _setSpeed(double value) => setSpeed(speedProfile().clamp(value));

  /// Moves the cursor by [delta] of listening time at the current pace,
  /// landing on a sentence start so narration resumes cleanly. Backward
  /// always lands before the current word; forward always after it.
  void skipBy(Duration delta) {
    final tokens = controller.tokens;
    if (tokens.isEmpty) return;
    final index = controller.index;
    final words = (listenWpm() * delta.inMilliseconds.abs() / 60000)
        .round()
        .clamp(1, tokens.length);
    if (delta.isNegative) {
      var target = (index - words).clamp(0, tokens.length - 1);
      target -= tokens[target].indexInSentence;
      if (target >= index && index > 0) {
        target = index - 1 - tokens[index - 1].indexInSentence;
      }
      controller.seekTo(target.clamp(0, tokens.length - 1));
    } else {
      var target = (index + words).clamp(0, tokens.length - 1);
      final snapped = target - tokens[target].indexInSentence;
      if (snapped > index) {
        target = snapped;
      } else {
        // Within the same sentence: go to the next sentence start.
        final t = tokens[index];
        target = index + (t.sentenceLength - t.indexInSentence);
      }
      controller.seekTo(target.clamp(0, tokens.length - 1));
    }
  }
}
