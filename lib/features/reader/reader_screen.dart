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
    _initAudio(settings);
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
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          children: [
            SafeArea(
              child: Column(
                children: [
                  ReaderTopBar(controller: _controller, book: widget.book),
                  Expanded(
                    child: ReaderGestureLayer(
                      controller: _controller,
                      onOpenCruise: _openCruise,
                      child: ValueListenableBuilder<int>(
                        valueListenable: _controller.currentIndex,
                        builder: (context, index, _) {
                          final tokens = _controller.tokens;
                          final token = tokens.isEmpty ? null : tokens[index];
                          final sentenceIndex = token?.sentenceIndex ?? 0;
                          return Column(
                            children: [
                              GhostContext(
                                tokens: tokens,
                                sentenceIndex: sentenceIndex,
                                settings: settings,
                                above: true,
                              ),
                              Expanded(
                                child: RepaintBoundary(
                                  child: CustomPaint(
                                    size: Size.infinite,
                                    painter: OrpWordPainter(
                                      token: token,
                                      settings: settings,
                                      ka: ka,
                                      axisFraction: kOrpAxisFraction,
                                    ),
                                  ),
                                ),
                              ),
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
                      ),
                    ),
                  ),
                  ReaderControls(controller: _controller),
                ],
              ),
            ),
            ReaderWellbeing(controller: _controller, settings: settings),
          ],
        ),
      ),
    );
  }

  void _openCruise() {
    final wasPlaying = _controller.isPlaying;
    if (wasPlaying) _controller.pause();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CruiseMode(
          controller: _controller,
          settings: ref.read(settingsProvider),
          title: widget.book.title,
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
