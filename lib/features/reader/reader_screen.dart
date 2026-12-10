import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import '../../data/repositories/library_repository.dart';
import '../../engine/audio/sonic_engine.dart';
import '../../engine/rsvp_controller.dart';
import '../../engine/rsvp_ticker.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../library/cover_art.dart';
import 'annotations/reader_selection.dart';
import 'audio_narrator.dart';
import 'cruise_mode.dart';
import 'speech_engine.dart' show narrationEngineProvider;
import 'normal_book_view.dart';
import 'paged/book_layout.dart';
import 'paged/paged_book_view.dart';
import 'orp_word_painter.dart';
import 'reader_chrome.dart';
import 'reader_context.dart';
import 'reader_gesture_layer.dart';
import 'reader_light.dart';
import 'reader_sheets.dart';
import 'reader_wellbeing.dart';
import 'sentence_flash_view.dart';
import 'session_recorder.dart';
import 'sleep_timer.dart';
import 'tts_service.dart';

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

  @override
  void initState() {
    super.initState();
    _tokensFuture = ref.read(tokenCacheStoreProvider).read(widget.book.id);
    // Mark this book most-recently-opened.
    ref.read(libraryRepositoryProvider).touchOpened(widget.book.id);
  }

  @override
  Widget build(BuildContext context) {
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
          return _ReaderView(book: widget.book, tokens: snapshot.data!);
        },
      ),
    );
  }
}

class _ReaderView extends ConsumerStatefulWidget {
  const _ReaderView({required this.book, required this.tokens});

  final Book book;
  final List<Token> tokens;

  @override
  ConsumerState<_ReaderView> createState() => _ReaderViewState();
}

