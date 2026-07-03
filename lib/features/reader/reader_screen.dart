import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/library_repository.dart';
import '../../engine/audio/sonic_engine.dart';
import '../../engine/rsvp_controller.dart';
import '../../engine/rsvp_ticker.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'cruise_mode.dart';
import 'ghost_context.dart';
import 'orp_word_painter.dart';
import 'reader_chrome.dart';
import 'reader_gesture_layer.dart';
import 'reader_wellbeing.dart';
import 'sentence_flash_view.dart';
import 'sentence_meter.dart';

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
            return _ReaderError(message: '${snapshot.error}');
          }
          if (!snapshot.hasData) {
            return Center(child: CircularProgressIndicator(color: ka.accent));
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
    with SingleTickerProviderStateMixin {
  late final RsvpController _controller;
  final SonicEngine _sonic = SonicEngine();
  // Captured in initState so dispose() never touches `ref` after unmount.
  late final LibraryRepository _library;

  /// Manual scrub lock (position gestures also lock automatically while
  /// playing). When on, a stray swipe can't move the reading cursor.
  bool _positionLocked = false;
  bool _bookAutoOpened = false;

  @override
  void initState() {
    super.initState();
    _library = ref.read(libraryRepositoryProvider);
    final settings = ref.read(settingsProvider);
    _controller = RsvpController(
      tokens: widget.tokens,
      settings: settings,
      startIndex: widget.book.currentToken,
      tickerFactory: (onTick) => FlutterRsvpTicker(this, onTick),
    );
    _controller.currentIndex.addListener(_onAdvance);
    // Rebuild chrome (Focus Mode, gesture lock) on play/pause.
    _controller.addListener(_onPlaybackChanged);
    _initAudio(settings);
  }

  void _onPlaybackChanged() {
    if (mounted) setState(() {});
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
    if (settings.clicksEnabled && _controller.isPlaying) {
      _sonic.click(settings.clickPitch);
    }
    // Persist every ~40 tokens (and always on dispose) to limit writes.
    if ((i - _lastPersisted).abs() >= 40) {
      _lastPersisted = i;
      _library.savePosition(widget.book.id, i);
    }
  }

  @override
  void dispose() {
    _library.savePosition(widget.book.id, _controller.index);
    _controller.removeListener(_onPlaybackChanged);
    _controller.currentIndex.removeListener(_onAdvance);
    _sonic.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Live-apply settings changes to the running engine and audio bed.
    ref.listen(settingsProvider, (_, next) {
      _controller.updateSettings(next);
      _sonic.setNoise(next.noiseType, next.noiseVolume);
    });
    final settings = ref.watch(settingsProvider);
    final ka = KaTheme.of(context);
    final step = settings.wpmStep;

    final playing = _controller.isPlaying;
    final focus = playing && settings.focusModeOnPlay;
    final chromeVisible = !focus;
    // Position gestures lock while playing (Focus Mode) or when the manual
    // lock is on — a stray swipe then can't move the cursor.
    final positionGesturesEnabled = !playing && !_positionLocked;

    // Book·Guided lives in its own top-down route; open it once on entry
    // and whenever the user switches into it.
    if (settings.readingMode == ReaderMode.bookGuided) {
      if (!_bookAutoOpened) {
        _bookAutoOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openBook();
        });
      }
    } else {
      _bookAutoOpened = false;
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): _controller.toggle,
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _controller.adjustWpm(step),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _controller.adjustWpm(-step),
        const SingleActivator(LogicalKeyboardKey.arrowLeft):
            _controller.rewindSentence,
        const SingleActivator(LogicalKeyboardKey.arrowRight):
            _controller.skipSentence,
        const SingleActivator(LogicalKeyboardKey.keyL): _toggleLock,
        const SingleActivator(LogicalKeyboardKey.keyB): _openBook,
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
            // Base layer: the whole screen is the gesture surface, so tap /
            // swipe works anywhere.
            Positioned.fill(
              child: ReaderGestureLayer(
                controller: _controller,
                onOpenBook: _openBook,
                positionGesturesEnabled: positionGesturesEnabled,
                onPositionJump: _showUndo,
                child: SafeArea(child: _buildStage(settings, ka, focus)),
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
                    onOpenBook: _openBook,
                    readingMode: settings.readingMode,
                    onChangeMode: _setMode,
                  ),
                ),
              ),
            ),
            // Bottom chrome — swipe-down hint + controls, fades in Focus Mode.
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
                      _BookHint(ka: ka, onTap: _openBook),
                      ReaderControls(controller: _controller),
                    ],
                  ),
                ),
              ),
            ),
            ReaderWellbeing(controller: _controller, settings: settings),
          ],
        ),
      ),
    );
  }

  /// The reading canvas for the current mode. In Focus Mode only the word
  /// (or sentence) remains — no meter, ghost lines, or hint.
  Widget _buildStage(AppSettings settings, KaTheme ka, bool focus) {
    if (settings.readingMode == ReaderMode.bookGuided) {
      return _BookPlaceholder(ka: ka, onOpen: _openBook);
    }
    return ValueListenableBuilder<int>(
      valueListenable: _controller.currentIndex,
      builder: (context, index, _) {
        final tokens = _controller.tokens;
        final token = tokens.isEmpty ? null : tokens[index];
        final sentenceIndex = token?.sentenceIndex ?? 0;
        final Widget center = settings.readingMode == ReaderMode.flashSentence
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
        if (focus) return center;
        return Column(
          children: [
            GhostContext(
              tokens: tokens,
              sentenceIndex: sentenceIndex,
              settings: settings,
              above: true,
            ),
            Expanded(child: center),
            SentenceMeter(
              position: token?.indexInSentence ?? 0,
              length: token?.sentenceLength ?? 1,
            ),
            GhostContext(
              tokens: tokens,
              sentenceIndex: sentenceIndex,
              settings: settings,
              above: false,
            ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  void _toggleLock() => setState(() => _positionLocked = !_positionLocked);

  void _setMode(ReaderMode mode) => ref
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(readingMode: mode));

  void _openBook() {
    if (_controller.isPlaying) _controller.pause();
    Navigator.of(context).push(
      openBookViewRoute(controller: _controller, title: widget.book.title),
    );
  }

  void _showUndo(int previousIndex) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Moved'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _controller.seekTo(previousIndex),
        ),
      ),
    );
  }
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
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: ka.inkFaint,
            ),
            Text(
              'Swipe down · Book',
              style: ka.ui(size: 11).copyWith(color: ka.inkFaint),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown on the reading canvas while Book·Guided mode is selected (the guided
/// view itself is a pushed route); lets the reader reopen it.
class _BookPlaceholder extends StatelessWidget {
  const _BookPlaceholder({required this.ka, required this.onOpen});

  final KaTheme ka;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: TextButton.icon(
        onPressed: onOpen,
        icon: Icon(Icons.menu_book_rounded, color: ka.accent),
        label: Text(
          'Open Book view',
          style: ka.ui(size: 15, weight: FontWeight.w500).copyWith(
            color: ka.inkMuted,
          ),
        ),
      ),
    );
  }
}

class _ReaderError extends StatelessWidget {
  const _ReaderError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, color: ka.accent, size: 32),
            const SizedBox(height: 14),
            Text(
              'This book could not be opened.',
              style: ka.ui(size: 15, weight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: ka.ui(size: 12.5).copyWith(color: ka.inkMuted),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: () => Navigator.of(context).maybePop(),
              child: const Text('Back to library'),
            ),
          ],
        ),
      ),
    );
  }
}
