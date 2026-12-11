import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'annotations/annotation_painting.dart';
import 'book_paragraph.dart';
import 'book_scroll_kit.dart';
import 'book_typography.dart';
import 'figures/book_figures.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';

/// The full-book "guided" reading surface, rendered inline in the reader so
/// it shares the reader's live ticker (a pushed route would mute the
/// TickerProvider and freeze playback). The page is laid out as scrollable
/// paragraphs — set exactly like the Read surface's scroll, so the two hand
/// a scroll offset over pixel for pixel; while playing, a moving highlight
/// (word or sentence) follows the pace, a slim rule marks the lines being
/// read, and the list glides to keep that line at a comfortable height.
/// Tapping another paragraph moves the cursor there (with an undo); a tap
/// on the paragraph being read is a play / pause like the rest of the page.

/// Bridges the guided book list and its host: lets the reader render the
/// "jump to reading" button *above* its own chrome (so it isn't occluded by
/// the controls) while the scroll logic stays inside [GuidedBookView].
class BookViewController {
  /// True while the line being read is on screen.
  final ValueNotifier<bool> activeOnScreen = ValueNotifier<bool>(true);

  VoidCallback? _scrollToReading;

  void scrollToReading() => _scrollToReading?.call();

  void dispose() => activeOnScreen.dispose();
}

/// Where the line being read rests, as a fraction of the page's height: a
/// third of the way down, where the eye settles on a page — never at the
/// top edge.
const double kGuidedReadingLine = 0.33;

/// While playing, the line being read may drift within this band before
/// the page glides it back to [kGuidedReadingLine].
const double kGuidedFollowTop = 0.18;
const double kGuidedFollowBottom = 0.56;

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
    this.headerVisible = true,
    this.figures,
  });

  final RsvpController controller;

  /// The book's illustrations, set between paragraphs as Read · Scroll
  /// sets them (the guided cursor only ever walks the words).
  final BookFigures? figures;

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

  /// Fired with the pre-seek index when a tap on another paragraph moves
  /// the cursor, so the host can offer an undo. Never fired by the page
  /// following playback.
  final void Function(int previousIndex)? onJump;

  /// Whether the running head shows in the header band.
  final bool headerVisible;

  @override
  ConsumerState<GuidedBookView> createState() => _GuidedBookViewState();
}

class _GuidedBookViewState extends ConsumerState<GuidedBookView> {
  late final List<ParagraphSlice> _paragraphs;
  late final AnchoredScrollController _scroll;
  late final List<BookChapter> _chapters = buildChapters(_paragraphs);

  /// Each paragraph's text key (by paragraph index) and the token ↔
  /// character map of its text as laid out — the geometry the reading
  /// rule, the follow and the resize pin are measured from.
  final Map<int, GlobalKey> _textKeys = {};
  final Map<int, TokenCharIndex> _charIndex = {};

  int _lastActivePara = -1;

  RsvpController get _c => widget.controller;
  List<Token> get _tokens => _c.tokens;

  /// False while the cold-entry reveal loop is still converging; the list is
  /// kept invisible until then so its jumps never show.
  bool _settled = false;

  /// The page is gliding to the reading line (a follow, not the reader).
  bool _following = false;

