import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/log/log.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/theme/page_theme.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import '../../data/repositories/library_repository.dart';
import '../../data/repositories/token_cache_store.dart';
import '../../engine/audio/sonic_engine.dart';
import '../../engine/rsvp_controller.dart';
import '../../engine/rsvp_ticker.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../goals/goal_toast.dart';
import '../audio/engines/elevenlabs/cloud_voice_notices.dart';
import '../audio/listen_hooks.dart';
import '../audio/listen_speed_control.dart';
import '../audio/listen_voice_sheet.dart';
import '../audio/listening_speed.dart' show kListenSpeedStep;
import '../library/cover_art.dart';
import '../recaps/recap_layer.dart';
import '../recaps/recap_sheet.dart' show RecapBook;
import '../recaps/recap_toc_button.dart';
import '../social/activity_reporter.dart';
import 'annotations/reader_selection.dart';
import 'book_typography.dart';
import 'audio_narrator.dart';
import 'cruise_mode.dart';
import 'figures/book_figures.dart';
import 'line_guide_menu.dart';
import 'speech_engine.dart' show narrationEngineProvider;
import 'normal_book_view.dart';
import 'paged/book_layout.dart';
import 'paged/paged_book_view.dart';
import 'orp_word_painter.dart';
import 'page_numbers.dart';
import 'page_readout.dart';
import 'a11y/reader_a11y.dart';
import 'reader_chrome.dart';
import 'reader_context.dart';
import 'reader_floating_actions.dart';
import 'reader_gesture_layer.dart';
import 'reader_icons.dart';
import 'reader_light.dart';
import 'reader_sheets.dart';
import 'reader_wellbeing.dart';
import '../ask/ask_controller.dart' show AskBook;
import '../ask/ask_sheet.dart' show openAskSheet;
import 'sentence_flash_view.dart';
import 'sentence_window.dart';
import 'session_recorder.dart';
import 'speed_stage.dart';
import 'sleep_timer.dart';
import 'tts_service.dart';
import '../player/reader_dock.dart';
import '../clubs/club_discussion.dart' show ClubComposeOrigin;
import '../clubs/club_models.dart' show ClubSummary;
import '../clubs/club_providers.dart'
    show clubProgressSyncProvider, clubReadingBook;
import '../clubs/club_screen.dart';
import '../../core/nav/ka_route.dart';

/// Loads a book's cached tokens, then hands off to [_ReaderView] which
/// owns the RSVP controller.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  late final Future<List<Token>> _tokensFuture;

  /// The book's illustration index, once read (none until then, and for
  /// every book without pictures).
  StoredFigures _figures = StoredFigures.none;

  @override
  void initState() {
    super.initState();
    final store = ref.read(tokenCacheStoreProvider);
    // The figure index is a few bytes, read beside the tokens (which take
    // an isolate to decode), so it is almost always in before the book
    // opens. It never holds the book up, though: if it lands later the
    // surfaces simply set the pictures in then. It never fails the load —
    // a book without a pack reads exactly as it always has.
    store
        .readFigures(widget.book.id)
        .then((figures) {
          if (!mounted || figures.isEmpty) return;
          setState(() => _figures = figures);
        })
        .catchError((Object _) {});
    _tokensFuture = store.read(widget.book.id);
    // Mark this book most-recently-opened.
    ref.read(libraryRepositoryProvider).touchOpened(widget.book.id);
  }

  @override
  Widget build(BuildContext context) {
    // The page theme repaints the whole reader — book surfaces, the chrome
    // over them and the sheets they open — in its paper and ink.
    final pageTheme = ref.watch(settingsProvider.select((s) => s.pageTheme));
    final identity = ref.watch(settingsProvider.select((s) => s.themeId));
    return PageThemeScope(
      identity: identity,
      id: pageTheme,
      child: Builder(builder: _buildBody),
    );
  }

  Widget _buildBody(BuildContext context) {
    final ka = KaTheme.of(context);
    return Scaffold(
      backgroundColor: ka.readerCanvas,
      body: FutureBuilder<List<Token>>(
        future: _tokensFuture,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _ReaderError(
              book: widget.book,
              message: '${snapshot.error}',
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: KaLoader());
          }
          return _ReaderView(
            book: widget.book,
            tokens: snapshot.data!,
            storedFigures: _figures,
          );
        },
      ),
    );
  }
}

class _ReaderView extends ConsumerStatefulWidget {
  const _ReaderView({
    required this.book,
    required this.tokens,
    this.storedFigures = StoredFigures.none,
  });

  final Book book;
  final List<Token> tokens;

  /// The book's illustration index (none for most books).
  final StoredFigures storedFigures;

