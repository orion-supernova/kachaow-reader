import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Commands the lock screen / media notification send back
/// to the app. Wire names are the enum names.
enum ListenCommand {
  play,
  pause,
  toggle,
  skipForward,
  skipBackward,
  nextSentence,
  previousSentence,
  speedUp,
  speedDown,
  cycleSpeed,
  sleepPlus,
  sleepMinus,
  sleepOff,
  sleepEndOfChapter,

  /// Audio focus lost / headphones unplugged (Android): pause, remember.
  interruptionBegan,

  /// Audio focus regained: resume if [interruptionBegan] paused us.
  interruptionEnded,

  /// The notification's close action: pause.
  stop;

  static ListenCommand? parse(String? wire) {
    if (wire == null) return null;
    for (final c in values) {
      if (c.name == wire) return c;
    }
    return null;
  }
}

/// Everything the lock-screen surfaces show, as one immutable value. All
/// user-facing strings are pre-localized on the Dart side (the native
/// surfaces don't carry the app's ARB catalogs).
@immutable
class ListenSnapshot {
  const ListenSnapshot({
    required this.bookId,
    required this.title,
    required this.author,
    required this.coverPath,
    required this.chapterTitle,
    required this.chapterLabel,
    required this.bookProgress,
    required this.chapterProgress,
    required this.chapterRemaining,
    required this.elapsed,
    required this.duration,
    required this.isPlaying,
    required this.wpm,
    required this.speed,
    required this.speedLabel,
    required this.sleepMode,
    required this.sleepRemaining,
    required this.sleepLabel,
    required this.richControls,
    required this.capturedAt,
  });

  final String bookId;
  final String title;
  final String author;

  /// Absolute path of the cover image, if the book has one.
  final String? coverPath;

  /// The current chapter's heading (may be empty for front matter).
  final String chapterTitle;

  /// "Chapter 3 of 12" style caption.
  final String chapterLabel;

  /// 0…1 through the whole book / the current chapter.
  final double bookProgress;
  final double chapterProgress;

  /// Estimated listening time left in the chapter at the current pace.
  final Duration chapterRemaining;

  /// Estimated listening position / total for the book (Now Playing).
  final Duration elapsed;
  final Duration duration;

  final bool isPlaying;

  /// The pace heard, in words a minute (time estimates).
  final int wpm;

  /// Listening speed, 1.0 = the voice's natural pace.
  final double speed;
  final String speedLabel;

  /// 'off' | 'countdown' | 'endOfChapter'.
  final String sleepMode;

  /// Countdown left (countdown mode), or the chapter's time left (end of
  /// chapter mode); null when off.
  final Duration? sleepRemaining;

  /// Short caption for the sleep state ("Sleep in 12 min", "End of chapter").
  final String sleepLabel;

  /// Pro gate ([ProFeature.liveActivity]): the sleep-timer edit buttons of
  /// the Android media notification.
  final bool richControls;

  /// When this snapshot was taken (countdowns are anchored to it).
  final DateTime capturedAt;

  /// Wall-clock end of the sleep countdown / the chapter (for live
  /// countdown text that needs no per-second updates).
  DateTime? get sleepEndsAt => sleepRemaining == null || sleepMode == 'off'
      ? null
      : capturedAt.add(sleepRemaining!);
  DateTime get chapterEndsAt => capturedAt.add(chapterRemaining);

  Map<String, Object?> toMap() => {
    'bookId': bookId,
    'title': title,
    'author': author,
    'coverPath': coverPath,
    'chapterTitle': chapterTitle,
    'chapterLabel': chapterLabel,
    'bookProgress': bookProgress,
    'chapterProgress': chapterProgress,
    'chapterRemainingSec': chapterRemaining.inMilliseconds / 1000.0,
    'chapterEndsAtMs': chapterEndsAt.millisecondsSinceEpoch,
    'elapsedSec': elapsed.inMilliseconds / 1000.0,
    'durationSec': duration.inMilliseconds / 1000.0,
    'isPlaying': isPlaying,
    'wpm': wpm,
    'speed': speed,
    'speedLabel': speedLabel,
    'sleepMode': sleepMode,
    'sleepRemainingSec': sleepRemaining == null
        ? null
        : sleepRemaining!.inMilliseconds / 1000.0,
    'sleepEndsAtMs': sleepEndsAt?.millisecondsSinceEpoch,
    'sleepLabel': sleepLabel,
    'richControls': richControls,
  };
}

/// Localized labels the native surfaces need for their own buttons
/// (Android notification actions, accessibility labels on iOS).
@immutable
class ListenLabels {
  const ListenLabels({
    required this.play,
    required this.pause,
    required this.skipBack,
    required this.skipForward,
    required this.sleepMinus,
    required this.sleepPlus,
    required this.speed,
    required this.close,
    required this.channelName,
    required this.sleepTimer,
  });

  final String play;
  final String pause;
  final String skipBack;
  final String skipForward;
  final String sleepMinus;
  final String sleepPlus;
  final String speed;
  final String close;

  /// Android notification channel name ("Listening").
  final String channelName;
  final String sleepTimer;

