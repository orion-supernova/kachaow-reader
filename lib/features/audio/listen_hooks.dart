import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/paged/book_layout.dart';
import '../reader/speech_engine.dart'
    show listenTargetFor, listenWpm, narrationMaxWpmProvider;
import '../reader/sleep_timer.dart';
import '../reader/tts_service.dart';
import 'listen_media_bridge.dart';
import 'listen_session.dart';

export 'listen_session.dart' show ListenSession;
export '../../core/pro/pro.dart' show proStatusProvider;
export 'speech_rate.dart' show speechRateForWpm;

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
    // The pace actually heard: held to what the voice can say cleanly.
    wpm: () => listenWpm(
      ref.read(settingsProvider).targetWpm,
      ref.read(narrationMaxWpmProvider),
    ),
    wpmStep: () => ref.read(settingsProvider).wpmStep,
    setWpm: (wpm) {
      final next = listenTargetFor(
        wpm,
        target: controller.settings.targetWpm,
        maxWpm: ref.read(narrationMaxWpmProvider),
      );
      if (next != null) controller.setTargetWpm(next);
    },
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