  @override
  ConsumerState<_ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends ConsumerState<_ReaderView>
    with
        SingleTickerProviderStateMixin,
        WidgetsBindingObserver,
        WindowListener {
  late final RsvpController _controller;
  // For TTS audio mode: the narrator owns the speak/advance loop; the reader
  // keeps only lock-screen and interruption wiring.
  late final AudioNarrator _narrator;
  late final VoidCallback _detachCloudNotices;
  StreamSubscription? _ttsRemoteSub;
  StreamSubscription? _ttsInterruptSub;
  final SonicEngine _sonic = SonicEngine();
  // Captured in initState so dispose() never touches `ref` after unmount.
  late final LibraryRepository _library;
  late final SessionRecorder _recorder;

  // Friend activity: heartbeats while this book is open (and the reporter
  // captured here so dispose never touches `ref`).
  late final ActivitySession _activity;
  late final FriendActivityReporter _activityReporter;
  late final TtsService _tts;

  /// Manual scrub lock (position gestures also lock automatically while
  /// playing). When on, a stray swipe can't move the reading cursor.
  bool _positionLocked = false;

  /// The screen-reader note on the flash stage, once set aside, stays away
  /// for this book session.
  bool _rsvpNoticeDismissed = false;

  /// Normal mode's distraction-free state: a tap on the page hides the
  /// chrome, another brings it back.
  bool _normalFocus = false;

  /// Full screen — the one source of truth for the toolbar button, the
  /// menu's row and the system bars. On: the chrome and the system bars
  /// step away (and, on desktop, the window goes natively full screen).
  /// A tap on the page brings the chrome back as a *peek*: full screen
  /// (and the hidden system bars) stays on, and the button then shows the
  /// exit glyph, never a lit "active" state. Only the button, the menu
  /// row, Esc / F11 / ⌃⌘F or the OS's own control leave it. It lasts for
  /// this visit to the book: reopening a book starts out of full screen.
  bool _fullscreen = false;

  /// The pacing surfaces' full-screen veil: chrome hidden until the next
  /// tap or play/pause (their own tap means play/pause, so the first tap
  /// only brings the controls back).
  bool _fsHideChrome = false;

  /// The one-time "tap the middle to show controls" hint is on screen.
  bool _hintVisible = false;
  Timer? _hintTimer;

  /// Playback state at the last notification, to spot real play/pause
  /// transitions among the controller's other notifications.
  bool _wasPlaying = false;

  /// The Ka-Chaow flash style (word / sentence) the mode switcher returns
  /// to from another surface.
  KaChaowStyle _flashStyle = KaChaowStyle.word;

  static bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Undo affordance for cursor jumps: the index to return to, if any.
  int? _undoFrom;
  Timer? _undoTimer;

  /// Bridge to the Book view so the "jump to reading" button can live above
  /// the reader chrome (out from under the controls).
  final BookViewController _bookController = BookViewController();

  /// Bridge to the Normal view so the bookmark sheet can jump the page.
  final NormalBookController _normalController = NormalBookController();

  /// The mode button, so the keyboard (M) can open its picker in place.
  final GlobalKey _modeButtonKey = GlobalKey();

  /// The bottom chrome's height from the window's bottom edge (safe area
  /// included), as last laid out: the floating pills clear it.
  double _bottomChrome = 0;

  /// Audio mode's sleep timer; pauses playback when it fires.
  late final SleepTimerController _sleepTimer;

  /// Listen mode's lock-screen player (Android media notification; iOS
  /// uses the system Now Playing card).
  late final ListenSession _listen;

  /// True only between an interruption's start and end, and only if WE were
  /// the ones playing when it arrived. iOS sends `shouldResume` on every
  /// interruption end — it means "the other app is done", not "you were
  /// playing" — so without this a call or another app's audio would start
  /// narration on an app the user had deliberately paused.
  bool _pausedByInterruption = false;

  /// Paragraph slices are pure derivations of the immutable token list —
  /// built once per reader session and shared by both book surfaces.
  /// Rebuilding every paragraph string on each mode switch was a visible
  /// CPU spike on real-size books.
  late final List<ParagraphSlice> _paragraphs = ReaderContext.paragraphs(
    widget.tokens,
  );

  /// Chapters (heading runs), for Contents, search captions and the page
  /// furniture.
  late final List<BookChapter> _chapters = buildChapters(_paragraphs);

  /// The book's illustrations, placed among [_paragraphs] and decoded on
  /// demand; shared by the three surfaces that show them (Pages, Scroll,
  /// Guided).
  late BookFigures _figures = _figuresFor(widget.storedFigures);

  /// Figures anchored past the text (a damaged pack) are dropped.
  BookFigures _figuresFor(StoredFigures stored) {
    if (stored.isEmpty || _paragraphs.isEmpty) return BookFigures.none();
    return BookFigures(
      path: stored.path,
      figures: [
        for (final f in stored.figures)
          if (f.anchor >= 0 && f.anchor <= widget.tokens.length) f,
      ],
      paragraphs: _paragraphs,
    );
  }

  @override
  void didUpdateWidget(_ReaderView old) {
    super.didUpdateWidget(old);
    if (!identical(old.storedFigures, widget.storedFigures)) {
      // The figure index arrived after the book opened: set the pictures
      // in (the paged layout re-sets on the cursor, so the page stays).
      final previous = _figures;
      _figures = _figuresFor(widget.storedFigures);
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  /// The last search term jumped to, washed on the page until the next
  /// search or mode change.
  String? _highlightQuery;

  /// Last known book-surface scroll spot, shared by the Normal and Guided
  /// views (their paragraph layout is pixel-identical) so a mode switch
  /// stays visually put instead of re-deriving the position from the cursor.
  _BookScroll? _bookScroll;

  void _saveBookScroll(double pixels, int index) {
    final s = ref.read(settingsProvider);
    _bookScroll = _BookScroll(
      pixels: pixels,
      index: index,
      fontSize: s.bookFontSize,
      lineHeight: s.bookLineHeight,
      margin: s.bookMargin,
      justify: s.bookJustify,
      font: s.readingFont,
      typo: _typoKey(s),
      width: MediaQuery.sizeOf(context).width,
    );
  }

  /// The finer typography that moves lines (spacing, indent, weight).
  static Object _typoKey(AppSettings s) => (
    s.bookLetterSpacing,
    s.bookWordSpacing,
    s.bookParagraphSpacing,
    s.bookIndent,
    s.bookWeight,
    bookHyphenates(s),
  );

  /// The saved offset, when it still describes the current cursor and
  /// layout; null means "reveal the cursor" (entered from flash/audio, or
  /// the position moved through a non-book surface).
  double? _seedOffset(AppSettings s) {
    final b = _bookScroll;
    if (b == null || b.index != _controller.index) return null;
    if (b.fontSize != s.bookFontSize ||
        b.lineHeight != s.bookLineHeight ||
        b.margin != s.bookMargin ||
        b.justify != s.bookJustify ||
        b.font != s.readingFont ||
        b.typo != _typoKey(s)) {
      return null;
    }
    if (b.width != MediaQuery.sizeOf(context).width) return null;
    return b.pixels;
  }

  @override
  void initState() {
    super.initState();
    _library = ref.read(libraryRepositoryProvider);
    _tts = ref.read(ttsServiceProvider);
    _recorder = SessionRecorder(
      stats: ref.read(statsRepositoryProvider),
      bookId: widget.book.id,
    );
    _activityReporter = ref.read(friendActivityReporterProvider);
    _activity = startReaderActivity(
      ref,
      bookId: widget.book.id,
      title: widget.book.title,
      author: widget.book.author,
      isAudio: () => ref.read(settingsProvider).readingMode == ReaderMode.audio,
      isPlaying: () => _controller.isPlaying,
    );
    final settings = ref.read(settingsProvider);
    Log.i('reader', 'open', {
      'book': Log.hash(widget.book.id),
      'mode': settings.readingMode.name,
      'style': settings.kaChaowStyle.name,
      'format': widget.book.format,
    });
    if (settings.kaChaowStyle != KaChaowStyle.book) {
      _flashStyle = settings.kaChaowStyle;
    }
    _syncLastPagedTurn(settings);
    if (_isDesktop) windowManager.addListener(this);
    // Normal mode is self-paced; opening straight into it starts the clock.
    if (settings.readingMode == ReaderMode.normal) _recorder.touch();
    _controller = RsvpController(
      tokens: widget.tokens,
      settings: settings,
      startIndex: widget.book.currentToken,
      tickerFactory: (onTick) => FlutterRsvpTicker(this, onTick),
    );
    _controller.currentIndex.addListener(_onAdvance);
    _narrator = AudioNarrator(
      controller: _controller,
      engine: ref.read(narrationEngineProvider),
      isActive: () =>
          ref.read(settingsProvider).readingMode == ReaderMode.audio,
      // Listen's own speed (per voice), never the reading WPM.
      speechRate: () => speechRateForWpm(listenPaceWpm(ref)),
      locale: () => ref.read(settingsProvider).localeCode,
      onSentenceAdvanced: _updateNowPlaying,
    );
    // Cloud voice fell back to the device voice for a lasting reason
    // (monthly allowance used up, not Pro): say so once, gently.
    _detachCloudNotices = attachCloudVoiceNotices(
      ref: ref,
      context: () => context,
    );
    _sleepTimer = SleepTimerController(
      controller: _controller,
      onFire: () {
        Haptics.press();
        _controller.pause();
      },
    );
    _listen = createReaderListenSession(
      ref: ref,
      state: this,
      book: widget.book,
      chapters: _chapters,
      controller: _controller,
      sleepTimer: _sleepTimer,
      tts: _tts,
    );
    // Rebuild chrome (Focus Mode, gesture lock) on play/pause.
    _controller.addListener(_onPlaybackChanged);
    // Persist user WPM changes so they survive mode switches and restarts.
    _controller.onUserSettingsChange = _persistUserSettings;
    _setupTtsListeners();
    _initAudio(settings);
    if (settings.readingMode == ReaderMode.audio) {
      _configureNowPlaying();
      activateListenSessionAfterFrame(this, _listen);
    }
    // In the reader dock, the mini-player follows this book's session.
    if (ReaderDock.isDocked(context)) {
      ReaderDock.instance.attachSession(_listen, widget.book);
    }
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Back from the background the OS may have restored its bars (Android
    // drops immersive mode): put full screen back as it was.
    if (state == AppLifecycleState.resumed && _fullscreen) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
      );
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      // A hard kill from the background would otherwise lose up to ~40
      // words of position. RSVP can't be followed in the background anyway —
      // but audio mode keeps speaking (TTS callbacks drive advancement, not
      // the ticker), so playback must survive backgrounding there.
      final isAudio =
          ref.read(settingsProvider).readingMode == ReaderMode.audio;
      if (!isAudio) _controller.pause();
      _lastPersisted = _controller.index;
      _library.savePosition(widget.book.id, _controller.index);
      _recorder.flush();
    }
  }

  void _onPlaybackChanged() {
    _recorder.onPlayingChanged(_controller.isPlaying);
    // Starting playback by any route (surface tap, play button, spacebar,
    // lock screen) is a fresh user intent that cancels a pending
    // interruption auto-resume. Pausing never clears it — the interruption
    // handler's own pause must not wipe the flag it just set.
    if (_controller.isPlaying) _pausedByInterruption = false;
    // Any real play/pause lifts the full-screen veil: playing hides the
    // chrome on its own (Focus Mode), pausing brings the controls back.
    if (_controller.isPlaying != _wasPlaying) {
      _wasPlaying = _controller.isPlaying;
      _fsHideChrome = false;
    }
    final settings = ref.read(settingsProvider);
    if (settings.readingMode == ReaderMode.audio) {
      if (_controller.isPlaying) {
        unawaited(_narrator.start());
      } else {
        _narrator.stop();
      }
      _updateNowPlaying();
    }
    if (mounted) setState(() {});
  }

  /// A speed step from the keyboard. In Listen it steps the listening
  /// speed (its own setting), never the reading WPM.
  void _stepWpm(int delta) {
    if (ref.read(settingsProvider).readingMode != ReaderMode.audio) {
      _controller.adjustWpm(delta);
      return;
    }
    setListenSpeed(
      ref,
      ref.read(listenSpeedProvider) +
          (delta > 0 ? kListenSpeedStep : -kListenSpeedStep),
    );
  }

  /// Seconds to speak [tokens] words at the listening pace — the
  /// approximation behind the lock-screen position/duration readout.
  double _spokenSeconds(int tokens) {
    final wpm = listenPaceWpm(ref);
    return tokens / (wpm <= 0 ? 175 : wpm) * 60.0;
  }

  /// Listen's voice sheet (voice, speed, Studio quality). A preview there
  /// pauses the narration so two voices never overlap.
  void _showVoiceSheet() {
    Haptics.tap();
    unawaited(showListenVoiceSheet(context, onWillPreview: _controller.pause));
  }

  void _configureNowPlaying() {
    _tts.configureNowPlaying(
      title: widget.book.title,
      author: widget.book.author,
      coverPath: CoverPaths.resolve(widget.book.coverPath),
      durationSec: _spokenSeconds(_controller.length),
      positionSec: _spokenSeconds(_controller.index),
    );
  }

  void _updateNowPlaying() {
    _tts.updateNowPlaying(
      positionSec: _spokenSeconds(_controller.index),
      durationSec: _spokenSeconds(_controller.length),
      isPlaying: _controller.isPlaying,
    );
  }

  void _setupTtsListeners() {
    final service = _tts;

    // Lock-screen / headset transport (iOS Now Playing). Next/previous just
    // move the cursor — the narrator's external-seek detection re-speaks.
    _ttsRemoteSub = service.onRemoteCommand.listen((command) {
      if (ref.read(settingsProvider).readingMode != ReaderMode.audio) return;
      switch (command) {
        case 'play':
          _controller.play();
        case 'pause':
          _controller.pause();
        case 'toggle':
          _controller.toggle();
        case 'next':
          _controller.skipSentence();
        case 'previous':
          _controller.rewindSentence();
      }
      // Unconditionally, not just via _onPlaybackChanged: pausing an already
      // paused controller is a no-op that notifies nobody, so a lock-screen
      // pause arriving in that state would leave the card showing the wrong
      // button forever.
      _updateNowPlaying();
    });

    // Calls/Siri: pause on interruption, and resume afterwards only if the
    // interruption is what stopped us — see [_pausedByInterruption].
    _ttsInterruptSub = service.onInterruption.listen((interruption) {
      if (ref.read(settingsProvider).readingMode != ReaderMode.audio) return;
      if (interruption.began) {
        _pausedByInterruption = _controller.isPlaying;
        _narrator.stop();
        _controller.pause();
      } else {
        final resume = _pausedByInterruption && interruption.shouldResume;
        _pausedByInterruption = false;
        if (resume) _controller.play();
      }
    });
  }

  void _persistUserSettings(AppSettings s) {
    if (mounted) ref.read(settingsProvider.notifier).update((_) => s);
  }

  /// Acquires or releases the audio device to match [settings]. Holding it
  /// while silent makes iOS treat the app as playing, which pins the
  /// lock-screen button to "playing" — so an engine with nothing to play is
  /// released rather than idled. Re-run on every mode/settings change.
  Future<void> _initAudio(AppSettings settings) async {
    if (needsSonicEngine(settings)) {
      await _sonic.ensureInitialized();
      if (!mounted) return;
      await _sonic.setNoise(settings.noiseType, settings.noiseVolume);
      return;
    }
    // A neural voice narrates THROUGH this same SoLoud instance, and this
    // runs on every settings change — including the WPM buttons mid-sentence.
    // Releasing there would cut the speech off. Neural narration hands the
    // device back by itself: it stops and disposes its source on pause, which
    // trips SoLoud's own idle stop.
    final neuralNarrating =
        settings.readingMode == ReaderMode.audio &&
        settings.isNeuralNarrationVoice &&
        _controller.isPlaying;
    if (neuralNarrating) return;
    await _sonic.release();
  }

  int _lastPersisted = -1;
  void _onAdvance() {
    final i = _controller.index;
    // A transition click on each played word (not on scrubbing).
    final settings = ref.read(settingsProvider);
    if (_controller.isPlaying) {
      // Engine advances (not scrubs) count as words read.
      _recorder.onWordAdvanced();
      // Never in audio mode: the cursor advances once per narrated word, so
      // this would click over the speech. Same rule that decides whether the
      // engine is even initialized — see [needsSonicEngine].
      if (settings.clicksEnabled && settings.readingMode != ReaderMode.audio) {
        _sonic.click(settings.clickPitch);
      }
    }
    // Persist every ~40 tokens (and always on dispose) to limit writes.
    if ((i - _lastPersisted).abs() >= 40) {
      _lastPersisted = i;
      _library.savePosition(widget.book.id, i);
    }

    if (settings.readingMode == ReaderMode.audio) {
      // Audio mode: sentence advancement is handled by TTS onFinish callback
      // (_startTtsSpeech is called there). We only update nowPlaying for the
      // lock-screen position readout.
      _updateNowPlaying();
    }
  }

  @override
  void dispose() {
    Log.i('reader', 'close', {'book': Log.hash(widget.book.id)});
    WidgetsBinding.instance.removeObserver(this);
    if (_isDesktop) windowManager.removeListener(this);
    if (_fullscreen) {
      // Leaving the book never strands the app without its system bars.
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      if (_isDesktop) unawaited(_setNativeFullscreen(false));
    }
    _hintTimer?.cancel();
    _undoTimer?.cancel();
    _figures.dispose();
    ReaderDock.instance.detachSession(_listen);
    _listen.dispose();
    _sleepTimer.dispose();
    _bookController.dispose();
    _normalController.dispose();
    _recorder.dispose();
    endReaderActivity(
      _activityReporter,
      _activity,
      progress: widget.tokens.isEmpty
          ? 0
          : (_controller.index + 1) / widget.tokens.length,
    );
    _library.savePosition(widget.book.id, _controller.index);
    _controller.removeListener(_onPlaybackChanged);
    _controller.currentIndex.removeListener(_onAdvance);
    _sonic.dispose();
    _controller.dispose();
    _narrator.dispose();
    _detachCloudNotices();
    _ttsRemoteSub?.cancel();
    _ttsInterruptSub?.cancel();
    _tts.clearNowPlaying();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // "Min left" starts from the lifetime average until page turns teach
    // the reader's own self-paced speed.
    ref.listen(
      readingStatsProvider,
      (_, next) => _normalController.pace.seed(next.value?.avgWpm),
    );
    _normalController.pace.seed(ref.read(readingStatsProvider).value?.avgWpm);
    // Pro unlocks the lock-screen sleep edit (Android) live.
    ref.listen(proStatusProvider, (_, _) => _listen.refresh());
    // Listen's speed moved (the speed card, the voice sheet, a key, the lock
    // screen): retime the sentence being spoken and the lock-screen times.
    ref.listen(listenSpeedProvider, (_, _) {
      _narrator.rateChanged();
      if (ref.read(settingsProvider).readingMode == ReaderMode.audio) {
        _updateNowPlaying();
        _listen.refresh();
      }
    });
    // A new voice mid-sentence: carry on from the cursor in the new voice.
    ref.listen(settingsProvider.select((s) => s.narrationVoice), (_, _) {
      _narrator.restartForNewVoice();
      if (ref.read(settingsProvider).readingMode == ReaderMode.audio) {
        _updateNowPlaying();
        _listen.refresh();
      }
    });
    // Live-apply settings changes to the running engine and audio bed.
    ref.listen(settingsProvider, (prev, next) {
      // Pages ⇄ Scroll, whoever flipped it (the bar, a key, the sheet):
      // the outgoing layout is still on screen here, so it hands its top
      // line to the incoming one, which opens with that line in place.
      if (prev != null &&
          prev.readingMode == ReaderMode.normal &&
          next.readingMode == ReaderMode.normal &&
          isPagedTurnStyle(prev.pageTurnStyle) !=
              isPagedTurnStyle(next.pageTurnStyle)) {
        _bookScroll = null;
        if (_normalController.captureHandoff() == null) {
          _normalController.flushPosition();
        }
      }
      _controller.updateSettings(next);
      // Full re-evaluation, not just setNoise: toggling noise/clicks or
      // switching modes has to acquire or release the audio device, not only
      // start and stop the noise voice.
      unawaited(_initAudio(next));
      if (next.readingMode == ReaderMode.kaChaow &&
          next.kaChaowStyle != KaChaowStyle.book) {
        _flashStyle = next.kaChaowStyle;
      }
      // Whoever picks a paged turn (this bar or the Themes sheet), it is
      // the one Pages returns to after a spell of scrolling.
      _syncLastPagedTurn(next);
    });
    final settings = ref.watch(settingsProvider);
    // The bookmark ribbon in the top bar reflects the live bookmark list.
    ref.watch(bookmarksProvider(widget.book.id));
    final ka = KaTheme.of(context);
    final step = settings.wpmStep;

    final playing = _controller.isPlaying;
    final isBook = settings.isGuidedBook;
    final isNormal = settings.readingMode == ReaderMode.normal;
    final isAudio = settings.readingMode == ReaderMode.audio;
    // Ask runs on the phone's own model (or, for Ultra, our servers): iOS
    // and Android only.
    final askOffered =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android);
    // Focus Mode hides the chrome while playing — in flash modes it leaves
    // just the word; in Book mode it leaves the page + moving highlight, and a
    // tap anywhere on the page pauses and brings the chrome back. Normal mode
    // never plays; there a tap toggles the chrome directly. Audio mode is
    // exempt: you're listening, not reading, and its surface has no
    // tap-to-pause — hiding the transport would leave no way to stop.
    // Full screen always hides it while playing, and veils it on entry.
    final focus = isNormal
        ? _normalFocus
        : (playing && (settings.focusModeOnPlay || _fullscreen) && !isAudio) ||
              _fsHideChrome;
    final chromeVisible = !focus;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    // Position gestures lock while playing (Focus Mode) or when the manual
    // lock is on — a stray swipe then can't move the cursor.
    final positionGesturesEnabled = !playing && !_positionLocked;

    // The reading stage. The book surfaces render inline (sharing the live
    // ticker) and are NOT wrapped in the gesture layer, so the page can
    // scroll freely.
    final isPaged = isNormal && settings.isPagedRead;
    final Widget base = isPaged
        // Full-bleed paper: the page lays out its own safe-area margins so
        // the sheet (and its curl) runs edge to edge like a real page.
        ? PagedBookView(
            book: widget.book,
            controller: _controller,
            paragraphs: _paragraphs,
            chapters: _chapters,
            normalController: _normalController,
            highlightQuery: _highlightQuery,
            annotationHost: _annotationHost,
            onSurfaceTap: _toggleReadChrome,
            onActivity: _recorder.touch,
            onPageTurned: _onPageTurned,
            onCycleReadout: _cycleReadout,
            chromeVisible: chromeVisible,
            onGuidePlayback: _onGuidePlayback,
            figures: _figures,
          )
        : isNormal
        ? SafeArea(
            // The sides stay full width: the surface sets the page's own
            // margins (clear of any notch) so lines wrap as on a page.
            left: false,
            right: false,
            // Taps and scrolls are the only signal that self-paced reading
            // is still happening — each one keeps the session clock alive.
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollUpdateNotification) _recorder.touch();
                return false;
              },
              child: NormalBookView(
                book: widget.book,
                controller: _controller,
                normalController: _normalController,
                paragraphs: _paragraphs,
                initialOffset: _seedOffset(settings),
                onScrollState: _saveBookScroll,
                onSurfaceTap: _toggleReadChrome,
                onActivity: _recorder.touch,
                annotationHost: _annotationHost,
                headerVisible: !chromeVisible,
                chromeVisible: chromeVisible,
                onGuidePlayback: _onGuidePlayback,
                figures: _figures,
              ),
            ),
          )
        : isBook
        ? SafeArea(
            left: false,
            right: false,
            child: StageSemantics(
              controller: _controller,
              describeSentence: false,
              positionLocked: _positionLocked,
              child: GuidedBookView(
                controller: _controller,
                bookController: _bookController,
                playing: playing,
                positionLocked: _positionLocked,
                paragraphs: _paragraphs,
                initialOffset: _seedOffset(settings),
                onScrollState: _saveBookScroll,
                onSurfaceTap: _surfaceToggle,
                onJump: _showUndo,
                headerVisible: !chromeVisible,
                figures: _figures,
              ),
            ),
          )
        : isAudio
        ? AudioReaderView(
            controller: _controller,
            book: widget.book,
            bottomInset: _bottomChrome,
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              // The single word's spotlight, edge to edge under the bars.
              if (settings.kaChaowStyle != KaChaowStyle.sentence)
                const SpeedStageLight(axisFraction: kOrpAxisFraction),
              ReaderGestureLayer(
                controller: _controller,
                positionLocked: _positionLocked,
                onOpenBook: _openBook,
                positionGesturesEnabled: positionGesturesEnabled,
                onPositionJump: _showUndo,
                child: SafeArea(child: _buildStage(settings, ka)),
              ),
            ],
          );

    // Where the floating pills (undo, now reading) clear the bottom chrome
    // (from the window's bottom edge).
    final chromeClearance = !chromeVisible || _bottomChrome == 0
        ? safeBottom + 40.0
        : _bottomChrome + 6;
    final surface = readerSurfaceOf(
      settings.readingMode,
      settings.kaChaowStyle,
    );
    final l10n = AppLocalizations.of(context)!;
    final showRsvpNotice =
        surface == ReaderSurface.kaChaow &&
        !_rsvpNoticeDismissed &&
        KaA11y.assistive(context);

    final Widget reader = CallbackShortcuts(
      bindings: {
        // Playback keys are meaningless in Normal mode (nothing plays) —
        // an invisible engine kicking off under a static page would be
        // thoroughly confusing.
        if (!isNormal) ...{
          const SingleActivator(LogicalKeyboardKey.space): _controller.toggle,
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _stepWpm(step),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _stepWpm(-step),
          // Sentence skips move the cursor — the scrub lock freezes them.
          if (!_positionLocked) ...{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                _controller.rewindSentence,
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                _controller.skipSentence,
          },
          const SingleActivator(LogicalKeyboardKey.keyL): _toggleLock,
          const SingleActivator(LogicalKeyboardKey.keyB): _openBook,
          // F is Search in Read mode; on the pacing surfaces it's full
          // screen.
          const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
        },
        // Read mode: the keyboard turns pages (or steps the Line Guide).
        if (isNormal) ...{
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _readStep(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _readStep(-1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _readStep(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _readStep(-1),
          const SingleActivator(LogicalKeyboardKey.pageDown): () =>
              _readStep(1),
          const SingleActivator(LogicalKeyboardKey.pageUp): () => _readStep(-1),
          const SingleActivator(LogicalKeyboardKey.space): () =>
              settings.lineGuideEnabled && settings.lineGuideAutoPace
              ? _normalController.toggleGuidePlayback()
              : _readStep(1),
          const SingleActivator(LogicalKeyboardKey.keyF): _showSearch,
          const SingleActivator(LogicalKeyboardKey.keyT): _showContents,
          // S flips between turning pages and scrolling.
          const SingleActivator(LogicalKeyboardKey.keyS): () =>
              _setScrollLayout(isPaged),
        },
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _showSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _showSearch,
        // Full screen: the macOS chord (⌃⌘F), and F11 elsewhere.
        const SingleActivator(
          LogicalKeyboardKey.keyF,
          meta: true,
          control: true,
        ): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFullscreen,
        // M opens the reading-mode picker, from its button.
        const SingleActivator(LogicalKeyboardKey.keyM): _openModePicker,
        // ⌘1–4 / Ctrl+1–4 pick the reading surface.
        for (final (i, key) in const [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
        ].indexed) ...{
          SingleActivator(key, meta: true): () => _pickSurface(i),
          SingleActivator(key, control: true): () => _pickSurface(i),
        },
        // Esc steps out of full screen first, then out of the book.
        const SingleActivator(LogicalKeyboardKey.escape): () => _fullscreen
            ? _setFullscreen(false)
            : Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        // Keyboard focus only: as a semantics node it would swallow the
        // title line and the stage into one element.
        includeSemantics: false,
        child: Stack(
          // Expand to fill the body so the full-screen gesture surface below
          // gets real size even though the only non-positioned child
          // (wellbeing) is zero-sized when idle.
          fit: StackFit.expand,
          children: [
            // Base layer: the reading stage fills the screen. Mode switches
            // cross-fade in place — no translation, so surfaces never shift.
            // The incoming Speed or Listen stage settles from a hair
            // smaller (a focus pull), so changing modes feels like the same
            // book coming into focus another way, not a new screen sliding
            // in. Book pages only fade: their position handoff (Scroll ⇄
            // Pages) reads line positions on screen, which a scale would
            // skew.
            Positioned.fill(
              child: KaFadeThrough(
                scale: isNormal || isBook ? 1 : 0.985,
                child: SizedBox.expand(
                  // One key per surface type. The two flash modes share a
                  // stage, and the two BOOK surfaces share a key on purpose:
                  // with the scroll offset carried across, swapping them
                  // in place is pixel-seamless — crossfading two full book
                  // lists would just double the text-layout cost.
                  key: ValueKey(
                    isPaged
                        ? 'pages'
                        : isNormal || isBook
                        ? 'page'
                        : (isAudio ? 'audio' : 'flash'),
                  ),
                  child: base,
                ),
              ),
            ),
            // Full screen on a pacing surface: the first tap only brings the
            // controls back (or pauses, while playing) instead of starting
            // playback under a hidden transport.
            if (_fsHideChrome && !isNormal)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    Haptics.tap();
                    if (playing && !isAudio) {
                      _controller.pause();
                    } else {
                      setState(() {
                        _fsHideChrome = false;
                        _hintVisible = false;
                      });
                    }
                  },
                ),
              ),
            // Desktop: the pointer coming down to the bottom edge brings
            // Read mode's controls back (as a tap in the middle does).
            if (isNormal && _normalFocus)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 64 + safeBottom,
                child: MouseRegion(
                  hitTestBehavior: HitTestBehavior.translucent,
                  onEnter: (_) {
                    if (!mounted || !_normalFocus) return;
                    setState(() {
                      _normalFocus = false;
                      _hintVisible = false;
                    });
                  },
                ),
              ),
            // Scroll layout, chrome away: the same readout the bottom bar
            // shows (and cycles), quietly in the page's footer band — as
            // the paged layout prints it on each page.
            if (isNormal && !isPaged)
              Positioned(
                left: 0,
                right: 0,
                bottom: safeBottom,
                height: kBookFooterBand + 4,
                child: IgnorePointer(
                  ignoring: chromeVisible,
                  child: AnimatedOpacity(
                    opacity: chromeVisible ? 0 : 1,
                    duration: Duration(
                      milliseconds: MediaQuery.disableAnimationsOf(context)
                          ? 0
                          : 200,
                    ),
                    child: _ScrollFooterReadout(
                      controller: _controller,
                      status: _normalController.status,
                      pace: _normalController.pace,
                      chapters: _chapters,
                      readout: settings.pageReadout,
                      onCycle: _cycleReadout,
                    ),
                  ),
                ),
              ),
            // A search result is lit on the page: a pill names the term, to
            // reopen the search or clear it.
            if (isNormal && _highlightQuery != null)
              Positioned(
                top: MediaQuery.paddingOf(context).top + 52,
                left: 0,
                right: 0,
                child: Center(
                  child: _SearchTermPill(
                    term: _highlightQuery!,
                    onOpen: () => _showSearch(query: _highlightQuery),
                    onClear: _clearSearchHighlight,
                  ),
                ),
              ),
            // Speed playing with its chrome away: the distance travelled as
            // one hairline along the bottom edge.
            if (!isNormal && !isBook && !isAudio)
              Positioned(
                left: 0,
                right: 0,
                bottom: safeBottom > 0 ? safeBottom - 10 : 0,
                child: StageProgressLine(
                  position: _controller.currentIndex,
                  length: _controller.tokens.length,
                  visible: !chromeVisible && playing,
                ),
              ),
            // Top: one quiet title line where the page prints its head —
            // nothing else, so the page keeps the screen.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _ChromeOverlay(
                visible: chromeVisible,
                fromTop: true,
                child: _StatusBuilder(
                  valueListenable: _normalController.status,
                  builder: (context, status, _) => ValueListenableBuilder<int>(
                    valueListenable: _controller.currentIndex,
                    builder: (context, index, _) => ReaderTitleLine(
                      title: widget.book.title,
                      chapter: isNormal && status?.chapterTitle != null
                          ? status!.chapterTitle
                          : chapterTitleAt(_chapters, index),
                      onLineGuide: isNormal && settings.lineGuideEnabled
                          ? _showLineGuideMenu
                          : null,
                      leading: _topLeading(context, isAudio),
                      trailing: [
                        // Listen: the voice and its speed, one tap away.
                        if (isAudio)
                          ReaderTopButton(
                            key: const ValueKey('listen-voice-button'),
                            icon: context.glyphs.voice,
                            label: l10n.listenVoiceButton,
                            tooltip: l10n.listenVoiceSheetTitle,
                            onPressed: _showVoiceSheet,
                          ),
                        if (askOffered && (isNormal || isAudio))
                          ReaderTopButton(
                            icon: context.glyphs.sparkle,
                            tooltip: l10n.askTooltip,
                            onPressed: () => _showAsk(listening: isAudio),
                          ),
                        ReaderTopButton(
                          icon: context.icons.more,
                          tooltip: l10n.readerMenu,
                          onPressed: _showMenu,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Bottom: everything you reach for, floating where the thumb
            // rests — Read mode's scrubber card or the pacing transport,
            // and the action bar beneath.
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _ChromeOverlay(
                visible: chromeVisible,
                child: _MeasureHeight(
                  onHeight: _setBottomChrome,
                  child: DecoratedBox(
                    // A wash of the paper behind the floating controls,
                    // so lines don't show through the gaps between them.
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          ka.readerCanvas.withValues(alpha: 0),
                          ka.readerCanvas.withValues(alpha: 0.95),
                          ka.readerCanvas,
                        ],
                        stops: const [0, 0.3, 1],
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: MediaQuery.paddingOf(context).left,
                        right: MediaQuery.paddingOf(context).right,
                        // Just above the home indicator, not a full safe area
                        // up from it.
                        bottom: safeBottom > 0 ? safeBottom - 4 : 12,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The swipe-down-to-Book hint belongs to the flash
                          // stage only.
                          // With a screen reader on, the flash stage first
                          // says what it is and offers Listen.
                          if (showRsvpNotice)
                            RsvpScreenReaderNotice(
                              onListen: () =>
                                  _pickSurface(ReaderSurface.listen.index),
                              onDismiss: () =>
                                  setState(() => _rsvpNoticeDismissed = true),
                            )
                          else if (!isNormal &&
                              !isBook &&
                              !isAudio &&
                              MediaQuery.sizeOf(context).height >= 700)
                            _BookHint(onTap: _openBook),
                          if (isNormal)
                            _ReadBottomBar(
                              controller: _controller,
                              status: _normalController.status,
                              pace: _normalController.pace,
                              pageForToken: _normalController.tokenPage,
                              readout: settings.pageReadout,
                              onCycleReadout: _cycleReadout,
                              chapters: _chapters,
                              scrolling: !isPaged,
                              onLayout: _setScrollLayout,
                              onSeek: _jumpTo,
                            )
                          else
                            ReaderControls(
                              controller: _controller,
                              onScrubJump: _showUndo,
                              audioMode: isAudio,
                              positionLocked: _positionLocked,
                              sleepTimer: isAudio ? _sleepTimer : null,
                              // Listen has its own speed (a multiplier of
                              // the voice's pace), not the reading WPM.
                              speedControl: isAudio
                                  ? ListenSpeedControl(
                                      showSlider:
                                          MediaQuery.sizeOf(context).height >=
                                          700,
                                    )
                                  : null,
                              paceWpm: isAudio
                                  ? () => listenPaceWpm(ref).round()
                                  : null,
                            ),
                          Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 544),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: ReaderActionBar(
                                  surface: surface,
                                  modeButtonKey: _modeButtonKey,
                                  onPickMode: _openModePicker,
                                  onContents: _showContents,
                                  onAppearance: _showAppearance,
                                  onToggleBookmark: isNormal
                                      ? _toggleBookmarkHere
                                      : null,
                                  bookmarked:
                                      isNormal && _bookmarkHere() != null,
                                  positionLocked: _positionLocked,
                                  onToggleLock: isNormal ? null : _toggleLock,
                                  onToggleFullscreen: _toggleFullscreen,
                                  fullscreen: _fullscreen,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // The floating actions — the one-time full-screen hint, Guided's
            // "Now reading" once the read paragraph has scrolled away, and
            // "Position changed · Undo" after any cursor jump (scrub,
            // sentence-flick, paragraph tap, search). One column above the
            // bottom chrome, so they stack with a gap instead of landing on
            // each other. Rendered above the chrome so all stay tappable.
            Positioned(
              left: MediaQuery.paddingOf(context).left + 12,
              right: MediaQuery.paddingOf(context).right + 12,
              bottom: chromeClearance,
              child: Builder(
                builder: (context) {
                  final hint = !_hintVisible
                      ? null
                      : _guideTaps(settings)
                      ? l10n.rc2FullscreenHintGuide
                      : isNormal
                      ? l10n.rc2FullscreenHintPage
                      : l10n.rc2FullscreenHintAny;
                  Widget actions(bool nowReading) => ReaderFloatingActions(
                    hint: hint,
                    showNowReading: nowReading,
                    onNowReading: _bookController.scrollToReading,
                    showUndo: _undoFrom != null,
                    onUndo: _applyUndo,
                  );
                  if (!isBook) return actions(false);
                  return ValueListenableBuilder<bool>(
                    valueListenable: _bookController.activeOnScreen,
                    builder: (context, onScreen, _) => actions(!onScreen),
                  );
                },
              ),
            ),
            // The reader's own light — dimmer and warm wash — over the page
            // and its chrome alike, like a screen filter: both darken and
            // warm together, so text keeps its contrast against its own
            // background. Sheets and menus open above it at full strength,
            // and it never takes a touch.
            Positioned.fill(child: ReaderLightOverlay(settings: settings)),
            ReaderWellbeing(controller: _controller, settings: settings),
            // On-device recaps: "Welcome back" after a break, chapter-end
            // offer (iOS with Apple Intelligence only; nothing elsewhere).
            RecapLayer(
              book: _recapBook,
              chapters: _chapters,
              position: _controller.currentIndex,
              initialPosition: widget.book.currentToken,
              lastOpenedAt: widget.book.lastOpenedAt,
            ),
            // Goal / streak / finished-book toasts (and notifications).
            GoalCelebrationLayer(
              bookId: widget.book.id,
              bookTitle: widget.book.title,
              position: _controller.currentIndex,
              length: widget.tokens.length,
            ),
          ],
        ),
      ),
    );
    // The system back (Android's button or gesture, the predictive back)
    // steps out of full screen before it leaves the book, as Esc does.
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) _setFullscreen(false);
      },
      child: reader,
    );
  }

  /// The flash reading canvas: just the word (or sentence), centered on the
  /// focal axis. No surrounding context lines or progress dots — the reading
  /// surface stays as quiet as possible. (Book·Guided is rendered inline at
  /// the base layer, not here.)
  Widget _buildStage(AppSettings settings, KaTheme ka) {
    return ValueListenableBuilder<int>(
      valueListenable: _controller.currentIndex,
      builder: (context, index, _) {
        final tokens = _controller.tokens;
        final token = tokens.isEmpty ? null : tokens[index];
        return settings.kaChaowStyle == KaChaowStyle.sentence
            // The sentence keeps to the room between the title line and
            // the controls (measured whether they show or not, so it never
            // moves as they come and go).
            ? Padding(
                padding: EdgeInsets.only(
                  top: kBookHeaderBand,
                  bottom: math.max(
                    0,
                    _bottomChrome - MediaQuery.paddingOf(context).bottom,
                  ),
                ),
                child: SentenceFlashView(
                  tokens: tokens,
                  currentIndex: index,
                  settings: settings,
                ),
              )
            : RepaintBoundary(
                child: CustomPaint(
                  size: Size.infinite,
                  painter: OrpWordPainter(
                    token: token,
                    settings: settings,
                    ka: ka,
                    axisFraction: kOrpAxisFraction,
                  ),
                ),
              );
      },
    );
  }

  void _toggleLock() => setState(() => _positionLocked = !_positionLocked);

  /// The top bar's leading button: in the reader dock while listening, a
  /// chevron that shrinks the book to the mini-player (narration goes on);
  /// otherwise close.
  Widget _topLeading(BuildContext context, bool isAudio) {
    final l10n = AppLocalizations.of(context)!;
    if (isAudio && ReaderDock.isDocked(context)) {
      return ReaderTopButton(
        icon: context.icons.chevronDown,
        tooltip: l10n.uxMinimizePlayer,
        onPressed: () {
          Haptics.tap();
          ReaderDock.instance.minimize();
        },
      );
    }
    return ReaderTopButton(
      icon: context.icons.close,
      tooltip: l10n.rc2CloseBook,
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }

  // ---- Full screen -------------------------------------------------------

  void _toggleFullscreen() => _setFullscreen(!_fullscreen);

  /// Enters or leaves full screen: chrome and system bars away (immersive),
  /// plus a native full-screen window on desktop. [native] is false when
  /// the window itself already changed (the OS's own full-screen control).
  void _setFullscreen(bool on, {bool native = true}) {
    if (on == _fullscreen || !mounted) return;
    Haptics.tap();
    final isNormal =
        ref.read(settingsProvider).readingMode == ReaderMode.normal;
    setState(() {
      _fullscreen = on;
      // Read mode's chrome is the tap-the-middle toggle; the pacing
      // surfaces get a veil the next tap or play/pause lifts.
      _normalFocus = on;
      _fsHideChrome = on && !isNormal;
      if (!on) _hintVisible = false;
    });
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
    if (native && _isDesktop) unawaited(_setNativeFullscreen(on));
    if (on) _maybeShowFullscreenHint();
  }

  Future<void> _setNativeFullscreen(bool on) async {
    try {
      await windowManager.setFullScreen(on);
    } catch (_) {
      // No window manager (tests, unsupported embedder): immersive only.
    }
  }

  @override
  void onWindowLeaveFullScreen() {
    // The window left full screen by the OS's own control (green button,
    // menu, gesture): follow it so the chrome comes back.
    if (_fullscreen) _setFullscreen(false, native: false);
  }

  /// Read mode with the Line Guide's tap zones on: a tap above or below
  /// the band steps the guide, so only the band itself brings the
  /// controls back.
  static bool _guideTaps(AppSettings s) =>
      s.readingMode == ReaderMode.normal &&
      s.lineGuideEnabled &&
      s.lineGuideTapToMove;

  /// First full screen ever: say how the controls come back, once (and
  /// once more for the Line Guide, where the way back is its band).
  void _maybeShowFullscreenHint() {
    final s = ref.read(settingsProvider);
    final guide = _guideTaps(s);
    if (guide ? s.fullscreenGuideHintSeen : s.fullscreenHintSeen) return;
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => guide
              ? s.copyWith(fullscreenGuideHintSeen: true)
              : s.copyWith(fullscreenHintSeen: true),
        );
    setState(() => _hintVisible = true);
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 4200), () {
      if (mounted) setState(() => _hintVisible = false);
    });
  }

  // ---- Pages / Scroll ----------------------------------------------------

  /// Keeps [AppSettings.lastPagedTurnStyle] equal to the paged turn in use,
  /// so a flip back from scrolling restores it whoever chose it.
  void _syncLastPagedTurn(AppSettings s) {
    if (!isPagedTurnStyle(s.pageTurnStyle) ||
        s.lastPagedTurnStyle == s.pageTurnStyle) {
      return;
    }
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(settingsProvider.notifier)
          .update(
            (x) => isPagedTurnStyle(x.pageTurnStyle)
                ? x.copyWith(lastPagedTurnStyle: x.pageTurnStyle)
                : x,
          );
    });
  }

  /// Read mode's one-tap layout switch. The reading position survives: the
  /// outgoing surface flushes its spot into the shared cursor first, and
  /// the incoming one opens on it. Pages come back with the turn the reader
  /// last used (curl, slide or fade), not a default.
  void _setScrollLayout(bool scroll) {
    final s = ref.read(settingsProvider);
    final scrolling = !isPagedTurnStyle(s.pageTurnStyle);
    if (scrolling == scroll) return;
    Haptics.tick();
    // The handoff itself (the top line, exact to the pixel) happens as the
    // setting changes — see the settings listener in [build].
    ref
        .read(settingsProvider.notifier)
        .update(
          (x) => scroll
              ? x.copyWith(
                  pageTurnStyle: PageTurnStyle.scroll,
                  lastPagedTurnStyle: isPagedTurnStyle(x.pageTurnStyle)
                      ? x.pageTurnStyle
                      : x.lastPagedTurnStyle,
                )
              : x.copyWith(pageTurnStyle: x.lastPagedTurnStyle),
        );
    final l10n = AppLocalizations.of(context)!;
    final glyphs = context.readerGlyphs;
    KaToast.show(
      context,
      message: scroll ? l10n.rc2LayoutNowScroll : l10n.rc2LayoutNowPages,
      icon: scroll ? glyphs.layoutScroll : glyphs.layoutPages,
      duration: const Duration(milliseconds: 2200),
    );
  }

  /// A keyboard page / line step in Read mode (counts as moving by hand).
  void _readStep(int direction) {
    _normalController.step(direction);
  }

  /// ⌘1–4: Read, Listen, Guided, Ka-Chaow.
  void _pickSurface(int i) {
    switch (ReaderSurface.values[i]) {
      case ReaderSurface.read:
        _setMode(ReaderMode.normal);
      case ReaderSurface.listen:
        _setMode(ReaderMode.audio);
      case ReaderSurface.guided:
        _setMode(ReaderMode.kaChaow, style: KaChaowStyle.book);
      case ReaderSurface.kaChaow:
        _setMode(ReaderMode.kaChaow, style: _flashStyle);
    }
  }

  void _setBottomChrome(double h) {
    if ((h - _bottomChrome).abs() < 0.5 || !mounted) return;
    setState(() => _bottomChrome = h);
  }

  /// The reading-mode picker, rising from the mode button ([anchor], or
  /// the button itself when opened from the keyboard).
  void _openModePicker([Rect? anchor]) {
    var rect = anchor;
    if (rect == null) {
      final box = _modeButtonKey.currentContext?.findRenderObject();
      rect = box is RenderBox && box.hasSize && box.attached
          ? box.localToGlobal(Offset.zero) & box.size
          : Rect.zero;
      // Hidden chrome comes back so the picker has its button.
      if (_normalFocus || _fsHideChrome) {
        setState(() {
          _normalFocus = false;
          _fsHideChrome = false;
        });
      }
    }
    final s = ref.read(settingsProvider);
    showReaderModePicker(
      context,
      anchor: rect,
      current: readerSurfaceOf(s.readingMode, s.kaChaowStyle),
      onPick: (surface) => _pickSurface(surface.index),
      flashStyle: s.kaChaowStyle,
      onFlashStyle: (style) => _setMode(ReaderMode.kaChaow, style: style),
    );
  }

  void _showAppearance({bool focusLineGuide = false}) {
    if (_controller.isPlaying) _controller.pause();
    showAppearanceSheet(
      context,
      readMode: ref.read(settingsProvider).readingMode == ReaderMode.normal,
      focusLineGuide: focusLineGuide,
    );
  }

  /// Surface-tap play/pause. Under the scrub lock, taps may only PAUSE —
  /// starting playback is reserved for the explicit play button, so a stray
  /// touch can't set the cursor moving.
  void _surfaceToggle() {
    if (_positionLocked && !_controller.isPlaying) return;
    Haptics.press();
    _controller.toggle();
  }

  void _setMode(ReaderMode mode, {KaChaowStyle? style}) {
    final from = ref.read(settingsProvider);
    Log.i('reader', 'mode', {
      'from': from.readingMode.name,
      'to': mode.name,
      'style': (style ?? from.kaChaowStyle).name,
    });
    // Leaving Normal: sync the cursor to the scrolled-to spot NOW, while the
    // view is still laid out — during the crossfade the incoming view's
    // initState runs before the outgoing view's dispose, so a dispose-time
    // flush would arrive too late (and touch detached render objects).
    if (ref.read(settingsProvider).readingMode == ReaderMode.normal &&
        mode != ReaderMode.normal) {
      _normalController.flushPosition();
    }
    // Normal mode has no visible playback — stop the engine so it doesn't
    // keep advancing the cursor under a self-paced page.
    if (mode == ReaderMode.normal) {
      _controller.pause();
      _recorder.touch();
    }
    // Entering Book resets the jump-button state so a stale off-screen value
    // from the last Book session can't flash it during the transition.
    if (mode == ReaderMode.kaChaow &&
        (style ?? ref.read(settingsProvider).kaChaowStyle) ==
            KaChaowStyle.book) {
      _bookController.activeOnScreen.value = true;
    }
    // The sleep timer and lock-screen card only make sense while listening.
    final wasAudio = ref.read(settingsProvider).readingMode == ReaderMode.audio;
    if (mode != ReaderMode.audio) {
      _sleepTimer.cancel();
      if (wasAudio) {
        // Otherwise speech would keep narrating over the new surface.
        _narrator.stop();
        _tts.clearNowPlaying();
        _listen.deactivate();
      }
    } else if (!wasAudio) {
      _configureNowPlaying();
      _listen.activate();
    }
    // Entering or leaving Read always starts with the chrome shown.
    _normalFocus = false;
    _highlightQuery = null;
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            readingMode: mode,
            kaChaowStyle: style ?? s.kaChaowStyle,
          ),
        );
  }

  // ---- Read-mode chrome, menu and sheets ---------------------------------

  void _toggleReadChrome() {
    Haptics.tap();
    _recorder.touch();
    setState(() {
      _normalFocus = !_normalFocus;
      _hintVisible = false;
    });
  }

  /// The Line Guide's auto-pace started or stopped by hand: playing tucks
  /// the chrome away (you're reading again, as a page turn does), pausing
  /// brings it back — the same as the pacing surfaces' play / pause.
  void _onGuidePlayback(bool playing) {
    _recorder.touch();
    if (!mounted) return;
    setState(() {
      _normalFocus = playing;
      _hintVisible = false;
    });
  }

  /// Turning the page is the moment you're reading again — tuck the chrome
  /// away like a book's own furniture (Apple Books does the same).
  void _onPageTurned() {
    _recorder.touch();
    if (!_normalFocus && mounted) setState(() => _normalFocus = true);
  }

  /// Moves the reading position to [token] on whatever surface is showing,
  /// with an undo for the jump.
  void _jumpTo(int token) {
    final from = _controller.index;
    final s = ref.read(settingsProvider);
    if (s.readingMode == ReaderMode.normal) {
      _normalController.revealToken(token);
      // The scrolling surface only seeks when its scroll settles; make the
      // cursor authoritative right away.
      _controller.seekTo(token);
    } else {
      _controller.pause();
      _controller.seekTo(token);
      if (s.isGuidedBook) _bookController.scrollToReading();
    }
    if ((token - from).abs() > 0) _showUndo(from);
  }

  void _showMenu() {
    final s = ref.read(settingsProvider);
    final club = clubReadingBook(ref, widget.book);
    final isNormal = s.readingMode == ReaderMode.normal;
    if (_controller.isPlaying) _controller.pause();
    showReaderMenu(
      context,
      ReaderMenuActions(
        onContents: _showContents,
        onSearch: _showSearch,
        onAppearance: _showAppearance,
        onToggleLineGuide: isNormal
            ? () => ref
                  .read(settingsProvider.notifier)
                  .update(
                    (x) => x.copyWith(lineGuideEnabled: !x.lineGuideEnabled),
                  )
            : null,
        lineGuideOn: s.lineGuideEnabled,
        onLineGuideSettings: isNormal
            ? () => _showAppearance(focusLineGuide: true)
            : null,
        onToggleFullscreen: _toggleFullscreen,
        fullscreen: _fullscreen,
        onTogglePrivateSession: _activity.sharingEnabled
            ? () => togglePrivateSession(context, _activity)
            : null,
        privateSession: _activity.privateSession,
        onDiscussInClub: club == null ? null : () => _discussInClub(club),
        clubName: club?.name,
      ),
    );
  }

  /// "Discuss in (club)": opens the club's composer pinned to this page.
  void _discussInClub(ClubSummary club) {
    final index = _controller.index;
    final pct = widget.tokens.isEmpty
        ? 0.0
        : (index + 1) / widget.tokens.length * 100;
    final chapter = chapterIndexAt(_chapters, index);
    // The club hears where you are first, so your post isn't "ahead of you".
    unawaited(
      ref
          .read(clubProgressSyncProvider)
          .send(club.id, pct)
          .catchError((_) {}),
    );
    Navigator.of(context).push(
      KaPageRoute<void>(
        builder: (_) => ClubScreen(
          clubId: club.id,
          origin: ClubComposeOrigin(
            pct: pct,
            chapterIndex: chapter,
            chapterTitle: chapter == null ? null : _chapters[chapter].title,
          ),
        ),
      ),
    );
  }

  /// Cycles the page readout (pages → time left → percent): one app-wide
  /// setting, shared by the bottom bar and the page's own footer.
  void _cycleReadout() => ref
      .read(settingsProvider.notifier)
      .update((x) => x.copyWith(pageReadout: nextReadout(x.pageReadout)));

  /// The Line Guide's quick menu (dimming level, turn off), under
  /// [anchor] or, from the reader menu, under the top line.
  void _showLineGuideMenu(Rect? anchor) {
    if (_controller.isPlaying) _controller.pause();
    showLineGuideMenu(context, anchor: anchor);
  }

  /// What the Read-mode surfaces' selection menu needs from the reader.
  late final AnnotationHost _annotationHost = AnnotationHost(
    onSearch: (q) => _showSearch(query: q),
    onSelectionStarted: () {
      // Selecting is reading: give the page (and the menu) the screen.
      if (!_normalFocus && mounted) setState(() => _normalFocus = true);
    },
  );

  void _showContents() {
    _normalController.flushPosition();
    showContentsSheet(
      context,
      bookId: widget.book.id,
      title: widget.book.title,
      author: widget.book.author,
      tokens: widget.tokens,
      chapters: _chapters,
      currentToken: _controller.index,
      // The scrolling surface numbers tokens, not chapters: its estimate
      // for a chapter is the page of the chapter's first word.
      pageForChapter: (c) =>
          _normalController.chapterPage(c) ??
          (c < _chapters.length
              ? _normalController.tokenPage(_chapters[c].startToken)
              : null),
      pageForToken: _normalController.tokenPage,
      pagesChanged: _normalController.status,
      onJump: _jumpTo,
      chapterAccessory: (c) => RecapChapterButton(
        book: _recapBook,
        chapter: c,
        currentToken: _controller.index,
      ),
    );
  }

  /// The book as Ask sees it (lib/features/ask/).
  late final AskBook _askBook = AskBook(
    id: widget.book.id,
    title: widget.book.title,
    author: widget.book.author,
    language: widget.book.language,
    tokens: widget.tokens,
    paragraphs: _paragraphs,
    chapters: _chapters,
    cover: widget.book,
  );

  /// Where Ask's reach ends: the last word on the visible page in Read
  /// mode, else the word being spoken. Never beyond it.
  int _askPosition() {
    if (ref.read(settingsProvider).readingMode == ReaderMode.normal) {
      final end = _normalController.status.value?.endToken;
      if (end != null) return end;
    }
    return _controller.index;
  }

  void _showAsk({required bool listening}) {
    _normalController.flushPosition();
    openAskSheet(
      context,
      book: _askBook,
      position: _askPosition,
      listening: listening,
      onBeforeSpeak: () {
        if (_controller.isPlaying) _controller.pause();
      },
    );
  }

  /// The book as recaps see it (lib/features/recaps/).
  late final RecapBook _recapBook = RecapBook(
    id: widget.book.id,
    title: widget.book.title,
    language: widget.book.language,
    tokens: widget.tokens,
    paragraphs: _paragraphs,
  );

  Future<void> _showSearch({String? query}) async {
    if (_controller.isPlaying) _controller.pause();
    var jumped = false;
    await showSearchSheet(
      context,
      paragraphs: _paragraphs,
      chapters: _chapters,
      initialQuery: query ?? _highlightQuery ?? '',
      onJump: (hit, query) {
        jumped = true;
        setState(() => _highlightQuery = query);
        _jumpTo(hit.token);
      },
    );
    // Closed without choosing a result: the search is over, so the page
    // loses its highlight and the next search starts empty.
    if (!jumped && mounted && _highlightQuery != null) {
      setState(() => _highlightQuery = null);
    }
  }

  void _clearSearchHighlight() {
    Haptics.tap();
    setState(() => _highlightQuery = null);
  }

  /// The token range that counts as "here" for the bookmark ribbon: the
  /// page on the paged surface, else the paragraph being read.
  (int, int) _hereRange() {
    final status = _normalController.status.value;
    if (status?.startToken != null && status?.endToken != null) {
      return (status!.startToken!, status.endToken!);
    }
    final p =
        _paragraphs[ReaderContext.paragraphIndexFor(
          _paragraphs,
          _controller.index,
        )];
    return (p.startToken, p.endToken);
  }

  Bookmark? _bookmarkHere() {
    final bookmarks =
        ref.read(bookmarksProvider(widget.book.id)).value ?? const <Bookmark>[];
    if (bookmarks.isEmpty || _paragraphs.isEmpty) return null;
    final (start, end) = _hereRange();
    for (final b in bookmarks) {
      if (b.tokenIndex >= start && b.tokenIndex < end) return b;
    }
    return null;
  }

  Future<void> _toggleBookmarkHere() async {
    if (_paragraphs.isEmpty) return;
    _normalController.flushPosition();
    final repo = ref.read(libraryRepositoryProvider);
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final existing = _bookmarkHere();
    if (existing != null) {
      await repo.removeBookmark(existing.id);
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.bookmarkRemoved,
          icon: icons.bookmark,
        );
      }
      return;
    }
    final at = _controller.index;
    final tokens = widget.tokens;
    final words = [
      for (var i = at; i < tokens.length && i < at + 18; i++) tokens[i].text,
    ].join(' ');
    await repo.addBookmark(
      bookId: widget.book.id,
      tokenIndex: at,
      preview: words.length <= 96 ? words : '${words.substring(0, 96)}…',
    );
    if (mounted) {
      KaToast.show(
        context,
        message: l10n.bookmarkAdded,
        icon: icons.bookmarkFilled,
      );
    }
  }

  void _openBook() => _setMode(ReaderMode.kaChaow, style: KaChaowStyle.book);

  void _showUndo(int previousIndex) {
    if (!mounted) return;
    setState(() => _undoFrom = previousIndex);
    _undoTimer?.cancel();
    _undoTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _undoFrom = null);
    });
  }

  void _applyUndo() {
    final from = _undoFrom;
    if (from != null) {
      Haptics.tick();
      _controller.seekTo(from);
    }
    _undoTimer?.cancel();
    if (mounted) setState(() => _undoFrom = null);
  }
}

