import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Commands the lock screen / Live Activity / media notification send back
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

  /// The notification's close action / the activity dismissed: pause.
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
  final int wpm;
  final String speedLabel;

  /// 'off' | 'countdown' | 'endOfChapter'.
  final String sleepMode;

  /// Countdown left (countdown mode), or the chapter's time left (end of
  /// chapter mode); null when off.
  final Duration? sleepRemaining;

  /// Short caption for the sleep state ("Sleep in 12 min", "End of chapter").
  final String sleepLabel;

  /// Pro gate ([ProFeature.liveActivity]): the Live Activity and the
  /// lock-screen sleep-timer edit buttons.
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

/// The app side of the lock-screen surfaces: the iOS Live Activity
/// (ActivityKit) and the Android media session + foreground-service
/// notification. One interface so the Listen session is testable with a
/// fake.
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
/// `LiveActivityPlugin.swift` on iOS, `ListenMediaPlugin.kt` on Android.
/// A silent no-op elsewhere.
class MethodChannelListenMediaBridge implements ListenMediaBridge {
  MethodChannelListenMediaBridge({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel(channelName),
      _supported =
          supported ??
          (!kIsWeb &&
              (defaultTargetPlatform == TargetPlatform.iOS ||
                  defaultTargetPlatform == TargetPlatform.android)) {
    if (_supported) _channel.setMethodCallHandler(_onCall);
  }

  static const String channelName = 'ka_chow_reader/media';

  final MethodChannel _channel;
  final bool _supported;
  final _commands = StreamController<ListenCommand>.broadcast();

  @override
  Stream<ListenCommand> get commands => _commands.stream;

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'onCommand') {
      final args = call.arguments;
      final wire = args is Map ? args['command'] as String? : args as String?;
      final command = ListenCommand.parse(wire);
      if (command != null && !_commands.isClosed) _commands.add(command);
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
  Future<void> start(ListenSnapshot snapshot, ListenLabels labels) =>
      _invoke('start', {...snapshot.toMap(), 'labels': labels.toMap()});

  @override
  Future<void> update(ListenSnapshot snapshot) =>
      _invoke('update', snapshot.toMap());

  @override
  Future<void> stop() => _invoke('stop');

  @override
  void dispose() {
    if (_supported) _channel.setMethodCallHandler(null);
    _commands.close();
  }
}