class _ReaderViewState extends ConsumerState<_ReaderView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final RsvpController _controller;
  // For TTS audio mode: the narrator owns the speak/advance loop; the reader
  // keeps only lock-screen and interruption wiring.
  late final AudioNarrator _narrator;
  StreamSubscription? _ttsRemoteSub;
  StreamSubscription? _ttsInterruptSub;
  final SonicEngine _sonic = SonicEngine();
  // Captured in initState so dispose() never touches `ref` after unmount.
  late final LibraryRepository _library;
  late final SessionRecorder _recorder;
  late final TtsService _tts;

  /// Manual scrub lock (position gestures also lock automatically while
  /// playing). When on, a stray swipe can't move the reading cursor.
  bool _positionLocked = false;

  /// Normal mode's distraction-free state: a tap on the page hides the
  /// chrome, another brings it back.
  bool _normalFocus = false;

  /// Undo affordance for cursor jumps: the index to return to, if any.
  int? _undoFrom;
  Timer? _undoTimer;

  /// Bridge to the Book view so the "jump to reading" button can live above
  /// the reader chrome (out from under the controls).
  final BookViewController _bookController = BookViewController();

  /// Bridge to the Normal view so the bookmark sheet can jump the page.
  final NormalBookController _normalController = NormalBookController();

  /// Audio mode's sleep timer; pauses playback when it fires.
  late final SleepTimerController _sleepTimer;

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
      width: MediaQuery.sizeOf(context).width,
    );
  }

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
        b.font != s.readingFont) {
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
    final settings = ref.read(settingsProvider);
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
      speechRate: () => ref.read(settingsProvider).targetWpm / 350.0,
      locale: () => ref.read(settingsProvider).localeCode,
      onSentenceAdvanced: _updateNowPlaying,
    );
    _sleepTimer = SleepTimerController(
      controller: _controller,
      onFire: () {
        Haptics.press();
        _controller.pause();
      },
    );
    // Rebuild chrome (Focus Mode, gesture lock) on play/pause.
    _controller.addListener(_onPlaybackChanged);
    // Persist user WPM changes so they survive mode switches and restarts.
    _controller.onUserSettingsChange = _persistUserSettings;
    _setupTtsListeners();
    _initAudio(settings);
    if (settings.readingMode == ReaderMode.audio) _configureNowPlaying();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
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

  /// Seconds to speak [tokens] words at the target pace — the approximation
  /// behind the lock-screen position/duration readout.
  double _spokenSeconds(int tokens) {
    final wpm = ref.read(settingsProvider).targetWpm;
    return tokens / (wpm <= 0 ? 250 : wpm) * 60.0;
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
    WidgetsBinding.instance.removeObserver(this);
    _undoTimer?.cancel();
    _sleepTimer.dispose();
    _bookController.dispose();
    _normalController.dispose();
    _recorder.dispose();
    _library.savePosition(widget.book.id, _controller.index);
    _controller.removeListener(_onPlaybackChanged);
    _controller.currentIndex.removeListener(_onAdvance);
    _sonic.dispose();
    _controller.dispose();
    _narrator.dispose();
    _ttsRemoteSub?.cancel();
    _ttsInterruptSub?.cancel();
    _tts.clearNowPlaying();
    _tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Live-apply settings changes to the running engine and audio bed.
    ref.listen(settingsProvider, (_, next) {
      _controller.updateSettings(next);
      // Full re-evaluation, not just setNoise: toggling noise/clicks or
      // switching modes has to acquire or release the audio device, not only
      // start and stop the noise voice.
      unawaited(_initAudio(next));
      if (next.readingMode == ReaderMode.audio) {
        ref
            .read(ttsNotifierProvider.notifier)
            .setSpeechRate(next.targetWpm / 350.0);
      }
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
    // Focus Mode hides the chrome while playing — in flash modes it leaves
    // just the word; in Book mode it leaves the page + moving highlight, and a
    // tap anywhere on the page pauses and brings the chrome back. Normal mode
    // never plays; there a tap toggles the chrome directly. Audio mode is
    // exempt: you're listening, not reading, and its surface has no
    // tap-to-pause — hiding the transport would leave no way to stop.
    final focus = isNormal
        ? _normalFocus
        : playing && settings.focusModeOnPlay && !isAudio;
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
          )
        : isNormal
        ? SafeArea(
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
              ),
            ),
          )
        : isBook
        ? SafeArea(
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
            ),
          )
        : isAudio
        ? SafeArea(
            child: AudioReaderView(controller: _controller, book: widget.book),
          )
        : ReaderGestureLayer(
            controller: _controller,
            positionLocked: _positionLocked,
            onOpenBook: _openBook,
            positionGesturesEnabled: positionGesturesEnabled,
            onPositionJump: _showUndo,
            child: SafeArea(child: _buildStage(settings, ka)),
          );

    return CallbackShortcuts(
      bindings: {
        // Playback keys are meaningless in Normal mode (nothing plays) —
        // an invisible engine kicking off under a static page would be
        // thoroughly confusing.
        if (!isNormal) ...{
          const SingleActivator(LogicalKeyboardKey.space): _controller.toggle,
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _controller.adjustWpm(step),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _controller.adjustWpm(-step),
          // Sentence skips move the cursor — the scrub lock freezes them.
          if (!_positionLocked) ...{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                _controller.rewindSentence,
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                _controller.skipSentence,
          },
          const SingleActivator(LogicalKeyboardKey.keyL): _toggleLock,
          const SingleActivator(LogicalKeyboardKey.keyB): _openBook,
        },
        // Read mode: the keyboard turns pages (or steps the Line Guide).
        if (isNormal) ...{
          const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
              _normalController.step(1),
          const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
              _normalController.step(-1),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              _normalController.step(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              _normalController.step(-1),
          const SingleActivator(LogicalKeyboardKey.pageDown): () =>
              _normalController.step(1),
          const SingleActivator(LogicalKeyboardKey.pageUp): () =>
              _normalController.step(-1),
          const SingleActivator(LogicalKeyboardKey.space): () =>
              settings.lineGuideEnabled && settings.lineGuideAutoPace
              ? _normalController.toggleGuidePlayback()
              : _normalController.step(1),
          const SingleActivator(LogicalKeyboardKey.keyF): _showSearch,
          const SingleActivator(LogicalKeyboardKey.keyT): _showContents,
        },
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _showSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _showSearch,
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          // Expand to fill the body so the full-screen gesture surface below
          // gets real size even though the only non-positioned child
          // (wellbeing) is zero-sized when idle.
          fit: StackFit.expand,
          children: [
            // Base layer: the reading stage fills the screen. Mode switches
            // cross-fade in place — no translation, so surfaces never shift.
            Positioned.fill(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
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
            // Top chrome — fades out in Focus Mode.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _ChromeOverlay(
                visible: chromeVisible,
                // Read mode lays text right up to the top; give the bar its
                // own paper so it never sits on top of a line.
                background: isNormal ? ka.readerCanvas : null,
                child: SafeArea(
                  bottom: false,
                  child: ValueListenableBuilder<PageStatus?>(
                    valueListenable: _normalController.status,
                    builder: (context, _, _) => ValueListenableBuilder<int>(
                      valueListenable: _controller.currentIndex,
                      builder: (context, _, _) => ReaderTopBar(
                        controller: _controller,
                        book: widget.book,
                        positionLocked: _positionLocked,
                        onToggleLock: _toggleLock,
                        readingMode: settings.readingMode,
                        kaChaowStyle: settings.kaChaowStyle,
                        onChangeMode: _setMode,
                        onMenu: _showMenu,
                        onToggleBookmark: isNormal ? _toggleBookmarkHere : null,
                        bookmarked: isNormal && _bookmarkHere() != null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Read mode: a quiet scrubber with the page readout.
            if (isNormal)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _ChromeOverlay(
                  visible: chromeVisible,
                  background: ka.readerCanvas,
                  child: SafeArea(
                    top: false,
                    child: _ReadBottomBar(
                      controller: _controller,
                      status: _normalController.status,
                      chapters: _chapters,
                      ka: ka,
                      onSeek: _jumpTo,
                    ),
                  ),
                ),
              ),
            // Bottom chrome — swipe-down hint (flash only) + controls.
            // Read mode is self-paced: no play/WPM controls at all.
            if (!isNormal)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _ChromeOverlay(
                  visible: chromeVisible,
                  child: SafeArea(
                    top: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The swipe-down-to-Book hint belongs to the flash
                        // stage only.
                        if (!isBook && !isAudio)
                          _BookHint(ka: ka, onTap: _openBook),
                        ReaderControls(
                          controller: _controller,
                          onScrubJump: _showUndo,
                          audioMode: isAudio,
                          positionLocked: _positionLocked,
                          sleepTimer: isAudio ? _sleepTimer : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            // Undo pill for any cursor jump (scrub, sentence-flick, paragraph
            // tap). Floats above the controls; auto-dismisses.
            Positioned(
              left: 0,
              right: 0,
              bottom: chromeVisible ? 128 : 48,
              child: _UndoPill(
                visible: _undoFrom != null,
                ka: ka,
                onUndo: _applyUndo,
              ),
            ),
            // "Jump to reading" — only in Book mode, when the read paragraph
            // has scrolled off screen. Above the chrome so it stays tappable.
            if (isBook)
              Positioned(
                right: 18,
                // Sit above the controls when they're showing; drop low in
                // Focus Mode. Rendered above the chrome so it stays tappable.
                bottom: (chromeVisible ? 196 : 24) + safeBottom,
                child: ValueListenableBuilder<bool>(
                  valueListenable: _bookController.activeOnScreen,
                  builder: (context, onScreen, _) => _JumpToReadingButton(
                    visible: !onScreen,
                    ka: ka,
                    onTap: _bookController.scrollToReading,
                  ),
                ),
              ),
            // The reader's own light — dimmer and warm wash — over the page
            // and its chrome alike, like a screen filter: both darken and
            // warm together, so text keeps its contrast against its own
            // background. Sheets and menus open above it at full strength,
            // and it never takes a touch.
            Positioned.fill(child: ReaderLightOverlay(settings: settings)),
            ReaderWellbeing(controller: _controller, settings: settings),
          ],
        ),
      ),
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
            ? SentenceFlashView(
                tokens: tokens,
                currentIndex: index,
                settings: settings,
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

  /// Surface-tap play/pause. Under the scrub lock, taps may only PAUSE —
  /// starting playback is reserved for the explicit play button, so a stray
  /// touch can't set the cursor moving.
  void _surfaceToggle() {
    if (_positionLocked && !_controller.isPlaying) return;
    Haptics.press();
    _controller.toggle();
  }

  void _setMode(ReaderMode mode, {KaChaowStyle? style}) {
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
      }
    } else if (!wasAudio) {
      _configureNowPlaying();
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
    setState(() => _normalFocus = !_normalFocus);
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
    final isNormal = s.readingMode == ReaderMode.normal;
    if (_controller.isPlaying) _controller.pause();
    showReaderMenu(
      context,
      ReaderMenuActions(
        onContents: _showContents,
        onSearch: _showSearch,
        onAppearance: () => showAppearanceSheet(context, readMode: isNormal),
        onToggleLineGuide: isNormal
            ? () => ref
                  .read(settingsProvider.notifier)
                  .update(
                    (x) => x.copyWith(lineGuideEnabled: !x.lineGuideEnabled),
                  )
            : null,
        lineGuideOn: s.lineGuideEnabled,
      ),
    );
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
      pageForChapter: _normalController.chapterPage,
      pageForToken: _normalController.tokenPage,
      onJump: _jumpTo,
    );
  }

  void _showSearch({String? query}) {
    if (_controller.isPlaying) _controller.pause();
    showSearchSheet(
      context,
      paragraphs: _paragraphs,
      chapters: _chapters,
      initialQuery: query ?? _highlightQuery ?? '',
      onJump: (hit, query) {
        setState(() => _highlightQuery = query);
        _jumpTo(hit.token);
      },
    );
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
    required this.width,
  });

  final double pixels;
  final int index;
  final double fontSize;
  final double lineHeight;
  final double margin;
  final bool justify;
  final ReadingFont font;
  final double width;
}

/// Fades and disables its child when [visible] is false (Focus Mode).
class _ChromeOverlay extends StatelessWidget {
  const _ChromeOverlay({
    required this.visible,
    required this.child,
    this.background,
  });

  final bool visible;
  final Widget child;

  /// An opaque backing (Read mode), so the bar never overlaps a line.
  final Color? background;

  @override
  Widget build(BuildContext context) {
    final bg = background;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: bg == null ? child : ColoredBox(color: bg, child: child),
      ),
    );
  }
}

/// A discreet, tappable signpost that a full-book view lives one swipe down.
class _BookHint extends StatelessWidget {
  const _BookHint({required this.ka, required this.onTap});

  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(context.icons.chevronDown, size: 18, color: ka.inkFaint),
            Text(
              AppLocalizations.of(context)!.swipeDownBook,
              style: ka.ui(size: 11).copyWith(color: ka.inkFaint),
            ),
          ],
        ),
      ),
    );
  }
}