/// A book-surface scroll snapshot: the pixels plus everything that must be
/// unchanged for those pixels to still mean the same place on the page.
class _BookScroll {
  const _BookScroll({
    required this.pixels,
    required this.index,
    required this.fontSize,
    required this.lineHeight,
    required this.margin,
    required this.justify,
    required this.font,
    required this.typo,
    required this.width,
  });

  final double pixels;
  final int index;
  final double fontSize;
  final double lineHeight;
  final double margin;
  final bool justify;
  final ReadingFont font;
  final Object typo;
  final double width;
}

/// The chapter holding [token], by title (null when the book has none).
String? chapterTitleAt(List<BookChapter> chapters, int token) {
  final i = chapterIndexAt(chapters, token);
  return i == null ? null : chapters[i].title;
}

/// The index of the chapter holding [token] (null when the book has none).
int? chapterIndexAt(List<BookChapter> chapters, int token) {
  if (chapters.isEmpty) return null;
  var lo = 0, hi = chapters.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (chapters[mid].startToken <= token) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

/// Fades (and slightly slides toward its edge) and disables its child when
/// [visible] is false (Focus Mode, full screen).
class _ChromeOverlay extends StatelessWidget {
  const _ChromeOverlay({
    required this.visible,
    required this.child,
    this.fromTop = false,
  });

  final bool visible;
  final Widget child;

  /// Slides up out of view (top chrome) instead of down.
  final bool fromTop;

  @override
  Widget build(BuildContext context) {
    final reduce = KaMotion.reduced(context);
    // Summoned a touch slower than it leaves: arriving chrome glides in on
    // the emphasized curve, departing chrome melts away quickly.
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible || reduce
            ? Offset.zero
            : Offset(0, fromTop ? -0.18 : 0.18),
        duration: visible ? KaMotion.chromeIn : KaMotion.chromeOut,
        curve: visible ? KaMotion.emphasized : KaMotion.exit,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: KaMotion.duration(
            context,
            visible ? KaMotion.chromeIn : KaMotion.chromeOut,
          ),
          curve: visible ? KaMotion.standard : Curves.easeIn,
          child: child,
        ),
      ),
    );
  }
}