  Map<String, String> toMap() => {
    'play': play,
    'pause': pause,
    'skipBack': skipBack,
    'skipForward': skipForward,
    'sleepMinus': sleepMinus,
    'sleepPlus': sleepPlus,
    'speed': speed,
    'close': close,
    'channelName': channelName,
    'sleepTimer': sleepTimer,
  };
}

/// The one lock-screen player a Listen session shows.
///
/// There is exactly one per platform, never two side by side:
///
///  * iOS — the system Now Playing card (`MPNowPlayingInfoCenter` and the
///    remote commands, set up by `TtsPlugin.swift`). It is what the lock
///    screen, Control Center, the Dynamic Island, AirPods, CarPlay and the
///    Watch all use, so it has to be there while audio plays. A Live
///    Activity on top of it was a second, weaker copy of the same player
///    (1.0.32 showed both), so Listen starts none.
///  * Android — our MediaSession and its MediaStyle notification
///    (`ListenPlaybackService.kt`). That notification IS the system media
///    player there (lock screen, shade, Bluetooth, Auto).
///  * Elsewhere — nothing.
enum ListenLockScreenSurface { systemNowPlaying, mediaSession, none }

/// The lock-screen player for [platform] (see [ListenLockScreenSurface]).
ListenLockScreenSurface listenLockScreenSurfaceFor(
  TargetPlatform platform, {
  bool isWeb = kIsWeb,
}) {
  if (isWeb) return ListenLockScreenSurface.none;
  return switch (platform) {
    TargetPlatform.iOS => ListenLockScreenSurface.systemNowPlaying,
    TargetPlatform.android => ListenLockScreenSurface.mediaSession,
    _ => ListenLockScreenSurface.none,
  };
}

/// The app side of the lock-screen player that needs the app's help: the
/// Android media session + foreground-service notification. (iOS's Now
/// Playing card is driven by the TTS channel.) One interface so the Listen
/// session is testable with a fake.
abstract class ListenMediaBridge {
  Stream<ListenCommand> get commands;

  /// Starts the surfaces for a Listen session.
  Future<void> start(ListenSnapshot snapshot, ListenLabels labels);

  /// Pushes fresh state (throttled by the caller).
  Future<void> update(ListenSnapshot snapshot);

  /// Ends the surfaces (leaving Listen mode, closing the book).
  Future<void> stop();

  void dispose();
}

/// MethodChannel implementation (`ka_chow_reader/media`): native
/// `ListenMediaPlugin.kt` on Android. On iOS the channel only exists to end
/// a Live Activity an older version left behind, so this bridge is silent
/// there (see [listenLockScreenSurfaceFor]).
///
/// The native side is one per app, but a reader screen makes one bridge per
/// open book (the docked mini-player keeps one book open under another).
/// So the bridges share one routing table: native commands go to the
/// bridge that started the surfaces last (the session the lock screen
/// shows), and only that bridge may update or stop them. An older book
/// closing can't tear down the newer book's notification, and opening a
/// book can't steal the commands of the one that is playing.
class MethodChannelListenMediaBridge implements ListenMediaBridge {
  MethodChannelListenMediaBridge({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel(channelName),
      _supported =
          supported ??
          (listenLockScreenSurfaceFor(defaultTargetPlatform) ==
              ListenLockScreenSurface.mediaSession) {
    if (_supported) {
      _live.add(this);
      _channel.setMethodCallHandler(_route);
    }
  }

  static const String channelName = 'ka_chow_reader/media';

  /// Bridges alive, and the one that owns the native surfaces.
  static final Set<MethodChannelListenMediaBridge> _live = {};
  static MethodChannelListenMediaBridge? _owner;

  /// The bridge commands currently go to (tests).
  @visibleForTesting
  static MethodChannelListenMediaBridge? get owner => _owner;

  final MethodChannel _channel;
  final bool _supported;
  final _commands = StreamController<ListenCommand>.broadcast();

  @override
  Stream<ListenCommand> get commands => _commands.stream;

  static Future<Object?> _route(MethodCall call) async {
    if (call.method != 'onCommand') return null;
    final args = call.arguments;
    final wire = args is Map ? args['command'] as String? : args as String?;
    final command = ListenCommand.parse(wire);
    if (command == null) return null;
    final target = _owner;
    if (target != null && !target._commands.isClosed) {
      target._commands.add(command);
    }
    return null;
  }

  Future<void> _invoke(String method, [Object? args]) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      // Platform without the native side (e.g. an older build): no-op.
    } catch (e) {
      debugPrint('Listen media $method failed: $e');
    }
  }

  @override
  Future<void> start(ListenSnapshot snapshot, ListenLabels labels) {
    if (!_supported) return Future.value();
    _owner = this;
    return _invoke('start', {...snapshot.toMap(), 'labels': labels.toMap()});
  }

  @override
  Future<void> update(ListenSnapshot snapshot) {
    if (!identical(_owner, this)) return Future.value();
    return _invoke('update', snapshot.toMap());
  }

  @override
  Future<void> stop() {
    if (!identical(_owner, this)) return Future.value();
    _owner = null;
    return _invoke('stop');
  }

  @override
  void dispose() {
    if (_supported) {
      _live.remove(this);
      if (identical(_owner, this)) _owner = null;
      // The handler is shared; only the last bridge takes it down.
      if (_live.isEmpty) _channel.setMethodCallHandler(null);
    }
    _commands.close();
  }
}
