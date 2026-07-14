import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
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
import 'cruise_mode.dart';
import 'normal_book_view.dart';
import 'orp_word_painter.dart';
import 'reader_chrome.dart';
import 'reader_context.dart';
import 'reader_gesture_layer.dart';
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
            return _ReaderError(book: widget.book, message: '${snapshot.error}');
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
  // For TTS audio mode:
  StreamSubscription? _ttsWordSub;
  StreamSubscription? _ttsFinishSub;
  StreamSubscription? _ttsErrorSub;
  StreamSubscription? _ttsRemoteSub;
  StreamSubscription? _ttsInterruptSub;
  SpokenSentence? _currentSpokenSentence;
  bool _speakingSentence = false;
  int _ttsRequestSerial = 0;
  int? _activeTtsRequestId;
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

  /// Paragraph slices are pure derivations of the immutable token list —
  /// built once per reader session and shared by both book surfaces.
  /// Rebuilding every paragraph string on each mode switch was a visible
  /// CPU spike on real-size books.
  late final List<ParagraphSlice> _paragraphs = ReaderContext.paragraphs(
    widget.tokens,
  );

  /// Last known book-surface scroll spot, shared by the Normal and Guided
  /// views (their paragraph layout is pixel-identical) so a mode switch
  /// stays visually put instead of re-deriving the position from the cursor.
  _BookScroll? _bookScroll;

  void _saveBookScroll(double pixels, int index) {
    final s = ref.read(settingsProvider);
    _bookScroll = _BookScroll(
      pixels: pixels,
      index: index,
      fontSize: s.readingFontSize,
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
    if (b.fontSize != s.readingFontSize || b.font != s.readingFont) {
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
    final settings = ref.read(settingsProvider);
    if (settings.readingMode == ReaderMode.audio) {
      if (_controller.isPlaying) {
        _startTtsSpeech();
      } else {
        _stopTtsSpeech();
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

    _ttsWordSub = service.onWordBoundary.listen((wb) {
      final settings = ref.read(settingsProvider);
      if (settings.readingMode != ReaderMode.audio || !_controller.isPlaying) return;
      if (wb.requestId != _activeTtsRequestId) return;
      final spoken = _currentSpokenSentence;
      if (spoken != null) {
        final globalIndex = spoken.findTokenIndexForCharOffset(wb.start);
        _controller.seekTo(globalIndex);
      }
    });

    _ttsFinishSub = service.onFinish.listen((requestId) {
      final settings = ref.read(settingsProvider);
      if (settings.readingMode != ReaderMode.audio || !_controller.isPlaying) return;
      if (requestId != _activeTtsRequestId) return;

      _speakingSentence = false;
      _currentSpokenSentence = null;
      _activeTtsRequestId = null;

      // Advance to next sentence!
      final currentToken = _controller.currentToken;
      if (currentToken != null) {
        final nextIndex = _controller.index + (currentToken.sentenceLength - currentToken.indexInSentence);
        if (nextIndex < _controller.length) {
          _controller.seekTo(nextIndex);
          _startTtsSpeech();
        } else {
          // Finished the book!
          _controller.pause();
          setState(() {
            _controller.seekTo(_controller.length - 1);
          });
        }
      }
    });

    _ttsErrorSub = service.onError.listen((err) {
      _invalidateTtsRequest();
      _controller.pause();
    });

    // Lock-screen / headset transport (iOS Now Playing).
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
          unawaited(_restartTtsAt(_controller.skipSentence));
        case 'previous':
          unawaited(_restartTtsAt(_controller.rewindSentence));
      }
    });

    // Calls/Siri: pause on interruption, resume when iOS says it's fine.
    _ttsInterruptSub = service.onInterruption.listen((interruption) {
      if (ref.read(settingsProvider).readingMode != ReaderMode.audio) return;
      if (interruption.began) {
        _invalidateTtsRequest();
        _controller.pause();
      } else if (interruption.shouldResume) {
        _controller.play();
      }
    });
  }

  void _startTtsSpeech() async {
    if (_speakingSentence) return;
    final token = _controller.currentToken;
    if (token == null) return;

    final requestId = ++_ttsRequestSerial;
    _activeTtsRequestId = requestId;
    _speakingSentence = true;

    final sentenceIndex = token.sentenceIndex;
    final spoken = SpokenSentence.build(_controller.tokens, sentenceIndex);
    _currentSpokenSentence = spoken;

    final settings = ref.read(settingsProvider);
    final rate = settings.targetWpm / 350.0;
    final tts = ref.read(ttsNotifierProvider.notifier);

    final locale = settings.localeCode;
    await tts.setLanguage(locale);
    if (_activeTtsRequestId != requestId || !_controller.isPlaying) return;

    final didSpeak = await tts.speak(
      text: spoken.text,
      language: locale,
      rate: rate.clamp(0.1, 2.5),
      requestId: requestId,
    );

    if (!didSpeak && _activeTtsRequestId == requestId) {
      _invalidateTtsRequest();
      _controller.pause();
    }
  }

  void _invalidateTtsRequest() {
    _ttsRequestSerial++;
    _activeTtsRequestId = null;
    _speakingSentence = false;
    _currentSpokenSentence = null;
  }

  void _stopTtsSpeech() {
    ref.read(ttsNotifierProvider.notifier).stop();
    _invalidateTtsRequest();
  }

  Future<void> _restartTtsAt(VoidCallback seek) async {
    final wasPlaying = _controller.isPlaying;
    if (wasPlaying) {
      await ref.read(ttsNotifierProvider.notifier).stop();
      _invalidateTtsRequest();
    }
    seek();
    if (wasPlaying) _startTtsSpeech();
  }

  void _persistUserSettings(AppSettings s) {
    if (mounted) ref.read(settingsProvider.notifier).update((_) => s);
  }

  Future<void> _initAudio(AppSettings settings) async {
    await _sonic.ensureInitialized();
    if (!mounted) return;
    await _sonic.setNoise(settings.noiseType, settings.noiseVolume);
  }

  int _lastPersisted = -1;
  void _onAdvance() {
    final i = _controller.index;
    // A transition click on each played word (not on scrubbing).
    final settings = ref.read(settingsProvider);
    if (_controller.isPlaying) {
      // Engine advances (not scrubs) count as words read.
      _recorder.onWordAdvanced();
      if (settings.clicksEnabled) _sonic.click(settings.clickPitch);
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
    _recorder.dispose();
    _library.savePosition(widget.book.id, _controller.index);
    _controller.removeListener(_onPlaybackChanged);
    _controller.currentIndex.removeListener(_onAdvance);
    _sonic.dispose();
    _controller.dispose();
    _ttsWordSub?.cancel();
    _ttsFinishSub?.cancel();
    _ttsErrorSub?.cancel();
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
      _sonic.setNoise(next.noiseType, next.noiseVolume);
      if (next.readingMode == ReaderMode.audio) {
        ref.read(ttsNotifierProvider.notifier).setSpeechRate(next.targetWpm / 350.0);
      }
    });
    final settings = ref.watch(settingsProvider);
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
    final Widget base = isNormal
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
                onSurfaceTap: () {
                  Haptics.tap();
                  _recorder.touch();
                  setState(() => _normalFocus = !_normalFocus);
                },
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
            child: AudioReaderView(
              controller: _controller,
              book: widget.book,
            ),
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
                    isNormal || isBook ? 'page' : (isAudio ? 'audio' : 'flash'),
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
                child: SafeArea(
                  bottom: false,
                  child: ReaderTopBar(
                    controller: _controller,
                    book: widget.book,
                    positionLocked: _positionLocked,
                    onToggleLock: _toggleLock,
                    readingMode: settings.readingMode,
                    kaChaowStyle: settings.kaChaowStyle,
                    onChangeMode: _setMode,
                    onShowBookmarks: isNormal ? _showBookmarks : null,
                  ),
                ),
              ),
            ),
            // Bottom chrome — swipe-down hint (flash only) + controls.
            // Normal mode is self-paced: no play/scrub/WPM controls at all.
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
    final wasAudio =
        ref.read(settingsProvider).readingMode == ReaderMode.audio;
    if (mode != ReaderMode.audio) {
      _sleepTimer.cancel();
      if (wasAudio) {
        // Otherwise speech would keep narrating over the new surface.
        _stopTtsSpeech();
        _tts.clearNowPlaying();
      }
    } else if (!wasAudio) {
      _configureNowPlaying();
    }
    // Entering or leaving Normal always starts with the chrome shown.
    _normalFocus = false;
    ref.read(settingsProvider.notifier).update(
      (s) => s.copyWith(
        readingMode: mode,
        kaChaowStyle: style ?? s.kaChaowStyle,
      ),
    );
  }

  void _showBookmarks() => showBookmarksSheet(
    context,
    bookId: widget.book.id,
    onJump: _normalController.revealToken,
  );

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
    required this.font,
    required this.width,
  });

  final double pixels;
  final int index;
  final double fontSize;
  final ReadingFont font;
  final double width;
}

