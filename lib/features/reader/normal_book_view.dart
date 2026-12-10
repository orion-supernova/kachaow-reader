import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'annotations/annotation_painting.dart';
import 'annotations/reader_selection.dart';
import 'annotations/selection_handles.dart';
import 'annotations/selection_menu.dart';
import 'book_paragraph.dart';
import 'book_typography.dart';
import 'line_guide.dart';
import 'page_numbers.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';

/// What a Read-mode surface reports for the bottom bar's page readout.
class PageStatus {
  const PageStatus({
    required this.chapterTitle,
    this.page,
    this.lastPage,
    this.totalPages,
    this.pagesLeftInChapter,
    this.startToken,
    this.endToken,
    this.at,
    this.atLast,
    this.total,
    this.tokensPerPage,
    this.scrolling = false,
  });

  final String? chapterTitle;

  /// Whole-book page numbers for the readout, exact or estimated: the
  /// (first) page on screen, a spread's right-hand page, and the total.
  /// The paged surface estimates while it is still paginating; the
  /// scrolling surface always estimates (tokens per page at the current
  /// typography).
  final PageCount? at;
  final PageCount? atLast;
  final PageCount? total;

  /// Reported by the scrolling surface (no real pages).
  final bool scrolling;

  /// The scrolling surface's tokens per (estimated) page.
  final double? tokensPerPage;

  /// The token range on screen (paged surface), for the bookmark ribbon.
  final int? startToken;
  final int? endToken;

  /// 1-based page in the book, once known (a spread's left-hand page).
  final int? page;

  /// A spread's right-hand page, when two pages are on screen.
  final int? lastPage;

  /// The exact page count, once the whole book is paginated.
  final int? totalPages;
  final int? pagesLeftInChapter;
}

/// The hooks a Read-mode surface (scrolling or paged) registers with its
/// host. Every one is optional so either surface can implement its subset.
class BookSurfaceHooks {
  const BookSurfaceHooks({
    this.revealToken,
    this.flushPosition,
    this.step,
    this.toggleGuidePlayback,
    this.chapterPage,
    this.tokenPage,
  });

  final void Function(int tokenIndex)? revealToken;
  final VoidCallback? flushPosition;

  /// Moves one unit forward (+1) or back (−1): a page, or a Line Guide line.
  final void Function(int direction)? step;
  final VoidCallback? toggleGuidePlayback;

  /// 0-based first page of a chapter, once paginated (paged surface only).
  final int? Function(int chapter)? chapterPage;

  /// 0-based page showing a token, once paginated (paged surface only).
  final int? Function(int token)? tokenPage;
}

/// Bridges the Read-mode surface and its host, so the top bar's sheets can
/// ask the page to jump, the keyboard can turn pages, and a mode switch can
/// flush the read-to position into the cursor before the view goes.
class NormalBookController {
  BookSurfaceHooks? _hooks;
  Object? _owner;

  /// Page readout for the bottom bar.
  final ValueNotifier<PageStatus?> status = ValueNotifier(null);

  /// The reader's self-paced speed, learnt from page turns and scrolls;
  /// drives "N min left".
  final ReadingPace pace = ReadingPace();

  /// What the last paged layout learnt about pages at its typography, so
  /// the scrolling surface's estimated page numbers agree with it.
  PageFlowMetrics? metrics;

  void attach(Object owner, BookSurfaceHooks hooks) {
    _owner = owner;
    _hooks = hooks;
  }

  /// Detaches only if [owner] is still the attached surface — during a
  /// cross-fade the incoming surface attaches before the outgoing disposes.
  void detach(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _hooks = null;
    status.value = null;
  }

  void revealToken(int tokenIndex) => _hooks?.revealToken?.call(tokenIndex);

  /// Syncs the cursor to the current reading spot immediately (position
  /// tracking otherwise only runs when a scroll settles).
  void flushPosition() => _hooks?.flushPosition?.call();

  void step(int direction) => _hooks?.step?.call(direction);

  void toggleGuidePlayback() => _hooks?.toggleGuidePlayback?.call();

  int? chapterPage(int chapter) => _hooks?.chapterPage?.call(chapter);

  int? tokenPage(int token) => _hooks?.tokenPage?.call(token);

  void dispose() {
    status.dispose();
    pace.dispose();
  }
}

/// Plain, self-paced reading: the whole book as scrollable paragraphs with
/// no pacing engine and no moving highlight. The scroll position *is* the
/// reading position — the topmost visible paragraph is written back to the
/// shared cursor so progress and resume keep working across modes.
///
/// Long-press a word to select it (hold and drag to extend; handles then
/// adjust it), tap a highlight to edit it — the same selection menu as the
/// paged surface. Bookmarks live on the top bar's ribbon and in the menu.
class NormalBookView extends ConsumerStatefulWidget {
  const NormalBookView({
    super.key,
    required this.book,
    required this.controller,
    this.normalController,
    this.paragraphs,
    this.initialOffset,
    this.onScrollState,
    this.onSurfaceTap,
    this.onActivity,
    this.annotationHost,
  });

  final Book book;

  /// The reader's shared cursor. Never played in this mode; used only to
  /// read the resume position and write the scrolled-to position back.
  final RsvpController controller;

  final NormalBookController? normalController;

  /// Pre-computed paragraph slices, shared across mode switches so entering
  /// this view never re-derives the whole book. Null → computed locally.
  final List<ParagraphSlice>? paragraphs;

  /// A scroll offset to open at, carried over from the other book surface
  /// (their layouts are pixel-identical). Null → reveal the cursor instead.
  final double? initialOffset;

  /// Reports the live scroll offset and the cursor it belongs to, so the
  /// host can hand the spot to the next book surface on a mode switch.
  final void Function(double pixels, int index)? onScrollState;

  /// A plain tap on the page (not a scroll, not a bookmark long-press) —
  /// the host uses it to toggle the chrome for distraction-free reading.
  final VoidCallback? onSurfaceTap;

  /// Self-paced reading activity that isn't a scroll (Line Guide steps,
  /// auto-pace) — keeps the session clock alive.
  final VoidCallback? onActivity;

  /// Search and chrome hooks for the selection menu.
  final AnnotationHost? annotationHost;

  @override
  ConsumerState<NormalBookView> createState() => _NormalBookViewState();
}

