import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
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
    this.onSurfaceTap,
    this.onJump,
  });

  final RsvpController controller;

  /// Optional bridge exposing scroll-to-reading + on-screen state to the host.
  final BookViewController? bookController;

  /// While playing (Focus Mode), a tap anywhere on the page pauses instead of
  /// seeking, so the reader can stop without hunting for a hidden control.
  final bool playing;
  final VoidCallback? onSurfaceTap;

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

  @override
  void initState() {
    super.initState();
    _paragraphs = ReaderContext.paragraphs(_tokens);
    _scroll = ScrollController()..addListener(_updateVisibility);
    _c.currentIndex.addListener(_onAdvance);
    _lastActivePara = _activeParaIndex();
    widget.bookController?._scrollToReading = () => _scrollToActive();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToActive(animate: false);
      _updateVisibility();
    });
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
    final idx = _c.index;
    final found = _paragraphs.indexWhere((p) => p.contains(idx));
    return found < 0 ? 0 : found;
  }

  void _onAdvance() {
    if (!mounted) return;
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
      _revealActive(animate: animate, attempts: 14);

  /// Scrolls the active paragraph into view. When it's far outside the built
  /// range, a single fraction estimate can miss (paragraphs vary in height),
  /// so this jumps toward the target and retries frame-by-frame — nudging a
  /// full page in the right direction if the estimate stalls — until the
  /// paragraph lays out, then eases it to its resting spot. Converges even
  /// from the very end of a long book.
  void _revealActive({required bool animate, required int attempts}) {
    if (!mounted || !_scroll.hasClients || _paragraphs.isEmpty) return;
    final ctx = _activeKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.35,
        duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
        curve: Curves.easeOut,
      );
      return;
    }
    if (attempts <= 0) return;

    final pos = _scroll.position;
    final max = pos.maxScrollExtent;
    final count = _paragraphs.length;
    final targetIndex = _activeParaIndex();
    var target = ((targetIndex / count) * max).clamp(0.0, max);
    // If the fraction estimate isn't moving us (a stalled fixed point), step a
    // page toward the target based on our estimated current index — this
    // guarantees progress regardless of height variance.
    if ((target - pos.pixels).abs() < 2) {
      final avgExtent = count > 0 ? max / count : 0;
      final approxIndex = avgExtent > 0 ? pos.pixels / avgExtent : 0;
      final dir = targetIndex >= approxIndex ? 1 : -1;
      target = (pos.pixels + dir * pos.viewportDimension).clamp(0.0, max);
    }
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealActive(animate: animate, attempts: attempts - 1),
    );
  }

  @override
  void dispose() {
    _c.currentIndex.removeListener(_onAdvance);
    widget.bookController?._scrollToReading = null;
    _scroll.removeListener(_updateVisibility);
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
          cacheExtent: 800,
          // Top pad clears the top bar when it's showing; a little bottom pad
          // keeps the last lines above the controls.
          padding: const EdgeInsets.fromLTRB(24, 56, 24, 150),
          itemCount: _paragraphs.length,
          itemBuilder: (context, i) {
            final para = _paragraphs[i];
            final isActive = i == activePara;
            return _ParagraphTile(
              key: isActive ? _activeKey : null,
              slice: para,
              tokens: _tokens,
              settings: settings,
              granularity: settings.bookGranularity,
              currentIndex: currentIndex,
              isActive: isActive,
              ka: ka,
              // While playing, taps pause (handled by the surface below);
              // paragraph seeking is a paused-only action.
              onTap: widget.playing ? null : () => _seekTo(para.startToken),
            );
          },
        );
        // A translucent tap layer under the list toggles play/pause without
        // blocking scroll drags or paused paragraph taps. The "jump to
        // reading" button is rendered by the host above its chrome.
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onSurfaceTap,
          child: list,
        );
      },
    );
  }
}

class _ParagraphTile extends StatelessWidget {
  const _ParagraphTile({
    super.key,
    required this.slice,
    required this.tokens,
    required this.settings,
    required this.granularity,
    required this.currentIndex,
    required this.isActive,
    required this.ka,
    required this.onTap,
  });

  final ParagraphSlice slice;
  final List<Token> tokens;
  final AppSettings settings;
  final HighlightGranularity granularity;
  final int currentIndex;
  final bool isActive;
  final KaTheme ka;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = slice.isHeading
        ? settings.readingFontSize * 0.62
        : settings.readingFontSize * 0.44;
    final baseColor = isActive ? ka.readerInk : ka.inkMuted;
    final style = readingTextStyle(
      settings.readingFont,
      size: size,
      color: baseColor,
      weight: slice.isHeading ? FontWeight.w700 : FontWeight.w400,
      height: 1.55,
    );

    // The active paragraph renders per-token so the pace cursor can be lit.
    // Only the COLOUR changes on the active word — never the weight — so the
    // paragraph never reflows as the highlight moves.
    final Widget text;
    if (isActive && !slice.isHeading) {
      final activeSentence = tokens[currentIndex.clamp(0, tokens.length - 1)]
          .sentenceIndex;
      final spans = <TextSpan>[];
      for (var i = slice.startToken; i < slice.endToken; i++) {
        final lit = granularity == HighlightGranularity.word
            ? i == currentIndex
            : tokens[i].sentenceIndex == activeSentence;
        final last = i == slice.endToken - 1;
        spans.add(
          TextSpan(
            text: last ? tokens[i].text : '${tokens[i].text} ',
            style: lit ? style.copyWith(color: ka.accent) : style,
          ),
        );
      }
      text = Text.rich(TextSpan(children: spans));
    } else {
      text = Text(slice.text, style: style);
    }

    return GestureDetector(
      // Null while playing so the surface tap (pause) wins; opaque only when
      // there's an actual seek to perform.
      onTap: onTap,
      behavior: onTap == null
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: isActive ? ka.surface : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: isActive
              ? Border(left: BorderSide(color: ka.accent, width: 2.5))
              : null,
        ),
        child: text,
      ),
    );
  }
}