/// Fades and disables its child when [visible] is false (Focus Mode).
class _ChromeOverlay extends StatelessWidget {
  const _ChromeOverlay({required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        child: child,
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
            Icon(
              context.icons.chevronDown,
              size: 18,
              color: ka.inkFaint,
            ),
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
                          style: ka.ui(size: 13, weight: FontWeight.w700)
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
                    Icon(
                      context.icons.locate,
                      size: 16,
                      color: Colors.white,
                    ),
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

class SpokenSentence {
  final String text;
  final List<int> tokenIndices;
  final List<int> charStartOffsets;
  final List<int> charEndOffsets;

  SpokenSentence({
    required this.text,
    required this.tokenIndices,
    required this.charStartOffsets,
    required this.charEndOffsets,
  });

  /// Builds the sentence around [anchorIndex] (a token inside it). Sentences
  /// are contiguous in the stream, so this walks outward from the anchor
  /// instead of scanning the whole book — this runs once per spoken
  /// sentence, and books are large.
  factory SpokenSentence.build(List<Token> allTokens, int anchorIndex) {
    final anchor = anchorIndex.clamp(0, allTokens.length - 1);
    final sentenceIndex = allTokens[anchor].sentenceIndex;
    var first = anchor;
    while (first > 0 && allTokens[first - 1].sentenceIndex == sentenceIndex) {
      first--;
    }
    var last = anchor;
    while (last < allTokens.length - 1 &&
        allTokens[last + 1].sentenceIndex == sentenceIndex) {
      last++;
    }
    final sentenceTokens = <Token>[
      for (var i = first; i <= last; i++) allTokens[i],
    ];
    final sentenceGlobalIndices = <int>[for (var i = first; i <= last; i++) i];

    final buffer = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];

    for (int i = 0; i < sentenceTokens.length; i++) {
      if (i > 0) buffer.write(' ');
      final start = buffer.length;
      buffer.write(sentenceTokens[i].text);
      final end = buffer.length;
      starts.add(start);
      ends.add(end);
    }

    return SpokenSentence(
      text: buffer.toString(),
      tokenIndices: sentenceGlobalIndices,
      charStartOffsets: starts,
      charEndOffsets: ends,
    );
  }

  int findTokenIndexForCharOffset(int offset) {
    for (int i = 0; i < charStartOffsets.length; i++) {
      if (offset >= charStartOffsets[i] && offset <= charEndOffsets[i]) {
        return tokenIndices[i];
      }
    }
    if (tokenIndices.isEmpty) return 0;
    for (int i = 0; i < charStartOffsets.length; i++) {
      if (offset < charStartOffsets[i]) {
        return tokenIndices[i];
      }
    }
    return tokenIndices.last;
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
              final currentToken = controller.tokens[index.clamp(0, controller.tokens.length - 1)];
              final sentenceIndex = currentToken.sentenceIndex;
              final sentenceTokens = controller.tokens
                  .where((t) => t.sentenceIndex == sentenceIndex)
                  .toList();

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
                        style: ka.ui(
                          size: 16,
                          weight: t == currentToken
                              ? FontWeight.w700
                              : FontWeight.w400,
                        ).copyWith(
                          color: t == currentToken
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