/// A quiet, on-brand undo affordance that slides up when the cursor jumps.
class _UndoPill extends StatelessWidget {
  const _UndoPill({
    required this.visible,
    required this.ka,
    required this.onUndo,
  });

  final bool visible;
  final KaTheme ka;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 0.6),
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 200),
          child: Center(
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                decoration: BoxDecoration(
                  color: ka.surface,
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: ka.hairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(context.icons.history, size: 16, color: ka.inkMuted),
                    const SizedBox(width: 9),
                    Text(
                      AppLocalizations.of(context)!.jumpedPosition,
                      style: ka.ui(size: 13).copyWith(color: ka.ink),
                    ),
                    const SizedBox(width: 12),
                    Container(width: 1, height: 18, color: ka.hairline),
                    InkWell(
                      onTap: onUndo,
                      borderRadius: BorderRadius.circular(20),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          AppLocalizations.of(context)!.undo,
                          style: ka
                              .ui(size: 13, weight: FontWeight.w700)
                              .copyWith(color: ka.accent),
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
    );
  }
}

/// Floats in (Book mode) when you've scrolled away from the paragraph being
/// read; tapping snaps the page back to it.
class _JumpToReadingButton extends StatelessWidget {
  const _JumpToReadingButton({
    required this.visible,
    required this.ka,
    required this.onTap,
  });