class _NormalBookViewState extends ConsumerState<NormalBookView>
    with SingleTickerProviderStateMixin {
  late final List<ParagraphSlice> _paragraphs;
  late final ScrollController _scroll;

  /// Contexts of currently-built paragraph tiles, so position tracking and
  /// bookmark jumps work on real layout instead of height guesses.
  final Map<int, BuildContext> _tiles = {};

  List<Token> get _tokens => widget.controller.tokens;

  /// False while the cold-entry reveal loop is still converging; the list is
  /// kept invisible until then so its jumps never show.
  bool _settled = false;

  /// Each built paragraph's text key, to reach its [RenderParagraph] for
  /// hit-testing and highlight geometry.
  final Map<int, GlobalKey> _textKeys = {};

  /// Token ↔ character maps per paragraph, built on first use.
  final Map<int, TokenCharIndex> _charIndex = {};

  @override
  void initState() {
    super.initState();
    _paragraphs = widget.paragraphs ?? ReaderContext.paragraphs(_tokens);
    // keepScrollOffset: false — the route's PageStorage would otherwise
    // override the seeded offset with a stale one on repeat mode entries.
    _scroll = _AnchoredScrollController(
      initialScrollOffset: widget.initialOffset ?? 0,
      keepScrollOffset: false,
      correction: _anchorCorrection,
      onMoved: _releaseAnchor,
    )..addListener(_reportScroll);
    _settled = widget.initialOffset != null;
    _attach();
    _selection.addListener(_onSelectionChanged);
    widget.controller.currentIndex.addListener(_publishStatus);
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
      } else {
        _revealPara(_paraIndexFor(widget.controller.index), animate: false);
      }
    });
  }

  @override
  void didUpdateWidget(NormalBookView old) {
    super.didUpdateWidget(old);
    if (widget.normalController != old.normalController) {
      old.normalController?.detach(this);
      _attach();
    }
  }

  @override
  void dispose() {
    widget.normalController?.detach(this);
    widget.controller.currentIndex.removeListener(_publishStatus);
    _guideTicker?.dispose();
    _resizeSettle?.cancel();
    _selection.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ---- Resize anchoring ---------------------------------------------------
  //
  // A width change re-wraps every paragraph, so the same pixel offset lands
  // on different text — and as the window animates (a drag, the macOS
  // full-screen transition, an iPad rotation) the page would crawl frame by
  // frame. Instead the line at the top of the viewport is pinned: captured
  // from the old layout when the width first changes, then restored inside
  // every layout pass (before anything paints) until the size settles.

  /// The width the list was last laid out at.
  double? _laidWidth;

  /// The pinned line, while a resize is live.
  _ScrollAnchor? _anchor;

  /// Releases [_anchor] once the width has held still.
  Timer? _resizeSettle;

  static const Duration _resizeSettleDelay = Duration(milliseconds: 200);

  /// The list's viewport, the frame of reference for the pinned line.
  RenderBox? _viewportOf(RenderObject child) {
    final viewport = RenderAbstractViewport.maybeOf(child);
    return viewport is RenderBox ? viewport as RenderBox : null;
  }

  /// The first line of text at (or just below) the top of the viewport,
  /// read off the current layout.
  _ScrollAnchor? _captureAnchor() {
    final indexes = _textKeys.keys.toList()..sort();
    for (final i in indexes) {
      final para = _renderParagraph(i);
      if (para == null) continue;
      final viewport = _viewportOf(para);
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
      final lineTop = _lineTopOf(para, index, token);
      if (lineTop == null) return null;
      return _ScrollAnchor(paragraph: i, token: token, y: top + lineTop);
    }
    return null;
  }

  /// The top of the line [token] sits on, in [para]'s coordinates.
  double? _lineTopOf(RenderParagraph para, TokenCharIndex index, int token) {
    final i = token - index.firstToken;
    if (i < 0 || i >= index.starts.length) return null;
    return para
        .getOffsetForCaret(TextPosition(offset: index.starts[i]), Rect.zero)
        .dy;
  }

  /// How far the pinned line has drifted from where it was captured (in
  /// the layout being performed), or null when there is nothing to pin.
  double? _anchorCorrection() {
    final a = _anchor;
    if (a == null) return null;
    final para = _renderParagraph(a.paragraph);
    final index = _charIndex[a.paragraph];
    if (para == null || index == null) return null;
    final viewport = _viewportOf(para);
    final lineTop = _lineTopOf(para, index, a.token);
    if (viewport == null || lineTop == null) return null;
    final top = para.localToGlobal(Offset.zero, ancestor: viewport).dy;
    return top + lineTop - a.y;
  }

  /// The reader scrolled (or something jumped): the pin no longer applies.
  void _releaseAnchor() => _anchor = null;

  /// Called on every layout of the view with its width: a change pins the
  /// top line until the width has settled.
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
      // The offset the host keeps for mode switches belongs to the new
      // width now.
      _reportScroll();
      if (_selection.isActive) setState(() {}); // handles back
    });
  }

  /// The pinned line, for tests: (token, y in the viewport).
  @visibleForTesting
  (int, double)? get debugAnchor => switch (_anchor) {
    final a? => (a.token, a.y),
    null => null,
  };

  /// The top of [token]'s line in the viewport, for tests.
  @visibleForTesting
  double? debugLineTopOf(int token) {
    final i = _paraIndexFor(token);
    final para = _renderParagraph(i);
    final index = _charIndex[i];
    if (para == null || index == null) return null;
    final viewport = _viewportOf(para);
    final lineTop = _lineTopOf(para, index, token);
    if (viewport == null || lineTop == null) return null;
    return para.localToGlobal(Offset.zero, ancestor: viewport).dy + lineTop;
  }

  /// The token at the top line of the viewport and that line's y, for
  /// tests.
  @visibleForTesting
  (int, double)? debugTopLine() => switch (_captureAnchor()) {
    final a? => (a.token, a.y),
    null => null,
  };

  void _attach() => widget.normalController?.attach(
    this,
    BookSurfaceHooks(
      revealToken: _revealTokenIndex,
      flushPosition: _trackPosition,
      step: _step,
      toggleGuidePlayback: _toggleAutoScroll,
      tokenPage: (t) => _pageFlow()?.pageIndexOf(t),
    ),
  );

  // ---- Estimated pages ----------------------------------------------------
  //
  // A scroll has no pages, but the bottom bar still reads "About p. 37 of
  // 212": the paged layout's own pages per section when one was set for
  // this typography and window, else an estimate — tokens per page
  // measured from the book's text, each section (chapter) starting on a
  // fresh page as it does in Pages.

  Object? _flowKey;
  PageFlow? _flow;
  late final List<BookChapter> _chapters = buildChapters(_paragraphs);

  PageFlow? _pageFlow() {
    if (!mounted || _tokens.isEmpty) return null;
    final s = ref.read(settingsProvider);
    final scaler = MediaQuery.textScalerOf(context);
    final typography = bookTypographyFor(s, KaTheme.of(context), scaler);
    final size = MediaQuery.sizeOf(context);
    final m = widget.normalController?.metrics;
    if (m != null && m.matches(typography, size)) return m.flow;
    final key = (typography, size, s.pageSpread, s.bookMargin);
    if (key == _flowKey && _flow != null) return _flow;
    _flowKey = key;
    final tpp = estimateTokensPerPage(
      tokens: _tokens,
      style: typography.body,
      scaler: scaler,
      block: estimatedPageTextBlock(
        size,
        s,
        padding: MediaQuery.paddingOf(context),
      ),
    );
    return _flow = PageFlow.estimate(
      sections: buildSections(_chapters, paragraphs: _paragraphs),
      length: _tokens.length,
      tokensPerPage: tpp,
    );
  }

  /// Publishes the estimated page readout for the bottom bar.
  void _publishStatus() {
    final nc = widget.normalController;
    if (nc == null || !mounted) return;
    final flow = _pageFlow();
    if (flow == null) return;
    final index = widget.controller.index;
    final page = flow.pageIndexOf(index);
    int? left;
    if (_chapters.isNotEmpty) {
      final c = _chapters.lastIndexWhere((c) => c.startToken <= index);
      if (c >= 0) {
        left = math.max(
          0,
          flow.pageIndexOf(math.max(index, _chapters[c].endToken - 1)) - page,
        );
      }
    }
    final next = PageStatus(
      chapterTitle: null,
      at: PageCount(page + 1, exact: false),
      total: PageCount(flow.total, exact: false),
      pagesLeftInChapter: left,
      scrolling: true,
    );
    final now = nc.status.value;
    if (now != null &&
        now.scrolling &&
        now.at == next.at &&
        now.total == next.total &&
        now.pagesLeftInChapter == next.pagesLeftInChapter) {
      return;
    }
    nc.status.value = next;
  }

  /// When the cursor last moved by a scroll, to learn the reading pace.
  DateTime _trackedAt = DateTime.now();

  // ---- Line Guide (scrolling) ------------------------------------------
  //
  // On the scrolling surface the guide is a fixed reading band the text
  // moves under. Steps scroll by exactly one body line; auto-pace becomes a
  // smooth auto-scroll at the reader's target WPM.

  Ticker? _guideTicker;
  Duration _lastTick = Duration.zero;

  /// Auto-scroll distance not yet applied: with reduced motion the text
  /// moves a whole line at a time instead of gliding.
  double _autoCarry = 0;

  /// The band's top, as a fraction of the viewport.
  static const double _bandFraction = 0.3;

  /// Where the band's first line of text starts, in this view.
  double _guideLineTop(double viewport) =>
      (viewport * _bandFraction).roundToDouble();

  /// After a scroll comes to rest with the guide on, nudges the text so
  /// a real line sits exactly in the band (the band never straddles two
  /// lines). Auto-advance glides on regardless; it settles when stopped.
  void _snapToGuide() {
    final s = ref.read(settingsProvider);
    if (!s.lineGuideEnabled || _autoScrolling || !_scroll.hasClients) return;
    if (_dragStartHandle != null || _pressAnchor != null) return;
    final self = _selfBox;
    if (self == null) return;
    final target = _guideLineTop(self.size.height);
    final delta = _nearestLineDelta(self, target);
    if (delta == null || delta.abs() < 0.5) return;
    if (delta.abs() > _lineExtent()) return;
    final pos = _scroll.position;
    final to = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if ((to - pos.pixels).abs() < 0.5) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// How far the nearest line's top is from [y] (positive: below it).
  double? _nearestLineDelta(RenderBox self, double y) {
    double? best;
    for (final i in _textKeys.keys) {
      final rp = _renderParagraph(i);
      if (rp == null) continue;
      final top = rp.localToGlobal(Offset.zero, ancestor: self).dy;
      final h = rp.size.height;
      if (top > y + h || top + h < y - _lineExtent() * 2) continue;
      // The line at y, and the one after it.
      for (final probe in [y - top, y - top + _lineExtent()]) {
        if (probe < 0 || probe >= h) {
          if (probe < 0) {
            final d = top - y; // the paragraph's first line
            if (best == null || d.abs() < best.abs()) best = d;
          }
          continue;
        }
        final pos = rp.getPositionForOffset(Offset(1, probe));
        final boxes = rp.getBoxesForSelection(
          TextSelection(baseOffset: pos.offset, extentOffset: pos.offset + 1),
          boxHeightStyle: ui.BoxHeightStyle.max,
        );
        if (boxes.isEmpty) continue;
        final d = top + boxes.first.top - y;
        if (best == null || d.abs() < best.abs()) best = d;
      }
    }
    return best;
  }

  bool get _autoScrolling => _guideTicker?.isActive ?? false;

  double _lineExtent() => bookLineExtent(
    ref.read(settingsProvider),
    MediaQuery.textScalerOf(context),
  );

  /// Keyboard / host step: one line with the guide on, else most of a
  /// screen (the next "page" of a scroll).
  void _step(int direction) {
    _selection.clear();
    if (!_scroll.hasClients) return;
    final s = ref.read(settingsProvider);
    final pos = _scroll.position;
    final delta = s.lineGuideEnabled
        ? _lineExtent() * s.lineGuideLines
        : pos.viewportDimension * 0.85;
    _userMoved = true;
    final to = (pos.pixels + direction * delta).clamp(0.0, pos.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(to);
    } else {
      _scroll.animateTo(
        to,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    widget.onActivity?.call();
  }

  void _toggleAutoScroll() {
    final s = ref.read(settingsProvider);
    if (!s.lineGuideEnabled || !s.lineGuideAutoPace) return;
    final ticker = _guideTicker ??= createTicker(_onAutoScrollTick);
    if (ticker.isActive) {
      ticker.stop();
    } else {
      _lastTick = Duration.zero;
      _autoCarry = 0;
      ticker.start();
    }
    Haptics.tap();
    setState(() {});
  }

  void _onAutoScrollTick(Duration elapsed) {
    if (!mounted || !_scroll.hasClients) return;
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (dt <= 0 || dt > 0.25) return; // first frame or a stall
    final s = ref.read(settingsProvider);
    final pos = _scroll.position;
    final width =
        pos.context.notificationContext?.size?.width ??
        MediaQuery.sizeOf(context).width;
    final pxPerSec = autoScrollPixelsPerSecond(
      wpm: s.lineGuideWpm,
      lineExtent: _lineExtent(),
      textWidth: width - s.bookMargin * 2,
      fontSize: MediaQuery.textScalerOf(context).scale(s.bookFontSize),
    );
    var step = pxPerSec * dt;
    if (MediaQuery.disableAnimationsOf(context)) {
      _autoCarry += step;
      final line = _lineExtent();
      if (_autoCarry < line) return;
      step = line;
      _autoCarry -= line;
    }
    final next = pos.pixels + step;
    if (next >= pos.maxScrollExtent) {
      _scroll.jumpTo(pos.maxScrollExtent);
      _guideTicker?.stop();
      setState(() {});
      return;
    }
    _userMoved = true;
    _scroll.jumpTo(next);
    widget.onActivity?.call();
  }

  /// Taps with the guide on: above the band steps back a line, below steps
  /// on, on the band toggles chrome (or auto-pace playback).
  void _onGuideTap(
    TapUpDetails d,
    double viewport,
    double bandTop,
    double bandHeight,
  ) {
    final y = d.localPosition.dy;
    if (y < bandTop - 4) {
      Haptics.tick();
      _step(-1);
    } else if (y > bandTop + bandHeight + 4) {
      Haptics.tick();
      _step(1);
    } else if (ref.read(settingsProvider).lineGuideAutoPace) {
      _toggleAutoScroll();
    } else {
      widget.onSurfaceTap?.call();
    }
  }

  void _reportScroll() {
    if (!_scroll.hasClients) return;
    widget.onScrollState?.call(
      _scroll.position.pixels,
      widget.controller.index,
    );
  }

  void _finishSettling() {
    if (!_settled && mounted) setState(() => _settled = true);
  }

  int _paraIndexFor(int tokenIndex) {
    return ReaderContext.paragraphIndexFor(_paragraphs, tokenIndex);
  }

  void _revealTokenIndex(int tokenIndex) {
    _selection.clear();
    _userMoved = false;
    _revealPara(_paraIndexFor(tokenIndex));
  }

  /// The reader has moved the list themselves (a drag, a fling, the wheel,
  /// a line step, auto-pace) since it was last placed programmatically.
  /// Only then does the scroll position say anything about where they are:
  /// the cold-entry reveal and a jump's converging scrolls settle on
  /// paragraph tops that may still be laid out from estimates, and
  /// tracking them would pull the exact cursor back to an earlier
  /// paragraph.
  bool _userMoved = false;

  void _noteUserScroll(ScrollNotification n) {
    if (n.depth != 0) return;
    if ((n is ScrollStartNotification && n.dragDetails != null) ||
        (n is ScrollUpdateNotification && n.dragDetails != null) ||
        (n is UserScrollNotification && n.direction != ScrollDirection.idle)) {
      _userMoved = true;
    }
  }

  /// Whether the reader has scrolled since the last programmatic placement,
  /// for tests.
  @visibleForTesting
  bool get debugUserMoved => _userMoved;

  /// Scrolls paragraph [index] into view. Far targets aren't built yet, so
  /// this estimates by list fraction and retries frame-by-frame until the
  /// paragraph lays out — the same converging approach as the guided view.
  void _revealPara(
    int index, {
    bool animate = true,
    int attempts = 40,
    double stallStride = 1,
  }) {
    if (!mounted) return;
    if (!_scroll.hasClients || _paragraphs.isEmpty) {
      _finishSettling();
      return;
    }
    final ctx = _tiles[index];
    if (ctx != null && (ctx as Element).mounted) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.18,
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
    var target = ((index / count) * max).clamp(0.0, max);
    var nextStride = 1.0;
    // Stalled fraction estimate + unbuilt target = the estimate is wrong
    // (paragraph heights vary) — stride toward it in growing viewport leaps
    // so one pass always converges (mirrors the guided view's loop).
    if ((target - pos.pixels).abs() < 2) {
      final avgExtent = count > 0 ? max / count : 0;
      final approxIndex = avgExtent > 0 ? pos.pixels / avgExtent : 0;
      final dir = index >= approxIndex ? 1 : -1;
      target = (pos.pixels + dir * pos.viewportDimension * stallStride).clamp(
        0.0,
        max,
      );
      nextStride = stallStride >= 16 ? 16.0 : stallStride * 2;
    }
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealPara(
        index,
        animate: animate,
        attempts: attempts - 1,
        stallStride: nextStride,
      ),
    );
  }

  /// Writes the paragraph being read back to the shared cursor. Called when
  /// a scroll settles and when the host flushes on a mode switch.
  ///
  /// "Being read" = the paragraph under the SAME 18% reference line that
  /// [_revealPara] restores to (alignment 0.18). Picking the topmost
  /// *partially* visible paragraph instead was systematically one early —
  /// at the 18% restore placement the previous paragraph still peeks out on
  /// top, so every normal → ka-chaow switch started a paragraph back.
  void _trackPosition() {
    if (!_userMoved) return;
    final selfBox = context.findRenderObject() as RenderBox?;
    if (selfBox == null || !selfBox.attached) return;
    final line = selfBox.size.height * 0.18 + 1;
    int? reading;
    var readingTop = double.negativeInfinity;
    int? below;
    var belowTop = double.infinity;
    for (final entry in _tiles.entries) {
      final element = entry.value as Element;
      if (!element.mounted) continue;
      final box = element.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: selfBox).dy;
      if (top + box.size.height <= 0) continue; // fully above the viewport
      if (top <= line) {
        // Starts at/above the line: the lowest such start is the paragraph
        // the line passes through.
        if (top > readingTop) {
          readingTop = top;
          reading = entry.key;
        }
      } else if (top < belowTop) {
        // Fallback when nothing crosses the line (very top of the book).
        belowTop = top;
        below = entry.key;
      }
    }
    final tracked = reading ?? below;
    // Still in the paragraph the cursor is in: keep its exact word.
    if (tracked != null && tracked != _paraIndexFor(widget.controller.index)) {
      final from = widget.controller.index;
      final to = _paragraphs[tracked].startToken;
      final now = DateTime.now();
      if (to > from) {
        widget.normalController?.pace.observe(
          words: to - from,
          dwell: now.difference(_trackedAt),
        );
      }
      _trackedAt = now;
      widget.controller.seekTo(to);
      // The seek changed the cursor — re-report so the saved offset stays
      // paired with the index it was captured at.
      _reportScroll();
    }
  }

  // ---- Selection ----------------------------------------------------------
  //
  // Same UX as the paged surface: long-press selects a word, hold-and-drag
  // or the handles extend it word by word, a tap on a highlight opens its
  // edit menu. Geometry comes straight from each tile's RenderParagraph —
  // its text is the paragraph's tokens joined by spaces, exactly as the
  // paged layout builds it, so char offsets map to tokens the same way.

  final ReaderSelection _selection = ReaderSelection();
  final OverlayPortalController _menuPortal = OverlayPortalController();
  List<Highlight> _highlights = const [];
  int? _pressAnchor;
  bool? _dragStartHandle;
  Offset _grabDelta = Offset.zero;
  bool _handleTouched = false;

  TokenCharIndex _charIndexFor(int paragraph) => _charIndex[paragraph] ??= () {
    final p = _paragraphs[paragraph];
    return TokenCharIndex.forTokens(_tokens, p.startToken, p.endToken);
  }();

  RenderParagraph? _renderParagraph(int paragraph) {
    final ro = _textKeys[paragraph]?.currentContext?.findRenderObject();
    return ro is RenderParagraph && ro.attached && ro.hasSize ? ro : null;
  }

  RenderBox? get _selfBox {
    final box = context.findRenderObject() as RenderBox?;
    return box != null && box.attached && box.hasSize ? box : null;
  }

  void _onSelectionChanged() {
    if (!mounted) return;
    final show = _selection.menuVisible;
    if (show && !_menuPortal.isShowing) {
      _menuPortal.show();
    } else if (!show && _menuPortal.isShowing) {
      _menuPortal.hide();
    }
    setState(() {});
  }

  /// Handles ride along with the text; the menu steps aside mid-scroll.
  void _onScrollForSelection(ScrollNotification n) {
    if (!_selection.isActive) return;
    if (n is ScrollStartNotification) _selection.menuHidden = true;
    if (n is ScrollEndNotification && _dragStartHandle == null) {
      _selection.menuHidden = false;
    }
    if (n is ScrollUpdateNotification) setState(() {});
  }

  /// The token under [global]. [strict] requires the point to be on a word;
  /// otherwise the nearest word of the nearest built paragraph is returned.
  int? _tokenAtGlobal(Offset global, {bool strict = false}) {
    int? best;
    var bestDistance = double.infinity;
    RenderParagraph? bestBox;
    for (final entry in _textKeys.entries) {
      final rp = _renderParagraph(entry.key);
      if (rp == null) continue;
      final local = rp.globalToLocal(global);
      final dy = local.dy < 0
          ? -local.dy
          : (local.dy > rp.size.height ? local.dy - rp.size.height : 0.0);
      if (dy < bestDistance) {
        bestDistance = dy;
        best = entry.key;
        bestBox = rp;
      }
    }
    if (best == null || bestBox == null) return null;
    if (strict && bestDistance > 6) return null;
    final local = bestBox.globalToLocal(global);
    final clamped = Offset(
      local.dx.clamp(0.0, bestBox.size.width),
      local.dy.clamp(0.5, math.max(0.5, bestBox.size.height - 0.5)),
    );
    final index = _charIndexFor(best);
    final pos = bestBox.getPositionForOffset(clamped);
    final int token = index
        .tokenAtChar(pos.offset)
        .clamp(
          index.firstToken,
          math.max(index.firstToken, index.endToken - 1),
        );
    if (strict) {
      final self = _selfBox;
      if (self == null) return null;
      final hit = _rangeRects(
        token,
        token + 1,
      ).any((r) => r.inflate(10).contains(self.globalToLocal(global)));
      if (!hit) return null;
    }
    return token;
  }

  /// Per-line rects of tokens `[start, end)` among the built paragraphs,
  /// in this view's coordinates.
  List<Rect> _rangeRects(int start, int end) {
    final self = _selfBox;
    if (self == null) return const [];
    final out = <Rect>[];
    final first = _paraIndexFor(start);
    final last = _paraIndexFor(math.max(start, end - 1));
    for (var i = first; i <= last; i++) {
      final rp = _renderParagraph(i);
      if (rp == null) continue;
      final index = _charIndexFor(i);
      final a = math.max(start, index.firstToken);
      final b = math.min(end, index.endToken);
      if (a >= b) continue;
      final boxes = rp.getBoxesForSelection(index.charSelection(a, b));
      final toSelf = rp.getTransformTo(self);
      for (final r in mergeLineBoxes(boxes)) {
        out.add(MatrixUtils.transformRect(toSelf, r));
      }
    }
    return out;
  }

  List<Rect> _selectionRects() {
    final r = _selection.range;
    return r == null ? const [] : _rangeRects(r.start, r.end);
  }

  Rect? _selectionAnchor() {
    final self = _selfBox;
    if (self == null) return null;
    final viewport = Offset.zero & self.size;
    final visible = [
      for (final r in _selectionRects())
        if (r.overlaps(viewport)) r.intersect(viewport),
    ];
    if (visible.isEmpty) return null;
    final bounds = visible.reduce((a, b) => a.expandToInclude(b));
    return Rect.fromPoints(
      self.localToGlobal(bounds.topLeft),
      self.localToGlobal(bounds.bottomRight),
    );
  }

  void _onLongPressStart(Offset global) {
    if (_handleTouched) return;
    final token = _tokenAtGlobal(global, strict: true);
    if (token == null) return;
    Haptics.press();
    _pressAnchor = token;
    _selection
      ..select(TokenRange(token, token + 1))
      ..menuHidden = true;
    widget.annotationHost?.onSelectionStarted?.call();
  }

  void _onLongPressMove(Offset global) {
    final anchor = _pressAnchor;
    if (anchor == null) return;
    final token = _tokenAtGlobal(global);
    if (token == null) return;
    final next = rangeBetween(anchor, token);
    if (next != _selection.range) {
      Haptics.tick();
      _selection.extend(next);
    }
  }

  void _onLongPressEnd() {
    if (_pressAnchor == null) return;
    _pressAnchor = null;
    _selection.menuHidden = false;
  }

  bool _openHighlightAt(Offset global) {
    if (_highlights.isEmpty) return false;
    final token = _tokenAtGlobal(global, strict: true);
    if (token == null) return false;
    for (final h in _highlights) {
      if (h.startToken > token) break;
      if (token < h.endToken) {
        Haptics.tick();
        _selection.select(
          TokenRange(h.startToken, h.endToken),
          highlightId: h.id,
        );
        widget.annotationHost?.onSelectionStarted?.call();
        return true;
      }
    }
    return false;
  }

  void _onHandleDown(bool start, Offset global) {
    final self = _selfBox;
    final rects = _selectionRects();
    if (self == null || rects.isEmpty) return;
    _handleTouched = true;
    _dragStartHandle = start;
    final caret = start
        ? Offset(rects.first.left + 1, rects.first.center.dy)
        : Offset(rects.last.right - 1, rects.last.center.dy);
    _grabDelta = self.localToGlobal(caret) - global;
    _selection.menuHidden = true;
  }

  void _onHandleMove(Offset global) {
    final start = _dragStartHandle;
    final range = _selection.range;
    final self = _selfBox;
    if (start == null || range == null || self == null) return;
    // Dragging a handle against the top or bottom edge scrolls the book.
    final y = self.globalToLocal(global).dy;
    if (_scroll.hasClients) {
      final pos = _scroll.position;
      final edge = y < 48 ? -1 : (y > self.size.height - 48 ? 1 : 0);
      if (edge != 0) {
        _scroll.jumpTo(
          (pos.pixels + edge * 10).clamp(0.0, pos.maxScrollExtent),
        );
      }
    }
    final token = _tokenAtGlobal(global + _grabDelta);
    if (token == null) return;
    final next = dragHandle(range, start: start, token: token);
    if (next != range) {
      Haptics.tick();
      _selection.extend(next);
    }
  }

  void _onHandleUp() {
    _dragStartHandle = null;
    _selection.menuHidden = false;
    scheduleMicrotask(() => _handleTouched = false);
  }

  /// The live selection, for tests.
  @visibleForTesting
  ReaderSelection get debugSelection => _selection;

  /// Line rects of `[start, end)` among built paragraphs, for tests.
  @visibleForTesting
  List<Rect> debugRangeRects(int start, int end) => _rangeRects(start, end);

  AnnotationActions _actions() => AnnotationActions(
    ref: ref,
    context: context,
    book: widget.book,
    tokens: _tokens,
    selection: _selection,
    host: widget.annotationHost,
    anchor: _selectionAnchor,
  );

  Widget _menu(BuildContext overlayContext) {
    final anchor = _selectionAnchor();
    if (anchor == null || _resizeSettle != null) {
      return const SizedBox.shrink();
    }
    return SelectionMenuOverlay(
      anchor: anchor,
      child: SelectionMenuAppear(
        key: ValueKey(_selection.highlightId ?? -1),
        child: _actions().buildMenu(),
      ),
    );
  }

  List<Widget> _handles(KaTheme ka) {
    final range = _selection.range;
    if (range == null || _selection.isEditing) return const [];
    // Mid-resize the text is re-wrapping under them; back once it settles.
    if (_resizeSettle != null) return const [];
    final rects = _selectionRects();
    if (rects.isEmpty) return const [];
    final startShown = _renderParagraph(_paraIndexFor(range.start)) != null;
    final endShown = _renderParagraph(_paraIndexFor(range.end - 1)) != null;
    return [
      if (startShown)
        SelectionHandle(
          start: true,
          line: rects.first,
          color: ka.accent,
          onDragStart: (g) => _onHandleDown(true, g),
          onDragUpdate: _onHandleMove,
          onDragEnd: _onHandleUp,
        ),
      if (endShown)
        SelectionHandle(
          start: false,
          line: rects.last,
          color: ka.accent,
          onDragStart: (g) => _onHandleDown(false, g),
          onDragUpdate: _onHandleMove,
          onDragEnd: _onHandleUp,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final settings = ref.watch(settingsProvider);
    final bookmarks =
        ref.watch(bookmarksProvider(widget.book.id)).value ??
        const <Bookmark>[];
    // Paragraph index -> its bookmark, for the margin glyph and toggling.
    final marked = <int, Bookmark>{
      for (final b in bookmarks) _paraIndexFor(b.tokenIndex): b,
    };
    final highlights =
        ref.watch(highlightsProvider(widget.book.id)).value ??
        const <Highlight>[];
    if (!identical(highlights, _highlights)) _highlights = highlights;
    final markStyle = MarkStyle(
      paper: ka.brightness,
      selection: ka.accent.withValues(alpha: 0.24),
    );
    final selection = _selection.isEditing ? null : _selection.range;

    // Typography or the window may have changed the estimated pages.
    WidgetsBinding.instance.addPostFrameCallback((_) => _publishStatus());

    final guideOn = settings.lineGuideEnabled;
    if (!guideOn && _autoScrolling) {
      // The guide was switched off from the sheet mid-scroll.
      _guideTicker?.stop();
    }

    final list = AnimatedOpacity(
      opacity: _settled ? 1 : 0,
      duration: const Duration(milliseconds: 140),
      child: ListView.builder(
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(800),
        padding: EdgeInsets.fromLTRB(
          bookListInset(settings),
          56,
          bookListInset(settings),
          48,
        ),
        itemCount: _paragraphs.length,
        itemBuilder: (context, i) {
          final slice = _paragraphs[i];
          return _NormalParagraphTile(
            index: i,
            slice: slice,
            previous: i > 0 ? _paragraphs[i - 1] : null,
            next: i + 1 < _paragraphs.length ? _paragraphs[i + 1] : null,
            tokens: _tokens,
            bookmarked: marked.containsKey(i),
            settings: settings,
            ka: ka,
            registry: _tiles,
            textKeys: _textKeys,
            charIndexes: _charIndex,
            marks: marksIn(highlights, slice.startToken, slice.endToken),
            selection:
                selection != null &&
                    selection.overlaps(slice.startToken, slice.endToken)
                ? selection
                : null,
            markStyle: markStyle,
            onLongPressStart: _onLongPressStart,
            onLongPressMove: _onLongPressMove,
            onLongPressEnd: _onLongPressEnd,
          );
        },
      ),
    );

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        _noteUserScroll(n);
        if (n is ScrollEndNotification) {
          _trackPosition();
          _snapToGuide();
        }
        _onScrollForSelection(n);
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Runs in layout, before the list re-wraps: the old geometry is
          // still there to pin the top line to.
          _onLayoutWidth(constraints.maxWidth);
          final viewport = constraints.maxHeight;
          final bandHeight =
              bookLineExtent(settings, MediaQuery.textScalerOf(context)) *
                  settings.lineGuideLines +
              settings.lineGuidePadding * 2;
          // The text column (the tiles carry 14px of their own padding).
          final textInset = bookListInset(settings) + 14;
          // The band's first line sits on this line; the text settles so
          // a real line lands exactly in it (see [_snapToGuide]).
          final bandTop = _guideLineTop(viewport) - settings.lineGuidePadding;
          // Translucent tap layer under the list: toggles the chrome (or
          // steps the Line Guide) without blocking scroll drags or the
          // paragraphs' bookmark long-press.
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTapUp: (d) {
              if (_handleTouched) return;
              // While something is selected a tap only puts it down.
              if (_selection.isActive) {
                _selection.clear();
                return;
              }
              if (_openHighlightAt(d.globalPosition)) return;
              if (guideOn && settings.lineGuideTapToMove) {
                _onGuideTap(d, viewport, bandTop, bandHeight);
              } else {
                widget.onSurfaceTap?.call();
              }
            },
            child: Stack(
              children: [
                Positioned.fill(
                  child: OverlayPortal(
                    controller: _menuPortal,
                    overlayChildBuilder: _menu,
                    child: list,
                  ),
                ),
                if (guideOn)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: LineGuideVeil(
                        bandTop: bandTop,
                        bandHeight: bandHeight,
                        look: LineGuideLook.of(settings, ka),
                        left: textInset,
                        textLeft: textInset,
                        textRight: constraints.maxWidth - textInset,
                        playing: _autoScrolling,
                      ),
                    ),
                  ),
                ..._handles(ka),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A line of text pinned through a resize: [token]'s line stays [y] below
/// the top of the viewport.
class _ScrollAnchor {
  const _ScrollAnchor({
    required this.paragraph,
    required this.token,
    required this.y,
  });
  final int paragraph;
  final int token;
  final double y;
}

/// A scroll controller whose position can re-pin the reading line inside
/// the viewport's own layout pass — so a re-wrapped page is corrected
/// before it is ever painted (a post-frame jump would show one wrong frame
/// per resize frame: jitter).
class _AnchoredScrollController extends ScrollController {
  _AnchoredScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    required this.correction,
    required this.onMoved,
  });

  final double? Function() correction;
  final VoidCallback onMoved;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _AnchoredScrollPosition(
    physics: physics,
    context: context,
    initialPixels: initialScrollOffset,
    keepScrollOffset: keepScrollOffset,
    oldPosition: oldPosition,
    debugLabel: debugLabel,
    correction: correction,
    onMoved: onMoved,
  );
}

class _AnchoredScrollPosition extends ScrollPositionWithSingleContext {
  _AnchoredScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
    required this.correction,
    required this.onMoved,
  });

  final double? Function() correction;
  final VoidCallback onMoved;

  /// Corrections in the current layout pass; the viewport allows only a
  /// handful of re-layouts, and one or two always converge.
  int _corrections = 0;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    if (!super.applyContentDimensions(minScrollExtent, maxScrollExtent)) {
      return false;
    }
    final delta = _corrections < 3 ? correction() : null;
    if (delta != null && delta.abs() > 0.5) {
      final target = (pixels + delta).clamp(minScrollExtent, maxScrollExtent);
      if ((target - pixels).abs() > 0.5) {
        _corrections++;
        correctPixels(target);
        return false; // lay out again at the pinned offset
      }
    }
    _corrections = 0;
    return true;
  }

  // Drags and flings go through setPixels; jumps and wheel scrolls through
  // forcePixels. A correction (correctPixels) is neither.
  @override
  double setPixels(double newPixels) {
    if (newPixels != pixels) onMoved();
    return super.setPixels(newPixels);
  }

  @override
  void forcePixels(double value) {
    if (value != pixels) onMoved();
    super.forcePixels(value);
  }
}

