import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'book_paragraph.dart';
import 'book_typography.dart';
import 'reader_context.dart';

/// The full-book "guided" reading surface, rendered inline in the reader so
/// it shares the reader's live ticker (a pushed route would mute the
/// TickerProvider and freeze playback). The page is laid out as scrollable
/// paragraphs; while playing, a moving highlight (word or sentence) follows
/// the pace and the list auto-scrolls to keep it in view. Tapping a paragraph
/// moves the cursor there (with an undo).
/// Bridges the guided book list and its host: lets the reader render the
/// "jump to reading" button *above* its own chrome (so it isn't occluded by
/// the controls) while the scroll logic stays inside [GuidedBookView].
class BookViewController {
  /// True while the paragraph being read is on screen.
  final ValueNotifier<bool> activeOnScreen = ValueNotifier<bool>(true);

  VoidCallback? _scrollToReading;

  void scrollToReading() => _scrollToReading?.call();

  void dispose() => activeOnScreen.dispose();
}

class GuidedBookView extends ConsumerStatefulWidget {
  const GuidedBookView({
    super.key,
    required this.controller,
    this.bookController,
    this.playing = false,
    this.positionLocked = false,
    this.paragraphs,
    this.onSurfaceTap,
    this.onJump,
    this.initialOffset,
    this.onScrollState,
  });

  final RsvpController controller;

  /// Optional bridge exposing scroll-to-reading + on-screen state to the host.
  final BookViewController? bookController;

  /// While playing (Focus Mode), a tap anywhere on the page pauses instead of
  /// seeking, so the reader can stop without hunting for a hidden control.
  final bool playing;

  /// The reader's scrub lock: when on, paragraph taps must not move the
  /// cursor (the lock protects position, not transport).
  final bool positionLocked;

  /// Pre-computed paragraph slices, shared across mode switches so entering
  /// this view never re-derives the whole book. Null → computed locally.
  final List<ParagraphSlice>? paragraphs;
  final VoidCallback? onSurfaceTap;

  /// A scroll offset to open at, carried over from the other book surface
  /// (their layouts are pixel-identical). Null → reveal the cursor instead.
  final double? initialOffset;

  /// Reports the live scroll offset and the cursor it belongs to, so the
  /// host can hand the spot to the next book surface on a mode switch.
  final void Function(double pixels, int index)? onScrollState;

  /// Fired with the pre-seek index when a paragraph tap moves the cursor, so
  /// the host can offer an undo.
  final void Function(int previousIndex)? onJump;

  @override
  ConsumerState<GuidedBookView> createState() => _GuidedBookViewState();
}

class _GuidedBookViewState extends ConsumerState<GuidedBookView> {
  late final List<ParagraphSlice> _paragraphs;
  late final ScrollController _scroll;
  final GlobalKey _activeKey = GlobalKey();
  int _lastActivePara = -1;

  RsvpController get _c => widget.controller;
  List<Token> get _tokens => _c.tokens;

  /// False while the cold-entry reveal loop is still converging; the list is
  /// kept invisible until then so its jumps never show.
  bool _settled = false;

