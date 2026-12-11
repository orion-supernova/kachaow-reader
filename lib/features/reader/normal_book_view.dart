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
import 'book_scroll_kit.dart';
import 'book_typography.dart';
import 'figures/book_figures.dart';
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
    this.handoff,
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

  /// The line at the top of the text block right now — the page's first
  /// line, or the scroll's first line wholly below the header band — with
  /// the cursor moved onto it. The other layout opens on it at the same
  /// height (see [BookHandoff]).
  final BookHandoff? Function()? handoff;
}

/// A Pages ⇄ Scroll handoff: the token whose line was at the top of the
/// text block, and that line's top in global (screen) coordinates. The
/// incoming surface sets the same line at the same height.
class BookHandoff {
  const BookHandoff({required this.token, required this.y});

  final int token;
  final double y;

  @override
  String toString() => 'BookHandoff($token @ $y)';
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

  /// The handoff waiting for the next surface (set by [captureHandoff]).
  BookHandoff? _handoff;

  /// Asks the outgoing surface for its top line and moves the cursor onto
  /// it; the incoming surface claims it with [takeHandoff].
  BookHandoff? captureHandoff() => _handoff = _hooks?.handoff?.call();

  /// The pending handoff, if it still describes [cursor]; consumed.
  BookHandoff? takeHandoff(int cursor) {
    final h = _handoff;
    _handoff = null;
    return h != null && h.token == cursor ? h : null;
  }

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

/// Seconds the auto-paced guide lets the eye rest on a picture it glides
/// past on a scrolling surface.
const double kGuidePictureLook = 1.4;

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
    this.headerVisible = true,
    this.chromeVisible = true,
    this.onGuidePlayback,
    this.figures,
  });

  final Book book;

  /// Whether the reader's controls are showing. With them away, a tap on
  /// the Line Guide's band brings them back before it does anything else,
  /// so the guide can never trap the reader (in full screen above all).
  final bool chromeVisible;

  /// The Line Guide's auto-pace started (true) or stopped (false) at the
  /// reader's hand — the host tucks its chrome away or brings it back.
  final ValueChanged<bool>? onGuidePlayback;

  /// The book's illustrations, set after the paragraphs they follow.
  final BookFigures? figures;

  /// Whether the running head shows in the header band (the reader's own
  /// title line takes its place while the chrome is up).
  final bool headerVisible;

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
    // A Pages → Scroll switch hands over the page's top line: open with
    // that line exactly where the page showed it.
    final handoff = widget.normalController?.takeHandoff(
      widget.controller.index,
    );
    final seed = handoff == null ? widget.initialOffset : null;
    _scroll = AnchoredScrollController(
      initialScrollOffset: seed ?? 0,
      keepScrollOffset: false,
      correction: _anchorCorrection,
      onMoved: _releaseAnchor,
    )..addListener(_reportScroll);
    _settled = seed != null;
    _attach();
    _selection.addListener(_onSelectionChanged);
    widget.controller.currentIndex.addListener(_publishStatus);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (handoff != null) {
        _revealToken(handoff.token, globalY: handoff.y, animate: false);
      } else if (seed != null) {
        // The other surface's bottom padding differs, so an offset from the
        // very end of the book can exceed this list's extent — clamp before
        // the bouncing physics turn it into a visible settle.
        final pos = _scroll.position;
        if (pos.pixels > pos.maxScrollExtent) {
          _scroll.jumpTo(pos.maxScrollExtent);
        }
      } else {
        _revealToken(widget.controller.index, animate: false);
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
  ScrollAnchor? _anchor;

  /// Releases [_anchor] once the width has held still.
  Timer? _resizeSettle;

  static const Duration _resizeSettleDelay = Duration(milliseconds: 200);

  /// The first line of text at (or just below) the top of the viewport,
  /// read off the current layout.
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
      final lineTop = _lineTopOf(para, index, token);
      if (lineTop == null) return null;
      return ScrollAnchor(paragraph: i, token: token, y: top + lineTop);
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
    final viewport = viewportOf(para);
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
    final viewport = viewportOf(para);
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
      handoff: _handoffOut,
    ),
  );

  // ---- The reading line -----------------------------------------------
  //
  // A scroll's "top of the page" is the first line wholly below the header
  // band — the band a page keeps for its running head. That line is where
  // the cursor sits after a scroll, where a jump or a Pages → Scroll switch
  // puts the line it opens on, and what Scroll → Pages hands back.

  /// Paragraph indexes with a laid-out text, in reading order.
  List<int> _builtParagraphs() => _textKeys.keys.toList()..sort();

  /// The first line wholly below the header band, in this view's
  /// coordinates.
  ScrollLine? _readingLine() {
    final self = _selfBox;
    if (self == null) return null;
    return firstLineAtOrBelow(
      y: kBookHeaderBand,
      built: _builtParagraphs(),
      paragraphOf: _renderParagraph,
      indexOf: (i) => _charIndex[i],
      ref: self,
    );
  }

  /// The top of [token]'s line in this view's coordinates, once its
  /// paragraph is laid out.
  double? _tokenTop(int token) {
    final self = _selfBox;
    final i = _paraIndexFor(token);
    final rp = _renderParagraph(i);
    final index = _charIndex[i];
    if (self == null || rp == null || index == null) return null;
    final top = tokenLineTop(rp, index, token);
    if (top == null) return null;
    return rp.localToGlobal(Offset(0, top), ancestor: self).dy;
  }

  /// The top of [token]'s line on screen (global), for tests.
  @visibleForTesting
  double? debugGlobalLineTopOf(int token) {
    final self = _selfBox;
    final y = _tokenTop(token);
    if (self == null || y == null) return null;
    return self.localToGlobal(Offset(0, y)).dy;
  }

  /// The reading line (token, global top), for tests.
  @visibleForTesting
  (int, double)? debugReadingLine() {
    final self = _selfBox;
    final line = _readingLine();
    if (self == null || line == null) return null;
    return (line.token, self.localToGlobal(Offset(0, line.top)).dy);
  }

  /// Scroll → Pages: the reading line, with the cursor moved onto it
  /// (kept where it is when it already sits on that line).
  BookHandoff? _handoffOut() {
    final self = _selfBox;
    if (self == null || !_settled) return null;
    final line = _readingLine();
    if (line == null) return null;
    final c = widget.controller;
    final cursorTop = _tokenTop(c.index);
    final onLine =
        cursorTop != null &&
        (cursorTop - line.top).abs() < 1 &&
        _paraIndexFor(c.index) == line.paragraph;
    if (!onLine) {
      c.seekTo(line.token);
      _reportScroll();
    }
    return BookHandoff(
      token: c.index,
      y: self.localToGlobal(Offset(0, line.top)).dy,
    );
  }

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
    return _chapters[lo].title ?? widget.book.title;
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
  // moves under. Steps scroll by exactly one body line; auto-pace moves
  // the text a line at a time at the reader's target WPM — a short eased
  // glide to the next line, then a rest while it is read — so a real line
  // always sits in the band instead of the band straddling two.

  Ticker? _guideTicker;
  Duration _lastTick = Duration.zero;

  /// Auto-pace: the glide in flight (from, to, seconds in), or null while
  /// a line rests in the band.
  (double, double, double)? _glide;

  /// Seconds the glide in flight takes.
  double _glideTime = 0;

  /// Seconds the line in the band still rests before the next glide.
  double _rest = 0;

  /// The side margin the text is set with (from the last layout).
  double _textMargin = 24;

  /// The band's top, as a fraction of the viewport.
  static const double _bandFraction = 0.3;

  /// Where the band's first line of text starts, in this view.
  double _guideLineTop(double viewport) =>
      (viewport * _bandFraction).roundToDouble();

  /// After a scroll comes to rest with the guide on, nudges the text so
  /// a real line sits exactly in the band (the band never straddles two
  /// lines). Auto-advance glides on regardless; it settles when stopped.
  void _snapToGuide() {
    if (!mounted) return;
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
      _glide = null;
      // A glide stopped halfway settles onto a line.
      WidgetsBinding.instance.addPostFrameCallback((_) => _snapToGuide());
    } else {
      _lastTick = Duration.zero;
      _glide = null;
      // A line first: the text settles into the band, then rests for as
      // long as it takes to read before the first glide.
      final self = _selfBox;
      if (self != null && _scroll.hasClients) {
        final delta = _nearestLineDelta(self, _guideLineTop(self.size.height));
        if (delta != null && delta.abs() >= 0.5) {
          final pos = _scroll.position;
          _scroll.jumpTo((pos.pixels + delta).clamp(0.0, pos.maxScrollExtent));
        }
      }
      _rest = _lineExtent() / _autoPixelsPerSecond();
      ticker.start();
    }
    Haptics.tap();
    setState(() {});
    widget.onGuidePlayback?.call(ticker.isActive);
  }

  /// The average auto-pace speed, in pixels a second, for the guide's WPM.
  double _autoPixelsPerSecond() {
    final s = ref.read(settingsProvider);
    final width = _selfBox?.size.width ?? MediaQuery.sizeOf(context).width;
    return autoScrollPixelsPerSecond(
      wpm: s.lineGuideWpm,
      lineExtent: _lineExtent(),
      textWidth: width - _textMargin * 2,
      fontSize: MediaQuery.textScalerOf(context).scale(s.bookFontSize),
    );
  }

  /// Auto-pace, one frame: a glide eases toward the next line; a resting
  /// line counts down, then the next glide starts. A step is as long as
  /// the distance at the average speed — a paragraph gap takes a moment
  /// longer, as the eye takes it — of which the glide is a short part.
  void _onAutoScrollTick(Duration elapsed) {
    if (!mounted || !_scroll.hasClients) return;
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (dt <= 0 || dt > 0.25) return; // first frame or a stall
    final pos = _scroll.position;
    final glide = _glide;
    if (glide != null) {
      final (from, to, t0) = glide;
      final t = t0 + dt;
      final f = _glideTime <= 0 ? 1.0 : (t / _glideTime).clamp(0.0, 1.0);
      _userMoved = true;
      _scroll.jumpTo(from + (to - from) * Curves.easeInOutCubic.transform(f));
      if (f >= 1) {
        _glide = null;
      } else {
        _glide = (from, to, t);
      }
      return;
    }
    _rest -= dt;
    if (_rest > 0) return;
    final self = _selfBox;
    if (self == null) return;
    final band = _guideLineTop(self.size.height);
    final next = firstLineAtOrBelow(
      y: band + 1.5,
      built: _builtParagraphs(),
      paragraphOf: _renderParagraph,
      indexOf: (i) => _charIndex[i],
      ref: self,
    );
    final delta = next == null ? null : next.top - band;
    if (delta == null || delta <= 0 || pos.pixels >= pos.maxScrollExtent) {
      _guideTicker?.stop();
      setState(() {});
      // The end of the book: the controls come back with the pause.
      widget.onGuidePlayback?.call(false);
      return;
    }
    final to = math.min(pos.pixels + delta, pos.maxScrollExtent);
    // A step far longer than any paragraph gap is a picture between the
    // lines: it gets a short look, not the time its height would take to
    // read as text (so the pace never stalls on an illustration).
    final pps = _autoPixelsPerSecond();
    final ordinary = _lineExtent() * 4;
    final step = delta <= ordinary
        ? delta / pps
        : ordinary / pps + kGuidePictureLook;
    _glideTime = MediaQuery.disableAnimationsOf(context)
        ? 0
        : math.min(0.32, step * 0.45);
    _rest = math.max(0.0, step - _glideTime);
    _glide = (pos.pixels, to, 0);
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
    } else if (ref.read(settingsProvider).lineGuideAutoPace &&
        (widget.chromeVisible || _autoScrolling)) {
      // Playing: the tap pauses (and the controls come back). Paused with
      // the controls showing: it plays. Paused with them away: it only
      // brings them back — the band is always a way to the controls.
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
    _revealToken(tokenIndex);
  }

  /// The reader has moved the list themselves (a drag, a fling, the wheel,
  /// a line step, auto-pace) since it was last placed programmatically.
  /// Only then does the scroll position say anything about where they are:
  /// the cold-entry reveal and a jump's converging scrolls settle on
  /// lines that may still be laid out from estimates, and tracking them
  /// would pull the exact cursor back to an earlier line.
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

  /// Scrolls so [token]'s line sits at the top of the text block — just
  /// under the header band, as a page would open on it — or, with
  /// [globalY], at that height on screen (a Pages → Scroll handoff). Far
  /// targets aren't built yet, so this estimates by list fraction and
  /// retries frame by frame until the paragraph lays out (the same
  /// converging approach as the guided view), then places the line to the
  /// pixel and checks it once more after the list has settled.
  void _revealToken(
    int token, {
    double? globalY,
    bool animate = true,
    int attempts = 40,
    double stallStride = 1,
  }) {
    if (!mounted) return;
    if (!_scroll.hasClients || _paragraphs.isEmpty) {
      _finishSettling();
      return;
    }
    final index = _paraIndexFor(token);
    final self = _selfBox;
    final top = _tokenTop(token);
    if (top != null && self != null) {
      final target = globalY == null
          ? kBookHeaderBand
          : self.globalToLocal(Offset(0, globalY)).dy;
      final pos = _scroll.position;
      final to = (pos.pixels + top - target).clamp(0.0, pos.maxScrollExtent);
      if ((to - pos.pixels).abs() < 0.5) {
        _finishSettling();
        return;
      }
      if (animate && _settled && !MediaQuery.disableAnimationsOf(context)) {
        _scroll.animateTo(
          to,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
        _finishSettling();
        return;
      }
      _scroll.jumpTo(to);
      // Paragraphs newly built above can still shift what the jump
      // measured: look once more on the next frame.
      if (attempts > 0) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _revealToken(
            token,
            globalY: globalY,
            animate: false,
            attempts: math.min(attempts - 1, 3),
          ),
        );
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
      (_) => _revealToken(
        token,
        globalY: globalY,
        animate: animate,
        attempts: attempts - 1,
        stallStride: nextStride,
      ),
    );
  }

  /// Writes the reading line back to the shared cursor. Called when a
  /// scroll settles and when the host flushes on a mode switch.
  ///
  /// "Being read" = the first line wholly below the header band — the same
  /// line a jump or a Pages switch opens on, so placing and tracking agree
  /// and a switch never starts a line (or a paragraph) early. While the
  /// cursor is still on that line its exact word is kept.
  void _trackPosition() {
    if (!_userMoved) return;
    final line = _readingLine();
    if (line == null) return;
    final from = widget.controller.index;
    final cursorTop = _tokenTop(from);
    if (cursorTop != null &&
        (cursorTop - line.top).abs() < 1 &&
        _paraIndexFor(from) == line.paragraph) {
      return;
    }
    final to = line.token;
    if (to == from) return;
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

    final scaler = MediaQuery.textScalerOf(context);
    final typography = bookTypographyFor(settings, ka, scaler);
    final insets = MediaQuery.paddingOf(context);

    Widget listFor(double margin) => AnimatedOpacity(
      opacity: _settled ? 1 : 0,
      duration: const Duration(milliseconds: 140),
      child: ListView.builder(
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(800),
        // The page's header band above the first line, its footer band
        // below the last: the scroll is set like a page.
        padding: const EdgeInsets.only(
          top: kBookHeaderBand,
          bottom: kBookFooterBand + 8,
        ),
        itemCount: _paragraphs.length,
        itemBuilder: (context, i) {
          final slice = _paragraphs[i];
          final tile = _NormalParagraphTile(
            index: i,
            slice: slice,
            previous: i > 0 ? _paragraphs[i - 1] : null,
            typography: typography,
            margin: margin,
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
          return bookScrollItem(
            tile: tile,
            paragraph: i,
            figures: widget.figures,
            typography: typography,
            margin: margin,
          );
        },
      ),
    );

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        _noteUserScroll(n);
        if (n is ScrollEndNotification) {
          // A scroll ends inside the gesture that ended it, before the
          // list has been laid out at its final offset: measure the lines
          // once it has.
          WidgetsBinding.instance
            ..addPostFrameCallback((_) {
              if (!mounted) return;
              _trackPosition();
              _snapToGuide();
            })
            ..scheduleFrame();
        }
        _onScrollForSelection(n);
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Runs in layout, before the list re-wraps: the old geometry is
          // still there to pin the top line to.
          _onLayoutWidth(constraints.maxWidth);
          // The page's own margins, so a line wraps exactly as it does on
          // a page of the same width.
          final margin = bookPageMargin(
            settings,
            constraints.maxWidth,
            insets: insets,
          );
          _textMargin = margin;
          final list = listFor(margin);
          final viewport = constraints.maxHeight;
          final bandHeight =
              bookLineExtent(settings, MediaQuery.textScalerOf(context)) *
                  settings.lineGuideLines +
              settings.lineGuidePadding * 2;
          // The text column.
          final textInset = margin;
          // The band's first line sits on this line; the text settles so
          // a real line lands exactly in it (see [_snapToGuide]).
          final bandTop = _guideLineTop(viewport) - settings.lineGuidePadding;
          // Translucent tap layer under the list: toggles the chrome (or
          // steps the Line Guide) without blocking scroll drags or the
          // paragraphs' bookmark long-press.
          //
          // Screen readers get one clear action instead of the raw tap
          // (which, synthesized at the corner, could step the guide or
          // open a highlight): with the controls away, "Show controls".
          final showControls =
              !widget.chromeVisible && widget.onSurfaceTap != null;
          return Semantics(
            container: true,
            label: showControls
                ? AppLocalizations.of(context)!.rx4ShowControls
                : null,
            onTap: showControls ? widget.onSurfaceTap : null,
            child: GestureDetector(
              excludeFromSemantics: true,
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
                  // The header band (running head) and a soft foot.
                  Positioned.fill(
                    child: ValueListenableBuilder<int>(
                      valueListenable: widget.controller.currentIndex,
                      builder: (context, index, _) => BookEdgeBands(
                        header: _chapterTitleAt(index),
                        showHeader: widget.headerVisible,
                      ),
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
            ),
          );
        },
      ),
    );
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
    required this.typography,
    required this.margin,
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
  final BookTypography typography;
  final double margin;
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
    // A bookmark marks the passage in the margin — a soft wash behind the
    // text, a rule at its edge, the ribbon in the outer margin — without
    // narrowing the text, so a bookmarked paragraph wraps like any other.
    final margin = widget.margin;
    final body = widget.bookmarked
        ? Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: -math.min(12.0, margin - 2),
                right: -math.min(12.0, margin - 2),
                top: -6,
                bottom: -6,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: ka.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        left: BorderSide(color: ka.accent, width: 2.5),
                      ),
                    ),
                  ),
                ),
              ),
              text,
              if (margin >= 22)
                Positioned(
                  top: 3,
                  right: -(margin - 4),
                  child: IgnorePointer(
                    child: Icon(
                      context.icons.bookmarkFilled,
                      size: 14,
                      color: ka.accent,
                    ),
                  ),
                ),
            ],
          )
        : text;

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
      child: BookScrollTile(
        slice: slice,
        previous: widget.previous,
        typography: widget.typography,
        margin: margin,
        ornamentColor: ka.inkFaint,
        child: body,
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