/// One paragraph in Normal mode. Registers its context with the list for
/// position tracking (and its text with the selection geometry), paints its
/// highlights under/over the text, and reports long-presses for selection.
class _NormalParagraphTile extends StatefulWidget {
  const _NormalParagraphTile({
    required this.index,
    required this.slice,
    required this.previous,
    required this.next,
    required this.tokens,
    required this.bookmarked,
    required this.settings,
    required this.ka,
    required this.registry,
    required this.textKeys,
    required this.charIndexes,
    required this.marks,
    required this.selection,
    required this.markStyle,
    required this.onLongPressStart,
    required this.onLongPressMove,
    required this.onLongPressEnd,
  });

  final int index;
  final ParagraphSlice slice;
  final ParagraphSlice? previous;
  final ParagraphSlice? next;
  final List<Token> tokens;
  final bool bookmarked;
  final AppSettings settings;
  final KaTheme ka;

  /// Shared index → context map owned by the list. Registration follows the
  /// widget's index because the list recycles elements: a tile that starts
  /// as paragraph 5 can be rebuilt as paragraph 40 after a long jump.
  final Map<int, BuildContext> registry;

  /// Shared index → text key map, registered the same way.
  final Map<int, GlobalKey> textKeys;

  /// Shared index → token/char map. The tile writes the map of its text
  /// *as laid out* (a wrapped verse line carries an indent placeholder), so
  /// the view's hit-testing and highlight geometry read the same offsets.
  final Map<int, TokenCharIndex> charIndexes;
  final List<PaintedMark> marks;
  final TokenRange? selection;
  final MarkStyle markStyle;

