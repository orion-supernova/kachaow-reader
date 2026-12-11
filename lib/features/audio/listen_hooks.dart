import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../reader/paged/book_layout.dart';
import '../reader/speech_engine.dart'
    show narrationEngineProvider, naturalWpmOf;
import '../reader/sleep_timer.dart';
import '../reader/tts_service.dart';
import 'listen_media_bridge.dart';
import 'listen_session.dart';
import 'listening_speed.dart';

export 'listen_session.dart' show ListenSession;
export '../../core/pro/pro.dart' show proStatusProvider;
export 'speech_rate.dart' show speechRateForWpm;
export 'listening_speed.dart'
    show listenSpeedProvider, listeningSpeedsProvider, listenVoiceProvider;

/// The pace Listen narrates at right now, in words a minute: the listening
/// speed times the active voice's natural pace (as that engine converts
/// rates, so the narrator's rate plays exactly at the chosen speed).
double listenPaceWpm(WidgetRef ref) =>
    ref.read(listenSpeedProvider) *
    naturalWpmOf(ref.read(narrationEngineProvider));

/// Sets the current voice's listening speed (remembered for that voice).
void setListenSpeed(WidgetRef ref, double speed) => ref
    .read(listeningSpeedsProvider.notifier)
    .set(ref.read(listenVoiceProvider), speed);

/// The reader's one-call wiring of the Listen session, kept here so the
/// reader screen only carries a few hook lines.
ListenSession createReaderListenSession({
  required WidgetRef ref,
  required State state,
  required Book book,
  required List<BookChapter> chapters,
  required RsvpController controller,
  required SleepTimerController sleepTimer,
  required TtsService tts,
}) {
  // Settle the listening speeds (and the one-time migration from the old
  // shared WPM) while the book opens in the mode it was left in.
  ref.read(listeningSpeedsProvider);
  String? lastChapter;
  final session = ListenSession(
    controller: controller,
    sleepTimer: sleepTimer,
    bridge: MethodChannelListenMediaBridge(),
    bookId: book.id,
    title: book.title,
    author: book.author,
    coverPath: CoverPaths.resolve(book.coverPath),
    chapters: [
      for (final c in chapters)
        ListenChapter(
          title: c.title ?? '',
          startToken: c.startToken,
          endToken: c.endToken,
        ),
    ],
    // Listen's own speed, never the reader's speed-reading WPM.
    listenWpm: () => listenPaceWpm(ref).round(),
    speed: () => ref.read(listenSpeedProvider),
    setSpeed: (v) => setListenSpeed(ref, v),
    speedProfile: () => ref.read(listenVoiceProvider).profile,
    richControls: () => canUseProFeature(ref, ProFeature.liveActivity),
    strings: () {
      final l10n = state.mounted
          ? Localizations.of<AppLocalizations>(state.context, AppLocalizations)
          : null;
      return l10n == null ? ListenStrings.english : ListenStrings.of(l10n);
    },
    remoteCommands: tts.onRemoteCommand,
    onPublished: (snapshot) {
      // iOS Now Playing: the chapter as the card's title, book as album.
      if (snapshot.chapterTitle == lastChapter) return;
      lastChapter = snapshot.chapterTitle;
      tts.updateNowPlaying(chapter: snapshot.chapterTitle);
    },
  );
  return session;
}

/// Activates [session] once the first frame is up (its strings need the
/// localizations, which aren't readable during initState).
void activateListenSessionAfterFrame(State state, ListenSession session) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (state.mounted) session.activate();
  });
}