  @override
  void initState() {
    super.initState();
    _paragraphs = widget.paragraphs ?? ReaderContext.paragraphs(_tokens);
    // keepScrollOffset: false — the route's PageStorage would otherwise
    // override the seeded offset with a stale one on repeat mode entries.
    _scroll =
        ScrollController(
            initialScrollOffset: widget.initialOffset ?? 0,
            keepScrollOffset: false,
          )
          ..addListener(_updateVisibility)
          ..addListener(_reportScroll);
    _settled = widget.initialOffset != null;
    _c.currentIndex.addListener(_onAdvance);
    _lastActivePara = _activeParaIndex();
    widget.bookController?._scrollToReading = () => _scrollToActive();
    // A stale off-screen value from a previous Book session would flash the
    // "jump to reading" button before the post-frame recompute below runs.
    widget.bookController?.activeOnScreen.value = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (widget.initialOffset != null) {
        // The other surface's bottom padding differs, so an offset from the
        // very end of the book can exceed this list's extent — clamp before
        // the bouncing physics turn it into a visible settle.
        final pos = _scroll.position;
        if (pos.pixels > pos.maxScrollExtent) {
          _scroll.jumpTo(pos.maxScrollExtent);
        }
        _updateVisibility();
      } else {
        _scrollToActive(animate: false);
      }
    });
  }

  void _reportScroll() {
    if (!_scroll.hasClients) return;
    widget.onScrollState?.call(_scroll.position.pixels, _c.index);
  }

  void _finishSettling() {
    if (!_settled && mounted) {
      setState(() => _settled = true);
      // Recompute the jump-button state once, now that the reveal is done.
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateVisibility());
    }
  }

  @override
  void didUpdateWidget(GuidedBookView old) {
    super.didUpdateWidget(old);
    if (widget.bookController != old.bookController) {
      widget.bookController?._scrollToReading = () => _scrollToActive();
    }
    // Pressing play from a scrolled-away spot snaps back to the reading
    // position so playback resumes where the cursor actually is.
    if (widget.playing && !old.playing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
    }
  }

  void _updateVisibility() {
    // Mid-reveal geometry is transient — don't let it flash the jump button;
    // _finishSettling runs one recompute when the reveal lands.
    if (!_settled) return;
    widget.bookController?.activeOnScreen.value = _computeActiveOnScreen();
  }

  /// True when the active paragraph's tile overlaps the visible viewport.
  bool _computeActiveOnScreen() {
    final ctx = _activeKey.currentContext;
    if (ctx == null) return false; // not even built → off screen
    final box = ctx.findRenderObject() as RenderBox?;
    final self = context.findRenderObject() as RenderBox?;
    if (box == null || self == null || !box.attached || !self.attached) {
      return true;
    }
    final top = box.localToGlobal(Offset.zero, ancestor: self).dy;
    final bottom = top + box.size.height;
    final viewportHeight = self.size.height;
    return bottom > 72 && top < viewportHeight - 48;
  }

  int _activeParaIndex() {
    return ReaderContext.paragraphIndexFor(_paragraphs, _c.index);
  }

  void _onAdvance() {
    if (!mounted) return;
    // Keep the saved scroll spot paired with the cursor it belongs to —
    // playback advances and paused scrubs both move the index.
    _reportScroll();
    final para = _activeParaIndex();
    if (para == _lastActivePara) return;
    _lastActivePara = para;
    // Only follow along while playing, so a reader browsing by hand isn't
    // yanked around.
    if (_c.isPlaying) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToActive());
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateVisibility());
    }
  }

  void _scrollToActive({bool animate = true}) =>
      _revealActive(animate: animate, attempts: 40);

  /// Scrolls the active paragraph into view. When it's far outside the built
  /// range, a single fraction estimate can miss (paragraphs vary in height),
  /// so this jumps toward the target and retries frame-by-frame — nudging a
  /// full page in the right direction if the estimate stalls — until the
  /// paragraph lays out, then eases it to its resting spot. Converges even
  /// from the very end of a long book.
  void _revealActive({
    required bool animate,
    required int attempts,
    double stallStride = 1,
  }) {
    if (!mounted) return;
    if (!_scroll.hasClients || _paragraphs.isEmpty) {
      _finishSettling();
      return;
    }
    final ctx = _activeKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
        curve: Curves.easeOut,
      );
      _finishSettling();
      return;
    }
    if (attempts <= 0) {
      _finishSettling();
      return;
    }

    final pos = _scroll.position;
    final max = pos.maxScrollExtent;
    final count = _paragraphs.length;
    final targetIndex = _activeParaIndex();
    var target = ((targetIndex / count) * max).clamp(0.0, max);
    var nextStride = 1.0;
    // If the fraction estimate isn't moving us but the paragraph still isn't
    // built, the estimate is systematically wrong (paragraph heights vary) —
    // stride toward the target in GROWING viewport leaps so one pass always
    // converges, however far off the estimate was. A fixed one-page step
    // used to run out of attempts and strand the reveal short.
    if ((target - pos.pixels).abs() < 2) {
      final avgExtent = count > 0 ? max / count : 0;
      final approxIndex = avgExtent > 0 ? pos.pixels / avgExtent : 0;
      final dir = targetIndex >= approxIndex ? 1 : -1;
      target = (pos.pixels + dir * pos.viewportDimension * stallStride).clamp(
        0.0,
        max,
      );
      nextStride = stallStride >= 16 ? 16.0 : stallStride * 2;
    }
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealActive(
        animate: animate,
        attempts: attempts - 1,
        stallStride: nextStride,
      ),
    );
  }

  @override
  void dispose() {
    _c.currentIndex.removeListener(_onAdvance);
    widget.bookController?._scrollToReading = null;
    _scroll.removeListener(_updateVisibility);
    _scroll.removeListener(_reportScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _seekTo(int index) {
    final from = _c.index;
    _c.seekTo(index);
    if (from != index) {
      Haptics.tick();
      widget.onJump?.call(from);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final settings = ref.watch(settingsProvider);
    return ValueListenableBuilder<int>(
      valueListenable: _c.currentIndex,
      builder: (context, currentIndex, _) {
        final activePara = _activeParaIndex();
        final list = ListView.builder(
          controller: _scroll,
          // Build a bit beyond the viewport so a jump-to-reading lands on a
          // laid-out paragraph instead of an empty gap.
          scrollCacheExtent: const ScrollCacheExtent.pixels(800),
          // Top pad clears the top bar when it's showing; a little bottom pad
          // keeps the last lines above the controls. Horizontal inset matches
          // the Read surface exactly so a mode switch never reflows the page.
          padding: EdgeInsets.fromLTRB(
            bookListInset(settings),
            56,
            bookListInset(settings),
            150,
          ),
          itemCount: _paragraphs.length,
          itemBuilder: (context, i) {
            final para = _paragraphs[i];
            final isActive = i == activePara;
            return _ParagraphTile(
              key: isActive ? _activeKey : null,
              slice: para,
              previous: i > 0 ? _paragraphs[i - 1] : null,
              next: i + 1 < _paragraphs.length ? _paragraphs[i + 1] : null,
              tokens: _tokens,
              settings: settings,
              granularity: settings.bookGranularity,
              currentIndex: currentIndex,
              isActive: isActive,
              ka: ka,
              // While playing, taps pause (handled by the surface below);
              // paragraph seeking is a paused-only action — and the scrub
              // lock freezes it entirely.
              onTap: widget.playing || widget.positionLocked
                  ? null
                  : () => _seekTo(para.startToken),
            );
          },
        );
        // A translucent tap layer under the list toggles play/pause without
        // blocking scroll drags or paused paragraph taps. The "jump to
        // reading" button is rendered by the host above its chrome.
        // Opacity (not Visibility): the reveal loop needs the list laid out
        // while it converges; it just must not be seen jumping.
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onSurfaceTap,
          child: AnimatedOpacity(
            opacity: _settled ? 1 : 0,
            duration: const Duration(milliseconds: 140),
            child: list,
          ),
        );
      },
    );
  }
}

/// One paragraph of the guided view. Built from the same pieces as the
/// scroll view's tile ([BookParagraphText], [bookTileMargin], the ornament
/// band), so the two lists lay out pixel-identically and a scroll offset
/// hands over between them exactly.
class _ParagraphTile extends StatelessWidget {
  const _ParagraphTile({
    super.key,
    required this.slice,
    required this.previous,
    required this.next,
    required this.tokens,
    required this.settings,
    required this.granularity,
    required this.currentIndex,
    required this.isActive,
    required this.ka,
    required this.onTap,
  });

  final ParagraphSlice slice;
  final ParagraphSlice? previous;
  final ParagraphSlice? next;
  final List<Token> tokens;
  final AppSettings settings;
  final HighlightGranularity granularity;
  final int currentIndex;
  final bool isActive;
  final KaTheme ka;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final baseColor = isActive ? ka.readerInk : ka.inkMuted;

    // The active paragraph renders per-token so the pace cursor can be lit.
    // Only the COLOUR changes on the active word — never the weight — so the
    // paragraph never reflows as the highlight moves.
    TextStyle Function(TextStyle, int)? styleOf;
    if (isActive && !slice.isHeading) {
      final activeSentence =
          tokens[currentIndex.clamp(0, tokens.length - 1)].sentenceIndex;
      final lit = ka.accent;
      styleOf = (base, i) {
        final on = granularity == HighlightGranularity.word
            ? i == currentIndex
            : tokens[i].sentenceIndex == activeSentence;
        return on ? base.copyWith(color: lit) : base;
      };
    }
    final text = BookParagraphText(
      slice: slice,
      tokens: tokens,
      settings: settings,
      color: baseColor,
      styleOf: styleOf,
    );
    final ornament = bookOrnamentAbove(slice, settings, ka, scaler);

    return GestureDetector(
      // Null while playing so the surface tap (pause) wins; opaque only when
      // there's an actual seek to perform.
      onTap: onTap,
      behavior: onTap == null
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?ornament,
          Container(
            margin: bookTileMargin(
              slice,
              previous: previous,
              next: next,
              em: scaler.scale(settings.bookFontSize),
              base: bookTileBase(settings),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            // The paragraph being read sits on a faint accent wash with a
            // soft rule at its edge. Same box either way, so lighting it
            // never moves a line.
            decoration: BoxDecoration(
              color: isActive
                  ? ka.accent.withValues(
                      alpha: ka.brightness == Brightness.dark ? 0.09 : 0.055,
                    )
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: Border(
                left: BorderSide(
                  color: isActive
                      ? ka.accent.withValues(alpha: 0.75)
                      : Colors.transparent,
                  width: 2.5,
                ),
              ),
            ),
            child: text,
          ),
        ],
      ),
    );
  }
}