  @override
  void initState() {
    super.initState();
    _paragraphs = widget.paragraphs ?? ReaderContext.paragraphs(_tokens);
    // keepScrollOffset: false — the route's PageStorage would otherwise
    // override the seeded offset with a stale one on repeat mode entries.
    _scroll =
        AnchoredScrollController(
            initialScrollOffset: widget.initialOffset ?? 0,
            keepScrollOffset: false,
            correction: _anchorCorrection,
            onMoved: _releaseAnchor,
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

  GlobalKey _keyFor(int paragraph) =>
      _textKeys.putIfAbsent(paragraph, GlobalKey.new);

  RenderParagraph? _renderParagraph(int paragraph) {
    final ro = _textKeys[paragraph]?.currentContext?.findRenderObject();
    return ro is RenderParagraph && ro.attached && ro.hasSize ? ro : null;
  }

  RenderBox? get _selfBox {
    final box = context.findRenderObject() as RenderBox?;
    return box != null && box.attached && box.hasSize ? box : null;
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
    // (Only when the line has wandered out of the follow band — a page
    // already showing it stays put.)
    if (widget.playing && !old.playing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    }
  }

  // ---- Resize anchoring ---------------------------------------------------
  //
  // The same pin the Read surface's scroll uses: a width change re-wraps
  // every paragraph, so the line at the top of the viewport is captured
  // from the old layout when the width first changes and restored inside
  // every layout pass until the size settles — the page never crawls as
  // the window animates.

  double? _laidWidth;
  ScrollAnchor? _anchor;
  Timer? _resizeSettle;

  static const Duration _resizeSettleDelay = Duration(milliseconds: 200);

  ScrollAnchor? _captureAnchor() {
    final indexes = _textKeys.keys.toList()..sort();
    for (final i in indexes) {
      final para = _renderParagraph(i);
      if (para == null) continue;
      final viewport = viewportOf(para);
      if (viewport == null) return null;
      final top = para.localToGlobal(Offset.zero, ancestor: viewport).dy;
      final height = para.size.height;
      if (top + height <= 0) continue; // above the viewport
      final index = _charIndex[i];
      if (index == null) continue;
      final double y = (-top).clamp(0.0, math.max(0.0, height - 1));
      final pos = para.getPositionForOffset(Offset(0, y));
      final int token = index
          .tokenAtChar(pos.offset)
          .clamp(
            index.firstToken,
            math.max(index.firstToken, index.endToken - 1),
          );
      final lineTop = tokenLineTop(para, index, token);
      if (lineTop == null) return null;
      return ScrollAnchor(paragraph: i, token: token, y: top + lineTop);
    }
    return null;
  }

  double? _anchorCorrection() {
    final a = _anchor;
    if (a == null) return null;
    final para = _renderParagraph(a.paragraph);
    final index = _charIndex[a.paragraph];
    if (para == null || index == null) return null;
    final viewport = viewportOf(para);
    final lineTop = tokenLineTop(para, index, a.token);
    if (viewport == null || lineTop == null) return null;
    final top = para.localToGlobal(Offset.zero, ancestor: viewport).dy;
    return top + lineTop - a.y;
  }

  void _releaseAnchor() => _anchor = null;

  void _onLayoutWidth(double width) {
    final before = _laidWidth;
    _laidWidth = width;
    if (before == null || before == width) return;
    _anchor ??= _captureAnchor();
    _resizeSettle?.cancel();
    _resizeSettle = Timer(_resizeSettleDelay, () {
      _resizeSettle = null;
      _anchor = null;
      if (!mounted) return;
      _reportScroll();
      _updateVisibility();
    });
  }

  /// The pinned line, for tests: (token, y in the viewport).
  @visibleForTesting
  (int, double)? get debugAnchor => switch (_anchor) {
    final a? => (a.token, a.y),
    null => null,
  };

  /// The token at the top line of the viewport and that line's y, for
  /// tests.
  @visibleForTesting
  (int, double)? debugTopLine() => switch (_captureAnchor()) {
    final a? => (a.token, a.y),
    null => null,
  };

  // ---- The line being read ----------------------------------------------

  /// The line box the cursor's word sits on, in this view's coordinates.
  Rect? _activeLine() {
    final self = _selfBox;
    final i = _activeParaIndex();
    final rp = _renderParagraph(i);
    final index = _charIndex[i];
    if (self == null || rp == null || index == null) return null;
    final int at = _c.index.clamp(index.firstToken, index.endToken - 1);
    final lines = tokenLines(rp, index, at, at + 1);
    if (lines.isEmpty) return null;
    final r = lines.first;
    final top = rp.localToGlobal(Offset(0, r.top), ancestor: self).dy;
    return Rect.fromLTWH(0, top, self.size.width, r.height);
  }

  /// The line being read (this view's coordinates), for tests.
  @visibleForTesting
  Rect? debugActiveLine() => _activeLine();

  /// The span the reading rule marks — the lines of the sentence being
  /// read — and the height of its whole paragraph (global), for tests.
  @visibleForTesting
  (Rect, double)? debugRule() {
    final i = _activeParaIndex();
    final rp = _renderParagraph(i);
    final index = _charIndex[i];
    final tokens = _c.tokens;
    if (rp == null || index == null || tokens.isEmpty) return null;
    final int at = _c.index.clamp(index.firstToken, index.endToken - 1);
    final t = tokens[at];
    final int start = math.max(index.firstToken, at - t.indexInSentence);
    final int end = math.min(
      index.endToken,
      at - t.indexInSentence + math.max(1, t.sentenceLength),
    );
    final lines = tokenLines(rp, index, start, end);
    if (lines.isEmpty) return null;
    final top = rp.localToGlobal(Offset(0, lines.first.top)).dy;
    final bottom = rp.localToGlobal(Offset(0, lines.last.bottom)).dy;
    return (Rect.fromLTRB(0, top, rp.size.width, bottom), rp.size.height);
  }

  void _updateVisibility() {
    // Mid-reveal geometry is transient — don't let it flash the jump button;
    // _finishSettling runs one recompute when the reveal lands.
    if (!_settled || !mounted) return;
    widget.bookController?.activeOnScreen.value = _computeActiveOnScreen();
  }

  /// True when the line being read is on the visible page.
  bool _computeActiveOnScreen() {
    final self = _selfBox;
    if (self == null) return true;
    if (_textKeys[_activeParaIndex()]?.currentContext == null) {
      return false; // not even built → off screen
    }
    final line = _activeLine();
    if (line == null) return true;
    return line.bottom > kBookHeaderBand && line.top < self.size.height - 48;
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
    final changed = para != _lastActivePara;
    _lastActivePara = para;
    // Only follow along while playing, so a reader browsing by hand isn't
    // yanked around.
    if (_c.isPlaying) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow());
    } else if (changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateVisibility());
    }
  }

  /// While playing: once the line being read drifts out of the follow
  /// band (or out of view), glide it back to the reading line.
  void _follow() {
    if (!mounted || !_scroll.hasClients || !_settled) return;
    final self = _selfBox;
    if (self == null) return;
    final line = _activeLine();
    if (line == null) {
      _scrollToActive();
      return;
    }
    final h = self.size.height;
    if (line.top >= h * kGuidedFollowTop &&
        line.bottom <= h * kGuidedFollowBottom) {
      return;
    }
    if (_following) return;
    _placeLine(line, animate: true);
  }

  /// Scrolls so [line] (this view's coordinates) rests on the reading line.
  void _placeLine(Rect line, {required bool animate}) {
    final self = _selfBox;
    if (self == null || !_scroll.hasClients) return;
    final pos = _scroll.position;
    final target = (self.size.height * kGuidedReadingLine).roundToDouble();
    final to = (pos.pixels + line.top - target).clamp(0.0, pos.maxScrollExtent);
    if ((to - pos.pixels).abs() < 0.5) {
      _updateVisibility();
      return;
    }
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
      _updateVisibility();
      return;
    }
    _following = true;
    _scroll
        .animateTo(
          to,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutCubic,
        )
        .whenComplete(() {
          _following = false;
          if (mounted) _updateVisibility();
        });
  }

  void _scrollToActive({bool animate = true}) =>
      _revealActive(animate: animate, attempts: 40);

  /// Brings the line being read to the reading line. When its paragraph is
  /// far outside the built range, a single fraction estimate can miss
  /// (paragraphs vary in height), so this jumps toward the target and
  /// retries frame-by-frame — nudging a full page in the right direction if
  /// the estimate stalls — until the paragraph lays out, then places the
  /// line. Converges even from the very end of a long book.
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
    final line = _activeLine();
    if (line != null) {
      _placeLine(line, animate: animate && _settled);
      if (!_settled && attempts > 0) {
        // Paragraphs newly built above can shift what was measured: look
        // once more before the page is shown.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final again = _activeLine();
          if (again != null) _placeLine(again, animate: false);
          _finishSettling();
        });
      } else {
        _finishSettling();
      }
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
    // converges, however far off the estimate was.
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
    _resizeSettle?.cancel();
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

  /// The chapter holding [token], for the running head.
  String? _chapterTitleAt(int token) {
    if (_chapters.isEmpty) return null;
    var lo = 0, hi = _chapters.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_chapters[mid].startToken <= token) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return _chapters[lo].title;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final settings = ref.watch(settingsProvider);
    final scaler = MediaQuery.textScalerOf(context);
    final typography = bookTypographyFor(settings, ka, scaler);
    final insets = MediaQuery.paddingOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Runs in layout, before the list re-wraps: the old geometry is
        // still there to pin the top line to.
        _onLayoutWidth(constraints.maxWidth);
        final margin = bookPageMargin(
          settings,
          constraints.maxWidth,
          insets: insets,
        );
        return ValueListenableBuilder<int>(
          valueListenable: _c.currentIndex,
          builder: (context, currentIndex, _) {
            final activePara = _activeParaIndex();
            final list = ListView.builder(
              controller: _scroll,
              // Build a bit beyond the viewport so a jump-to-reading lands
              // on a laid-out paragraph instead of an empty gap.
              scrollCacheExtent: const ScrollCacheExtent.pixels(800),
              // Set like the Read surface's scroll (the same header band
              // above, the same margins), so a mode switch never reflows
              // the page; the foot leaves room for the last lines to rise
              // to the reading line above the controls.
              padding: EdgeInsets.only(
                top: kBookHeaderBand,
                bottom: math.max(150.0, constraints.maxHeight * 0.6),
              ),
              itemCount: _paragraphs.length,
              itemBuilder: (context, i) {
                final para = _paragraphs[i];
                final isActive = i == activePara;
                final tile = _ParagraphTile(
                  slice: para,
                  previous: i > 0 ? _paragraphs[i - 1] : null,
                  typography: typography,
                  margin: margin,
                  textKey: _keyFor(i),
                  onLaidOut: (index) => _charIndex[i] = index,
                  tokens: _tokens,
                  settings: settings,
                  granularity: settings.bookGranularity,
                  currentIndex: currentIndex,
                  isActive: isActive,
                  ka: ka,
                  // The paragraph being read is part of the page's own
                  // play / pause surface: a tap there never rewinds to its
                  // start. Another paragraph is a deliberate seek — paused
                  // only, and never under the scrub lock.
                  onTap: isActive || widget.playing || widget.positionLocked
                      ? null
                      : () => _seekTo(para.startToken),
                );
                return bookScrollItem(
                  tile: tile,
                  paragraph: i,
                  figures: widget.figures,
                  typography: typography,
                  margin: margin,
                );
              },
            );
            // A translucent tap layer under the list toggles play/pause
            // without blocking scroll drags or paused paragraph taps. The
            // "jump to reading" button is rendered by the host above its
            // chrome. Opacity (not Visibility): the reveal loop needs the
            // list laid out while it converges; it just must not be seen
            // jumping.
            // Screen readers reach play / pause through the host's
            // stage semantics (StageSemantics), not this unlabelled layer.
            return GestureDetector(
              excludeFromSemantics: true,
              behavior: HitTestBehavior.translucent,
              onTap: widget.onSurfaceTap,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedOpacity(
                      opacity: _settled ? 1 : 0,
                      duration: const Duration(milliseconds: 140),
                      child: list,
                    ),
                  ),
                  Positioned.fill(
                    child: BookEdgeBands(
                      header: _chapterTitleAt(currentIndex),
                      showHeader: widget.headerVisible,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// One paragraph of the guided view. Built from the same pieces as the
/// scroll view's tile ([BookScrollTile], [BookParagraphText]), so the two
/// lists lay out pixel-identically and a scroll offset hands over between
/// them exactly.
class _ParagraphTile extends StatelessWidget {
  const _ParagraphTile({
    required this.slice,
    required this.previous,
    required this.typography,
    required this.margin,
    required this.textKey,
    required this.onLaidOut,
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
  final BookTypography typography;
  final double margin;
  final GlobalKey textKey;
  final ValueChanged<TokenCharIndex> onLaidOut;
  final List<Token> tokens;
  final AppSettings settings;
  final HighlightGranularity granularity;
  final int currentIndex;
  final bool isActive;
  final KaTheme ka;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final baseColor = isActive ? ka.readerInk : ka.inkMuted;
    final int at = currentIndex.clamp(0, math.max(0, tokens.length - 1));

    // The active paragraph renders per-token so the pace cursor can be lit.
    // Only the COLOUR changes on the active word — never the weight — so the
    // paragraph never reflows as the highlight moves.
    TextStyle Function(TextStyle, int)? styleOf;
    if (isActive && !slice.isHeading && tokens.isNotEmpty) {
      final activeSentence = tokens[at].sentenceIndex;
      final lit = ka.accent;
      styleOf = (base, i) {
        final on = granularity == HighlightGranularity.word
            ? i == currentIndex
            : tokens[i].sentenceIndex == activeSentence;
        return on ? base.copyWith(color: lit) : base;
      };
    }
    // The sentence being read, for the rule beside its lines.
    int sentenceStart = at, sentenceEnd = at + 1;
    if (isActive && tokens.isNotEmpty) {
      final t = tokens[at];
      sentenceStart = math.max(slice.startToken, at - t.indexInSentence);
      sentenceEnd = math.min(
        slice.endToken,
        at - t.indexInSentence + math.max(1, t.sentenceLength),
      );
    }
    final text = BookParagraphText(
      slice: slice,
      tokens: tokens,
      settings: settings,
      color: baseColor,
      textKey: textKey,
      styleOf: styleOf,
      decorate: (text, index) {
        onLaidOut(index);
        if (!isActive || slice.isHeading) return text;
        return CustomPaint(
          painter: _ReadingRulePainter(
            textKey: textKey,
            index: index,
            start: sentenceStart,
            end: sentenceEnd,
            color: ka.accent,
            wash: ka.accent.withValues(
              alpha: ka.brightness == Brightness.dark ? 0.08 : 0.05,
            ),
            gutter: math.min(12.0, math.max(4.0, margin - 4)),
          ),
          child: text,
        );
      },
    );

    return GestureDetector(
      // Null for the paragraph being read and while playing, so the
      // surface tap (play / pause) wins; opaque only when there's an
      // actual seek to perform.
      onTap: onTap,
      behavior: onTap == null
          ? HitTestBehavior.deferToChild
          : HitTestBehavior.opaque,
      child: BookScrollTile(
        slice: slice,
        previous: previous,
        typography: typography,
        margin: margin,
        ornamentColor: ka.inkFaint,
        child: text,
      ),
    );
  }
}

/// Marks the sentence being read: a faint wash behind its lines and a slim
/// accent rule in the margin beside them — only those lines, however long
/// the paragraph (a page-tall paragraph never draws a page-tall bar).
/// Measured from the text's own [RenderParagraph], so it rides the lines
/// exactly; drawn under the text, never moving a glyph.
class _ReadingRulePainter extends CustomPainter {
  _ReadingRulePainter({
    required this.textKey,
    required this.index,
    required this.start,
    required this.end,
    required this.color,
    required this.wash,
    required this.gutter,
  });

  final GlobalKey textKey;
  final TokenCharIndex index;
  final int start;
  final int end;
  final Color color;
  final Color wash;

  /// How far left of the text the rule sits.
  final double gutter;

  @override
  void paint(Canvas canvas, Size size) {
    final rp = textKey.currentContext?.findRenderObject();
    if (rp is! RenderParagraph || !rp.hasSize) return;
    final lines = tokenLines(rp, index, start, end);
    if (lines.isEmpty) return;
    final top = lines.first.top;
    final bottom = lines.last.bottom;
    final band = Rect.fromLTRB(-gutter + 3, top, size.width + 6, bottom);
    canvas.drawRRect(
      RRect.fromRectAndRadius(band.inflate(1), const Radius.circular(8)),
      Paint()..color = wash,
    );
    final rule = Rect.fromLTWH(-gutter, top + 3, 2.5, bottom - top - 6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rule, const Radius.circular(2)),
      Paint()..color = color.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(_ReadingRulePainter old) =>
      old.start != start ||
      old.end != end ||
      old.color != color ||
      old.wash != wash ||
      old.gutter != gutter ||
      old.index != index;
}