  final void Function(Offset global) onLongPressStart;
  final void Function(Offset global) onLongPressMove;
  final VoidCallback onLongPressEnd;

  @override
  State<_NormalParagraphTile> createState() => _NormalParagraphTileState();
}

class _NormalParagraphTileState extends State<_NormalParagraphTile> {
  final GlobalKey _textKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.registry[widget.index] = context;
    widget.textKeys[widget.index] = _textKey;
  }

  @override
  void didUpdateWidget(_NormalParagraphTile old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      if (identical(old.registry[old.index], context)) {
        old.registry.remove(old.index);
      }
      if (identical(old.textKeys[old.index], _textKey)) {
        old.textKeys.remove(old.index);
      }
      widget.registry[widget.index] = context;
      widget.textKeys[widget.index] = _textKey;
    }
  }

  @override
  void dispose() {
    if (identical(widget.registry[widget.index], context)) {
      widget.registry.remove(widget.index);
    }
    if (identical(widget.textKeys[widget.index], _textKey)) {
      widget.textKeys.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = widget.ka;
    final slice = widget.slice;
    final scaler = MediaQuery.textScalerOf(context);
    final hasMarks = widget.marks.isNotEmpty || widget.selection != null;

    _TileMarksPainter painter(TokenCharIndex index, bool over) =>
        _TileMarksPainter(
          textKey: _textKey,
          charIndex: index,
          marks: widget.marks,
          selection: widget.selection,
          style: widget.markStyle,
          over: over,
        );

    final text = BookParagraphText(
      slice: slice,
      tokens: widget.tokens,
      settings: widget.settings,
      color: ka.readerInk,
      textKey: _textKey,
      decorate: (text, index) {
        widget.charIndexes[widget.index] = index;
        if (!hasMarks) return text;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(child: CustomPaint(painter: painter(index, false))),
            text,
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: painter(index, true)),
              ),
            ),
          ],
        );
      },
    );
    final ornament = bookOrnamentAbove(slice, widget.settings, ka, scaler);

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: kQuickLongPress),
              (l) => l
                ..onLongPressStart = ((d) =>
                    widget.onLongPressStart(d.globalPosition))
                ..onLongPressMoveUpdate = ((d) =>
                    widget.onLongPressMove(d.globalPosition))
                ..onLongPressEnd = ((_) => widget.onLongPressEnd()),
            ),
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?ornament,
          Container(
            margin: bookTileMargin(
              slice,
              previous: widget.previous,
              next: widget.next,
              em: scaler.scale(widget.settings.bookFontSize),
              base: bookTileBase(widget.settings),
            ),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: widget.bookmarked ? ka.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: widget.bookmarked
                  ? Border(left: BorderSide(color: ka.accent, width: 2.5))
                  : null,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: text),
                if (widget.bookmarked) ...[
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Icon(
                      context.icons.bookmarkFilled,
                      size: 16,
                      color: ka.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints a tile's highlight washes (under the text) or underlines and note
/// glyphs (over it), from the text's own [RenderParagraph] geometry.
class _TileMarksPainter extends CustomPainter {
  _TileMarksPainter({
    required this.textKey,
    required this.charIndex,
    required this.marks,
    required this.selection,
    required this.style,
    required this.over,
  });

  final GlobalKey textKey;

  final TokenCharIndex charIndex;
  final List<PaintedMark> marks;
  final TokenRange? selection;
  final MarkStyle style;
  final bool over;

  @override
  void paint(Canvas canvas, Size size) {
    final rp = textKey.currentContext?.findRenderObject();
    if (rp is! RenderParagraph || !rp.hasSize) return;
    List<Rect> rectsFor(int start, int end) {
      final a = math.max(start, charIndex.firstToken);
      final b = math.min(end, charIndex.endToken);
      if (a >= b) return const [];
      return mergeLineBoxes(
        rp.getBoxesForSelection(charIndex.charSelection(a, b)),
      );
    }

    if (over) {
      paintMarkOverlays(canvas, marks: marks, style: style, rectsFor: rectsFor);
    } else {
      paintMarkWashes(
        canvas,
        marks: marks,
        selection: selection,
        style: style,
        rectsFor: rectsFor,
      );
    }
  }

  @override
  bool shouldRepaint(_TileMarksPainter old) =>
      old.selection != selection ||
      old.style != style ||
      old.over != over ||
      old.charIndex != charIndex ||
      !_sameMarks(old.marks, marks);

  static bool _sameMarks(List<PaintedMark> a, List<PaintedMark> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The bookmark list for a book, as a bottom sheet. Tapping an entry jumps
/// the Normal view there; the trash icon deletes it.
Future<void> showBookmarksSheet(
  BuildContext context, {
  required String bookId,
  required void Function(int tokenIndex) onJump,
}) {
  final ka = KaTheme.of(context);
  final l10n = AppLocalizations.of(context)!;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Consumer(
        builder: (context, ref, _) {
          final bookmarks =
              ref.watch(bookmarksProvider(bookId)).value ?? const <Bookmark>[];
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.6,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    l10n.bookmarksHeader,
                    style: ka
                        .ui(size: 11, weight: FontWeight.w600)
                        .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                  ),
                ),
                if (bookmarks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                    child: Text(
                      l10n.noBookmarksYet,
                      style: ka
                          .ui(size: 13.5)
                          .copyWith(color: ka.inkMuted, height: 1.5),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 12),
                      itemCount: bookmarks.length,
                      separatorBuilder: (_, _) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Divider(height: 1, color: ka.hairline),
                      ),
                      itemBuilder: (context, i) => _BookmarkRow(
                        bookmark: bookmarks[i],
                        ka: ka,
                        onTap: () {
                          Haptics.tap();
                          Navigator.of(sheetContext).pop();
                          onJump(bookmarks[i].tokenIndex);
                        },
                        onDelete: () {
                          Haptics.tick();
                          ref
                              .read(libraryRepositoryProvider)
                              .removeBookmark(bookmarks[i].id);
                        },
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _BookmarkRow extends StatelessWidget {
  const _BookmarkRow({
    required this.bookmark,
    required this.ka,
    required this.onTap,
    required this.onDelete,
  });

  final Bookmark bookmark;
  final KaTheme ka;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                context.icons.bookmarkFilled,
                size: 17,
                color: ka.accent,
              ),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    bookmark.preview,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(size: 13.5).copyWith(height: 1.35),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    formatShortDate(context, bookmark.createdAt),
                    style: ka.ui(size: 11).copyWith(color: ka.inkFaint),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: AppLocalizations.of(context)!.deleteBookmark,
              onPressed: onDelete,
              icon: Icon(context.icons.delete, size: 18, color: ka.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}
