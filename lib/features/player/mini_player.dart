import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../audio/listen_media_bridge.dart' show ListenCommand;
import '../audio/listen_session.dart';
import '../library/cover_art.dart';
import '../library/cover_tone.dart';
import 'reader_dock.dart';

/// Shows the [MiniPlayer] while the dock holds a minimized reader, sliding
/// it in and out; nothing otherwise. Place it above the tab bar.
class DockedMiniPlayer extends StatelessWidget {
  const DockedMiniPlayer({super.key, this.dock});

  /// Defaults to [ReaderDock.instance].
  final ReaderDock? dock;

  @override
  Widget build(BuildContext context) {
    final d = dock ?? ReaderDock.instance;
    return ListenableBuilder(
      listenable: d,
      builder: (context, _) {
        final book = d.book;
        final show = d.showsMiniPlayer && book != null;
        final reduce = KaMotion.reduced(context);
        return AnimatedSwitcher(
          duration: reduce ? Duration.zero : KaMotion.base,
          switchInCurve: KaMotion.emphasized,
          switchOutCurve: KaMotion.exit,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.6),
                end: Offset.zero,
              ).animate(a),
              child: child,
            ),
          ),
          child: show
              ? MiniPlayer(
                  key: ValueKey(book.id),
                  book: book,
                  session: d.session,
                  onExpand: d.expand,
                  onStop: d.close,
                )
              : const SizedBox(width: double.infinity),
        );
      },
    );
  }
}

/// The floating mini-player: the book's cover, its title and where the
/// listening is, back 15 s, play / pause and stop, over a glass capsule
/// tinted with the cover's colour and a hairline of progress along its
/// foot. A tap (or a swipe up) opens the full player — the reader.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({
    super.key,
    required this.book,
    required this.session,
    required this.onExpand,
    required this.onStop,
  });

  final Book book;

  /// The docked reader's Listen session; null before the reader is up.
  final ListenSession? session;
  final VoidCallback onExpand;
  final VoidCallback onStop;

  /// The capsule's height.
  static const double height = 64;

  /// Space the mini-player takes above whatever it floats on.
  static const double clearance = height + 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final listening = ref.watch(
      settingsProvider.select((s) => s.readingMode == ReaderMode.audio),
    );
    final s = session;
    final controller = s?.controller;
    final listenable = controller == null
        ? null
        : Listenable.merge([controller, controller.currentIndex]);

    Widget build(BuildContext context) {
      final playing = listening && (controller?.isPlaying ?? false);
      final progress = controller == null || controller.length < 2
          ? (book.tokenCount < 2
                ? 0.0
                : book.currentToken / (book.tokenCount - 1))
          : controller.index / (controller.length - 1);
      final percent = (progress * 100).floor().clamp(0, 100);
      final chapter = listening && s != null && s.isActive
          ? s.snapshot().chapterTitle
          : '';
      final subtitle = !listening
          ? l10n.uxBackToBook
          : chapter.isNotEmpty
          ? chapter
          : playing
          ? (book.author.isNotEmpty
                ? book.author
                : l10n.uxPercentListened(percent))
          : l10n.uxPaused;

      void command(ListenCommand c) {
        if (s == null || !s.isActive) return;
        Haptics.press();
        s.handle(c);
      }

      return CoverToneBuilder(
        book: book,
        builder: (context, tone) {
          final wash = CoverTone.stage(tone, ka);
          return Semantics(
            container: true,
            label: l10n.uxNowPlaying(book.title),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) < -200) {
                  Haptics.tap();
                  onExpand();
                }
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(KaRadius.lg),
                  boxShadow: KaShadows.float(ka),
                ),
                child: KaGlass(
                  borderRadius: BorderRadius.circular(KaRadius.lg),
                  tint: Color.alphaBlend(
                    wash.withValues(alpha: ka.isDark ? 0.55 : 0.35),
                    ka.surfaceRaised,
                  ),
                  opacity: ka.isDark ? 0.82 : 0.86,
                  child: SizedBox(
                    height: height,
                    child: Stack(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: KaPressable(
                                onTap: () {
                                  Haptics.tap();
                                  onExpand();
                                },
                                pressedScale: 0.98,
                                semanticLabel: l10n.uxOpenPlayer,
                                hoverColor: Colors.transparent,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    10,
                                    7,
                                    4,
                                    9,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 32,
                                        height: 48,
                                        child: BookCoverArt(
                                          book: book,
                                          radius: 3,
                                          elevation: 0.5,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ExcludeSemantics(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                book.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textScaler: _scaler(context),
                                                style: ka.ui(
                                                  size: 14.5,
                                                  weight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitle,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textScaler: _scaler(context),
                                                style: ka.ui(
                                                  size: 12.5,
                                                  color: ka.inkMuted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (listening) ...[
                              if (MediaQuery.sizeOf(context).width >= 340)
                                KaIconButton(
                                  icon: context.icons.skipBack,
                                  tooltip: l10n.au4SkipBack,
                                  filled: false,
                                  size: 36,
                                  iconSize: 20,
                                  onPressed: () =>
                                      command(ListenCommand.skipBackward),
                                ),
                              _PlayPause(
                                playing: playing,
                                tooltip: playing ? l10n.au4Pause : l10n.au4Play,
                                onPressed: () => command(ListenCommand.toggle),
                              ),
                            ],
                            KaIconButton(
                              icon: context.icons.close,
                              glyph: const KaMark.close(size: 15),
                              tooltip: l10n.uxStopListening,
                              filled: false,
                              size: 32,
                              iconSize: 16,
                              color: ka.inkMuted,
                              onPressed: () {
                                Haptics.tap();
                                onStop();
                              },
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                        // Progress: a hairline along the foot.
                        Positioned(
                          left: 18,
                          right: 18,
                          bottom: 0,
                          child: ExcludeSemantics(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(1),
                              child: SizedBox(
                                height: 2,
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: ColoredBox(
                                        color: ka.ink.withValues(alpha: 0.1),
                                      ),
                                    ),
                                    FractionallySizedBox(
                                      widthFactor: progress.clamp(0.0, 1.0),
                                      child: ColoredBox(color: ka.accent),
                                    ),
                                  ],
                                ),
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
          );
        },
      );
    }

    if (listenable == null) return build(context);
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) => build(context),
    );
  }

  /// The capsule has a fixed height: its text grows a little with large
  /// type (the full title is announced by the screen reader).
  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25);
}

class _PlayPause extends StatelessWidget {
  const _PlayPause({
    required this.playing,
    required this.tooltip,
    required this.onPressed,
  });

  final bool playing;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      onTap: onPressed,
      haptic: false,
      pressedScale: 0.88,
      tooltip: tooltip,
      semanticLabel: tooltip,
      hoverColor: Colors.transparent,
      child: SizedBox(
        width: KaA11y.minTarget(context),
        height: KaA11y.minTarget(context),
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: ka.ink, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: KaMotion.duration(context, KaMotion.quick),
              transitionBuilder: (child, a) =>
                  ScaleTransition(scale: a, child: child),
              child: Icon(
                playing ? context.icons.pause : context.icons.play,
                key: ValueKey(playing),
                size: 19,
                color: ka.canvas,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