  final bool visible;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 0.6),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(30),
              child: Container(
                padding: const EdgeInsets.fromLTRB(13, 9, 15, 9),
                decoration: BoxDecoration(
                  color: ka.accent,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: [
                    BoxShadow(
                      color: ka.accent.withValues(alpha: 0.3),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(context.icons.locate, size: 16, color: Colors.white),
                    const SizedBox(width: 7),
                    Text(
                      AppLocalizations.of(context)!.nowReading,
                      style: ka
                          .ui(size: 12.5, weight: FontWeight.w600)
                          .copyWith(color: Colors.white),
                    ),
                  ],
                ),
              ),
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
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(context.icons.error, color: ka.accent, size: 32),
            const SizedBox(height: 14),
            Text(
              l10n.readerDataMissing,
              style: ka.ui(size: 15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              '${l10n.readerReimport}\n$message',
              textAlign: TextAlign.center,
              style: ka.ui(size: 12.5).copyWith(color: ka.inkMuted),
            ),
            const SizedBox(height: 20),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ka.accent,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                Haptics.tap();
                _removeFromLibrary(context, ref);
              },
              child: Text(l10n.removeFromLibrary),
            ),
            const SizedBox(height: 4),
            TextButton(
              onPressed: () {
                Haptics.tap();
                Navigator.of(context).maybePop();
              },
              style: TextButton.styleFrom(foregroundColor: ka.inkMuted),
              child: Text(l10n.backToLibrary),
            ),
          ],
        ),
      ),
    );
  }
}

class AudioReaderView extends StatelessWidget {
  const AudioReaderView({
    super.key,
    required this.controller,
    required this.book,
  });