/// A discreet, tappable signpost that a full-book view lives one swipe down.
class _BookHint extends StatelessWidget {
  const _BookHint({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.96,
      borderRadius: BorderRadius.circular(14),
      // Read as what it does: the visible "Swipe down" describes a gesture
      // a screen reader user doesn't make.
      semanticLabel: AppLocalizations.of(context)!.a11yOpenBookView,
      child: ExcludeSemantics(
        child: KaTapTarget(
          width: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(context.icons.chevronDown, size: 14, color: ka.inkFaint),
                const SizedBox(width: 6),
                Text(
                  AppLocalizations.of(context)!.swipeDownBook,
                  style: ka.ui(size: 11.5, color: ka.inkFaint),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReaderError extends ConsumerWidget {
  const _ReaderError({required this.book, required this.message});

  final Book book;
  final String message;

  Future<void> _removeFromLibrary(BuildContext context, WidgetRef ref) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showKaDialog(
      context,
      title: l10n.removeBookTitle,
      message: l10n.removeBookMessage(book.title),
      confirmLabel: l10n.remove,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    await ref.read(libraryRepositoryProvider).deleteBook(book);
    if (context.mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(context.icons.error, color: ka.accent, size: 32),
              const SizedBox(height: 14),
              Text(
                l10n.readerDataMissing,
                textAlign: TextAlign.center,
                style: ka.ui(size: 17, weight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                '${l10n.readerReimport}\n$message',
                textAlign: TextAlign.center,
                style: ka
                    .ui(size: 13, color: ka.inkMuted)
                    .copyWith(height: 1.4),
              ),
              const SizedBox(height: 22),
              KaButton(
                label: l10n.removeFromLibrary,
                onPressed: () => _removeFromLibrary(context, ref),
              ),
              const SizedBox(height: 6),
              KaButton(
                label: l10n.backToLibrary,
                style: KaButtonStyle.plain,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Listen mode's stage: the cover on a soft wash of its own colours, the
/// title, and the sentence being spoken on a frosted card with the spoken
/// word lit. It keeps clear of the always-visible chrome above and below.
class AudioReaderView extends StatelessWidget {
  const AudioReaderView({
    super.key,
    required this.controller,
    required this.book,
    this.bottomInset = 0,
  });

  final RsvpController controller;
  final Book book;

  /// The bottom chrome's height from the window's edge (0 = not yet
  /// measured: a phone transport's worth is assumed).
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final pad = MediaQuery.paddingOf(context);

    // The wash: the cover itself, blown up and blurred into pure colour,
    // fading into the reader's paper toward the chrome.
    final wash = IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: dark ? 0.42 : 0.5,
              child: ImageFiltered(
                imageFilter: ui.ImageFilter.blur(
                  sigmaX: 60,
                  sigmaY: 60,
                  tileMode: TileMode.decal,
                ),
                child: Center(
                  child: FractionallySizedBox(
                    widthFactor: 0.9,
                    heightFactor: 0.6,
                    child: BookCoverArt(
                      book: book,
                      radius: 0,
                      showProgress: false,
                    ),
                  ),
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    ka.readerCanvas,
                    ka.readerCanvas.withValues(alpha: 0),
                    ka.readerCanvas.withValues(alpha: 0),
                    ka.readerCanvas,
                  ],
                  stops: const [0.06, 0.32, 0.62, 0.92],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        wash,
        Padding(
          // The chrome stays up in Listen: clear the title line and the
          // transport + action bar instead of sitting under them.
          padding: EdgeInsets.fromLTRB(
            24 + pad.left,
            pad.top + kBookHeaderBand + 16,
            24 + pad.right,
            (bottomInset > 0 ? bottomInset : pad.bottom + 280) + 16,
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              final showCover = c.maxHeight > 300;
              final showTitle = c.maxHeight > 220;
              return Column(
                children: [
                  if (showCover)
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: dark ? 0.55 : 0.22,
                                  ),
                                  blurRadius: 34,
                                  offset: const Offset(0, 16),
                                ),
                              ],
                            ),
                            // The real cover (or the generated one) — same
                            // art as the library, so the "album" is
                            // recognisably the book.
                            child: BookCoverArt(
                              book: book,
                              radius: 12,
                              showProgress: false,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),
                  if (showTitle) ...[
                    const SizedBox(height: 18),
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: ka.display(size: 21, weight: FontWeight.w600),
                    ),
                    if (book.author.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          book.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 13.5, color: ka.inkMuted),
                        ),
                      ),
                  ],
                  if (showCover || showTitle) const SizedBox(height: 16),
                  // Whatever height is left decides how many lines the
                  // sentence may show at once, so a short phone never
                  // overflows; the card then follows the spoken word.
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _SpokenSentenceCard(controller: controller),
                    ),
                  ),
                  if (!showCover) const Spacer(),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The sentence being narrated, the spoken word lit, words already heard
/// settling to ink and those to come waiting in a softer tone. Colour is
/// the only change, so the sentence never reflows as the voice moves. A
/// sentence longer than the card shows a window of it that follows the
/// spoken word, so the lit word is never cut off.
class _SpokenSentenceCard extends StatelessWidget {
  const _SpokenSentenceCard({required this.controller});

  final RsvpController controller;

  /// The most lines the card grows to, however tall the room.
  static const int maxLines = 6;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: controller.currentIndex,
      builder: (context, index, _) {
        if (controller.tokens.isEmpty) return const SizedBox.shrink();
        final tokens = controller.tokens;
        final at = index.clamp(0, tokens.length - 1);
        final current = tokens[at];
        // Sentence bounds from the token's own position — it fires on
        // every narrated word, so it must not scan the whole book.
        final start = at - current.indexInSentence;
        final end = (start + current.sentenceLength).clamp(
          start + 1,
          tokens.length,
        );
        // Karaoke: the sentence being spoken is the card itself (a soft
        // wash of the accent); the word in the voice's mouth carries a
        // stronger mark that glides along; words heard settle to ink and
        // those to come wait in a softer tone.
        final base = ka
            .ui(size: 18, weight: FontWeight.w500, color: ka.inkMuted)
            .copyWith(height: 1.5);
        final spans = <TextSpan>[];
        var offset = 0;
        var focus = TextRange.empty;
        for (var i = start; i < end; i++) {
          final word = tokens[i].text;
          if (i == at) {
            focus = TextRange(start: offset, end: offset + word.length);
          }
          final text = i == end - 1 ? word : '$word ';
          offset += text.length;
          spans.add(
            TextSpan(
              text: text,
              style: i == at
                  ? base.copyWith(color: ka.ink)
                  : i < at
                  ? base.copyWith(color: ka.ink)
                  : base,
            ),
          );
        }
        final dark = ka.brightness == Brightness.dark;
        return KaGlass(
          borderRadius: BorderRadius.circular(KaRadius.lg),
          opacity: 0.62,
          tint: Color.alphaBlend(
            ka.accent.withValues(alpha: dark ? 0.08 : 0.05),
            ka.surfaceRaised,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
            child: SentenceWindow(
              text: TextSpan(children: spans),
              focus: focus,
              maxLines: maxLines,
              focusHighlight: ka.accent.withValues(alpha: dark ? 0.34 : 0.2),
            ),
          ),
        );
      },
    );
  }
}

/// Read mode's bottom bar: a slim scrubber through the whole book, the
/// Pages / Scroll switch, and a calm readout — "Page 9 of 212" over "3
/// pages left in chapter" (or the time left, or the percentage: a tap on
/// the readout cycles them). While dragging, a bubble over the knob
/// previews the page and chapter the drag would land on.
class _ReadBottomBar extends StatefulWidget {
  const _ReadBottomBar({
    required this.controller,
    required this.status,
    required this.pace,
    required this.pageForToken,
    required this.readout,
    required this.onCycleReadout,
    required this.chapters,
    required this.scrolling,
    required this.onLayout,
    required this.onSeek,
  });

  final RsvpController controller;
  final ValueListenable<PageStatus?> status;
  final ReadingPace pace;
  final int? Function(int token) pageForToken;
  final PageReadout readout;
  final VoidCallback onCycleReadout;
  final List<BookChapter> chapters;
  final bool scrolling;
  final ValueChanged<bool> onLayout;
  final void Function(int token) onSeek;

  @override
  State<_ReadBottomBar> createState() => _ReadBottomBarState();
}

class _ReadBottomBarState extends State<_ReadBottomBar> {
  /// The scrubber's value while dragging (null when idle).
  double? _drag;

  final OverlayPortalController _bubble = OverlayPortalController();
  final LayerLink _knob = LayerLink();
  double _scrubWidth = 0;

  int _tokenAt(double v) => ((widget.controller.length - 1) * v).round().clamp(
    0,
    math.max(0, widget.controller.length - 1),
  );

  void _dragTo(double? v) {
    setState(() => _drag = v);
    if (v != null && !_bubble.isShowing) _bubble.show();
    if (v == null && _bubble.isShowing) _bubble.hide();
  }

  /// "Page 120 of 300 · 40%" for where a drag at [v] would land.
  String _landing(AppLocalizations l10n, double v, PageStatus? status) {
    final percent = '${(v * 100).round()}%';
    final page = widget.pageForToken(_tokenAt(v));
    if (page == null) return percent;
    final total = status?.total;
    final label = total == null
        ? l10n.lg3PageOnly('${page + 1}')
        : l10n.lg3PageOf(
            '${page + 1}',
            total.exact ? '${total.value}' : total.label,
          );
    return l10n.lg3Joined(label, percent);
  }

  Widget _bubbleFor(BuildContext context) {
    final v = _drag;
    if (v == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    const inset = 9.0;
    final x = inset + math.max(0.0, _scrubWidth - inset * 2) * v;
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _knob,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomCenter,
        offset: Offset(x, -6),
        child: IgnorePointer(
          child: ScrubPreviewBubble(
            title: chapterTitleAt(widget.chapters, _tokenAt(v)),
            detail: _landing(l10n, v, widget.status.value),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final c = widget.controller;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: KaGlass(
            borderRadius: BorderRadius.circular(22),
            opacity: 0.9,
            shadow: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 10, 8),
              child: _StatusBuilder(
                valueListenable: widget.status,
                builder: (context, status, _) => ListenableBuilder(
                  listenable: Listenable.merge([c.currentIndex, widget.pace]),
                  builder: (context, _) {
                    final index = c.index;
                    final value =
                        _drag ??
                        (c.length < 2
                            ? 0.0
                            : (index / (c.length - 1)).clamp(0.0, 1.0));
                    final drag = _drag;
                    final lines = drag != null
                        ? ReadoutLines(
                            _landing(l10n, drag, status),
                            chapterTitleAt(widget.chapters, _tokenAt(drag)),
                          )
                        : readoutLines(
                            l10n: l10n,
                            readout: widget.readout,
                            status: status,
                            index: index,
                            length: c.length,
                            chapters: widget.chapters,
                            pace: widget.pace,
                          );
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OverlayPortal(
                          controller: _bubble,
                          overlayChildBuilder: _bubbleFor,
                          child: CompositedTransformTarget(
                            link: _knob,
                            child: LayoutBuilder(
                              builder: (context, box) {
                                _scrubWidth = box.maxWidth;
                                return ReaderScrubber(
                                  value: value,
                                  semanticLabel: l10n.readerScrubToPage,
                                  semanticValue: lines.primary,
                                  onChangeStart: _dragTo,
                                  onChanged: _dragTo,
                                  onChangeEnd: (v) {
                                    _dragTo(null);
                                    Haptics.tick();
                                    widget.onSeek(_tokenAt(v));
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        LayoutBuilder(
                          builder: (context, box) => Row(
                            children: [
                              ReaderLayoutToggle(
                                scrolling: widget.scrolling,
                                onChanged: widget.onLayout,
                                width: box.maxWidth < 300 ? 136 : 164,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: PageReadoutText(
                                    lines: lines,
                                    onTap: drag == null
                                        ? widget.onCycleReadout
                                        : null,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The scroll layout's footer readout while the chrome is away: one quiet
/// line (the readout's first), centred, a tap cycling it like the bottom
/// bar's. The tap target is the text plus padding, at least 44 points
/// tall; the rest of the band still reaches the page.
class _ScrollFooterReadout extends StatelessWidget {
  const _ScrollFooterReadout({
    required this.controller,
    required this.status,
    required this.pace,
    required this.chapters,
    required this.readout,
    required this.onCycle,
  });

  final RsvpController controller;
  final ValueListenable<PageStatus?> status;
  final ReadingPace pace;
  final List<BookChapter> chapters;
  final PageReadout readout;
  final VoidCallback onCycle;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return _StatusBuilder(
      valueListenable: status,
      builder: (context, status, _) => ListenableBuilder(
        listenable: Listenable.merge([controller.currentIndex, pace]),
        builder: (context, _) {
          final lines = readoutLines(
            l10n: l10n,
            readout: readout,
            status: status,
            index: controller.index,
            length: controller.length,
            chapters: chapters,
            pace: pace,
          );
          return Center(
            child: KaPressable(
              onTap: onCycle,
              tooltip: l10n.lg3ReadoutTap,
              pressedScale: 0.96,
              borderRadius: BorderRadius.circular(10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    widthFactor: 1,
                    child: AnimatedSize(
                      duration: Duration(milliseconds: reduce ? 0 : 200),
                      curve: Curves.easeOutCubic,
                      child: AnimatedSwitcher(
                        duration: Duration(milliseconds: reduce ? 0 : 200),
                        child: Text(
                          lines.primary,
                          key: ValueKey(lines.primary),
                          maxLines: 1,
                          style: ka
                              .ui(size: 11, color: ka.inkFaint)
                              .copyWith(
                                letterSpacing: 0.3,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Reports its child's height (once laid out, and whenever it changes).
class _MeasureHeight extends SingleChildRenderObjectWidget {
  const _MeasureHeight({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMeasureHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}

/// A [ValueListenableBuilder] for the page status that tolerates the
/// status changing while the tree is locked: a book surface resets it as
/// it detaches mid cross-fade, and that rebuild waits for the next frame.
class _StatusBuilder extends StatefulWidget {
  const _StatusBuilder({required this.valueListenable, required this.builder});

  final ValueListenable<PageStatus?> valueListenable;
  final Widget Function(BuildContext, PageStatus?, Widget?) builder;

  @override
  State<_StatusBuilder> createState() => _StatusBuilderState();
}

class _StatusBuilderState extends State<_StatusBuilder> {
  bool _pending = false;

  @override
  void initState() {
    super.initState();
    widget.valueListenable.addListener(_changed);
  }

  @override
  void didUpdateWidget(_StatusBuilder old) {
    super.didUpdateWidget(old);
    if (old.valueListenable != widget.valueListenable) {
      old.valueListenable.removeListener(_changed);
      widget.valueListenable.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.valueListenable.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_pending) return;
      _pending = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _pending = false;
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.valueListenable.value, null);
}

/// The lit search term over the page: tap it to reopen the search, tap the
/// cross to clear the highlight.
class _SearchTermPill extends StatelessWidget {
  const _SearchTermPill({
    required this.term,
    required this.onOpen,
    required this.onClear,
  });

  final String term;
  final VoidCallback onOpen;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width - 48,
      ),
      decoration: BoxDecoration(
        color: ka.surfaceRaised,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: ka.hairline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: KaPressable(
              onTap: onOpen,
              semanticLabel: '${l10n.readerSearch}: $term',
              hoverColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(context.icons.search, size: 16, color: ka.accent),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        term,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka.ui(size: 15, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          KaPressable(
            onTap: onClear,
            tooltip: l10n.rs2ClearSearch,
            semanticLabel: l10n.rs2ClearSearch,
            pressedScale: 0.85,
            hoverColor: Colors.transparent,
            child: SizedBox(
              width: 44,
              height: 44,
              child: Icon(context.icons.close, size: 18, color: ka.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}