  final RsvpController controller;
  final Book book;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      // Audio keeps its chrome permanently visible, so the content column
      // must clear the top bar (56) and the tall transport stack (~200,
      // matching the jump-button clearance) instead of sitting under them.
      padding: const EdgeInsets.fromLTRB(24, 56, 24, 200),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Expanded(
            child: Center(
              child: Container(
                width: 200,
                height: 280,
                decoration: BoxDecoration(
                  color: ka.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ka.hairline, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.2),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                // The real cover (or the generated one) — same art as the
                // library grid, so the "album" is recognisably the book.
                child: BookCoverArt(
                  book: book,
                  radius: 14,
                  showProgress: false,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          ValueListenableBuilder<int>(
            valueListenable: controller.currentIndex,
            builder: (context, index, _) {
              if (controller.tokens.isEmpty) return const SizedBox.shrink();
              final tokens = controller.tokens;
              final at = index.clamp(0, tokens.length - 1);
              final currentToken = tokens[at];
              // Sentence bounds from the token's own position — it fires on
              // every narrated word, so it must not scan the whole book.
              final start = at - currentToken.indexInSentence;
              final end = (start + currentToken.sentenceLength).clamp(
                start + 1,
                tokens.length,
              );
              final sentenceTokens = tokens.sublist(start, end);

              return Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: ka.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: ka.hairline),
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.center,
                  children: [
                    for (final t in sentenceTokens)
                      Text(
                        t.text,
                        style: ka
                            .ui(
                              size: 16,
                              weight: identical(t, currentToken)
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                            )
                            .copyWith(
                              color: identical(t, currentToken)
                                  ? ka.accent
                                  : ka.inkMuted,
                            ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

/// Read mode's bottom bar: a scrubber through the whole book and a quiet
/// readout — page numbers once the book is paginated, the chapter title
/// while you drag.
class _ReadBottomBar extends StatefulWidget {
  const _ReadBottomBar({
    required this.controller,
    required this.status,
    required this.chapters,
    required this.ka,
    required this.onSeek,
  });

  final RsvpController controller;
  final ValueListenable<PageStatus?> status;
  final List<BookChapter> chapters;
  final KaTheme ka;
  final void Function(int token) onSeek;

  @override
  State<_ReadBottomBar> createState() => _ReadBottomBarState();
}

class _ReadBottomBarState extends State<_ReadBottomBar> {
  /// The scrubber's value while dragging (null when idle).
  double? _drag;

  int _tokenAt(double v) => ((widget.controller.length - 1) * v).round().clamp(
    0,
    math.max(0, widget.controller.length - 1),
  );

  String? _chapterTitleAt(int token) {
    final cs = widget.chapters;
    if (cs.isEmpty) return null;
    var lo = 0, hi = cs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (cs[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return cs[lo].title;
  }

  @override
  Widget build(BuildContext context) {
    final ka = widget.ka;
    final l10n = AppLocalizations.of(context)!;
    final c = widget.controller;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
      child: ValueListenableBuilder<PageStatus?>(
        valueListenable: widget.status,
        builder: (context, status, _) => ValueListenableBuilder<int>(
          valueListenable: c.currentIndex,
          builder: (context, index, _) {
            final value =
                _drag ??
                (c.length < 2 ? 0.0 : (index / (c.length - 1)).clamp(0.0, 1.0));
            final String left;
            final String? right;
            if (_drag != null) {
              left = '${(value * 100).round()}%';
              right = _chapterTitleAt(_tokenAt(value));
            } else {
              final page = status?.page;
              final last = status?.lastPage;
              final total = status?.totalPages;
              // A spread reads as its page range: "12–13 of 300".
              left = page == null || total == null
                  ? '${(value * 100).round()}%'
                  : last != null && last != page
                  ? l10n.rdPagesOfTotal(page, last, total)
                  : l10n.readerPageOfTotal(page, total);
              final leftInChapter = status?.pagesLeftInChapter;
              right = leftInChapter == null
                  ? _chapterTitleAt(index)
                  : leftInChapter == 0
                  ? l10n.readerLastPageInChapter
                  : l10n.readerPagesLeftInChapter(leftInChapter);
            }
            final caption = ka
                .ui(size: 11.5)
                .copyWith(
                  color: ka.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    activeTrackColor: ka.accent,
                    inactiveTrackColor: ka.hairline,
                    thumbColor: ka.accent,
                    overlayColor: ka.accent.withValues(alpha: 0.14),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 15,
                    ),
                  ),
                  child: Semantics(
                    label: l10n.readerScrubToPage,
                    child: Slider(
                      value: value,
                      onChangeStart: (v) => setState(() => _drag = v),
                      onChanged: (v) => setState(() => _drag = v),
                      onChangeEnd: (v) {
                        setState(() => _drag = null);
                        Haptics.tick();
                        widget.onSeek(_tokenAt(v));
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Text(left, style: caption),
                      const SizedBox(width: 12),
                      if (right != null)
                        Expanded(
                          child: Text(
                            right,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: caption,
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
    );
  }
}
