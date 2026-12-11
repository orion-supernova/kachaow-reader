import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/haptics.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../data/db/app_database.dart';
import '../../../engine/rsvp_controller.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../providers.dart';
import '../annotations/annotation_painting.dart';
import '../annotations/reader_selection.dart';
import '../annotations/selection_handles.dart';
import '../annotations/selection_menu.dart';
import '../book_typography.dart';
import '../figures/book_figures.dart';
import '../figures/figure_view.dart';
import '../line_guide.dart';
import '../normal_book_view.dart';
import '../page_numbers.dart';
import '../reader_context.dart';
import 'book_layout.dart';
import 'page_painter.dart';
import 'page_turn.dart';
import 'page_turn_gesture.dart';
import 'resize_letterbox.dart';

/// Read mode, paged: the book set as real pages, turned with a curl, a
/// slide or a fade — one page at a time, or two facing pages (a spread) on
/// a wide landscape screen.
///
///  * tap the right third / left third — next / previous page (spread)
///  * tap the middle — show or hide the reader chrome
///  * swipe — the page follows the finger; release past ~⅓ (or flick) to
///    turn, otherwise it settles back
///  * long-press — select the word under the finger (keep holding and
///    drag to extend); handles then adjust it word by word, across lines,
///    across the two pages of a spread and — held at the page edge — onto
///    the next or previous page
///  * tap a highlight — its edit menu; tap anywhere else — clear the
///    selection (page turns pause while something is selected)
///
/// With the Line Guide on, taps above / below the band move it, a tap on
/// it toggles chrome (or auto-pace), and a long-press on it drags it. The
/// guide walks from a spread's left page onto its right page, and turns
/// the page by itself when it runs off the bottom of the last one.
///
/// On a spread the right page turns over from the right edge to the left,
/// showing the next spread's left page on its back, like a real book; a
/// backward turn brings that leaf back over to the right.
///
/// The shared reading cursor follows the page (or the guide's line), so
/// switching to any other mode picks up exactly where the eye was.
class PagedBookView extends ConsumerStatefulWidget {
  const PagedBookView({
    super.key,
    required this.book,
    required this.controller,
    required this.paragraphs,
    required this.chapters,
    this.normalController,
    this.onSurfaceTap,
    this.onActivity,
    this.onPageTurned,
    this.onCycleReadout,
    this.highlightQuery,
    this.annotationHost,
    this.chromeVisible = true,
    this.onGuidePlayback,
    this.figures,
  });

  final Book book;
  final RsvpController controller;
  final List<ParagraphSlice> paragraphs;
  final List<BookChapter> chapters;
  final NormalBookController? normalController;
  final VoidCallback? onSurfaceTap;
  final VoidCallback? onActivity;

  /// A page turn landed (not a guide step, not a jump).
  final VoidCallback? onPageTurned;

  /// A tap on the page's footer readout: cycle what it shows (the same
  /// app-wide [AppSettings.pageReadout] the reader's bottom bar shows).
  final VoidCallback? onCycleReadout;

  /// A search term to wash on the page (after a search jump).
  final String? highlightQuery;

  /// Search and chrome hooks for the selection menu.
  final AnnotationHost? annotationHost;

  /// Whether the reader's controls are showing. With them away, a tap on
  /// the Line Guide's band brings them back before it does anything else,
  /// so the guide can never trap the reader (in full screen above all).
  final bool chromeVisible;

  /// The Line Guide's auto-pace started (true) or stopped (false) at the
  /// reader's hand — the host tucks its chrome away or brings it back.
  final ValueChanged<bool>? onGuidePlayback;

  /// The book's illustrations, if it has any.
  final BookFigures? figures;

  @override
  ConsumerState<PagedBookView> createState() => _PagedBookViewState();
}

/// Everything a layout depends on; a change re-paginates.
class _LayoutKey {
  const _LayoutKey(
    this.size,
    this.typography,
    this.content,
    this.spread,
    this.figures,
  );
  final Size size;
  final BookTypography typography;
  final Rect content;
  final bool spread;

  /// The illustrations set among the pages (by identity).
  final BookFigures? figures;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      other.size == size &&
      other.typography == typography &&
      other.content == content &&
      other.spread == spread &&
      identical(other.figures, figures);

  @override
  int get hashCode => Object.hash(size, typography, content, spread);
}

/// What was on screen just before a settled resize re-laid the book out:
/// painted over the new layout and faded away, so the change of measure
/// reads as one soft crossfade instead of a jump. Owns [layout] until it
/// is dropped.
class _Ghost {
  _Ghost(this.layout, this.pages, this.frame, this.size);
  final BookLayout layout;
  final List<PlacedPage> pages;
  final PageFrame frame;
  final Size size;
}

/// How long the auto-paced line guide rests on a page that holds only
/// pictures before it turns on.
const Duration kGuidePictureDwell = Duration(milliseconds: 1800);

/// How long a surface size must hold still before the book is set again
/// for it. Every frame of a window drag, the macOS full-screen animation
/// or an iPad rotation would otherwise re-paginate (dropping frames, the
/// text jumping, a spread flipping between one and two pages mid-way).
const Duration kPagedResizeSettle = Duration(milliseconds: 180);

/// The crossfade from the pre-resize pages to the re-set ones.
const Duration kPagedResizeFade = Duration(milliseconds: 220);

/// A page on screen: which page, and how far from the surface's left edge
/// it is drawn (0, or one page width for a spread's right page).
class _Shown {
  const _Shown(this.ref, this.page, this.dx);
  final PageRef ref;
  final BookPage page;
  final double dx;
}

/// One line the Line Guide can rest on: a line of one of the pages shown.
class _GuideStop {
  const _GuideStop(this.shown, this.line);
  final _Shown shown;
  final int line;

  PageLine get pageLine => shown.page.lines[line];
}

/// An in-flight page turn.
///
/// The finger (and, for a curl, the fold) live in notifiers: a drag or a
/// settle moves them every frame and only the painter (or the slide / fade
/// transform) listens, so the pages themselves are never rebuilt mid-turn.
class _Turn {
  _Turn({
    required this.forward,
    required this.target,
    required this.grab,
    required this.turned,
    required this.style,
    required this.size,
  }) : _finger = ValueNotifier(forward ? grab : turned);

  /// Forward = the current page (spread) leaves; backward = the previous
  /// returns.
  final bool forward;

  /// The anchor page of what becomes current if the turn commits.
  final PageRef target;

  /// Where the turning sheet is held, and where the finger must reach for
  /// it to be fully turned away.
  final Offset grab;
  final Offset turned;
  final PageTurnStyle style;

  /// The surface the turn runs on.
  final Size size;

  final ValueNotifier<Offset> _finger;
  final ValueNotifier<CurlGeometry?> geometry = ValueNotifier(null);

  /// The fold for a finger position (curl style only).
  CurlGeometry? Function(Offset finger)? curlOf;

  ValueNotifier<Offset> get fingerListenable => _finger;
  Offset get finger => _finger.value;

  /// Moves the held edge, clamped to where a real page could follow.
  set finger(Offset f) {
    final clamped = clampTurnFinger(
      finger: f,
      grab: grab,
      turned: turned,
      size: size,
    );
    _finger.value = clamped;
    final curl = curlOf;
    if (curl != null) geometry.value = curl(clamped);
  }

  /// The furthest the drag got (progress), to tell a change of mind.
  double peak = 0;

  /// Curl textures and shader (curl style only). [backImage] is the page
  /// on the leaf's reverse (spreads only).
  ui.Image? frontImage;
  ui.Image? underImage;
  ui.Image? backImage;
  ui.FragmentShader? shader;

  // Settle animation.
  Offset animFrom = Offset.zero;
  Offset animTo = Offset.zero;
  bool arch = false;
  bool commit = false;
  Curve curve = Curves.easeInOutCubic;

  /// 0 = nothing turned, 1 = fully turned.
  double get progress {
    final span = grab.dx - turned.dx;
    if (span == 0) return 0;
    final p = forward
        ? (grab.dx - finger.dx) / span
        : (finger.dx - turned.dx) / span;
    return p.clamp(0.0, 1.0);
  }

  void dispose() {
    frontImage?.dispose();
    underImage?.dispose();
    backImage?.dispose();
    shader?.dispose();
  }
}

class _PagedBookViewState extends ConsumerState<PagedBookView>
    with TickerProviderStateMixin {
  BookLayout? _layout;
  _LayoutKey? _key;

  /// One page's frame. On a spread both pages share it, side by side.
  PageFrame? _frame;

  /// The whole reading surface (two page widths on a spread).
  Size _surfaceSize = Size.zero;
  bool _spread = false;

  /// The anchor of what's on screen: the page, or a spread's first page.
  PageRef _ref = const PageRef(0, 0);
  Timer? _paginate;

  /// The page-spread and margin settings the current layout was set with:
  /// a change to those (or to the typography) re-lays out at once, while a
  /// change of size alone waits for the resize to settle.
  PageSpread? _laidSpreadSetting;
  double? _laidMargin;

  /// Armed while the surface size differs from the laid-out one; fires
  /// once the size has held still for [kPagedResizeSettle].
  Timer? _resizeSettle;

  /// Set by [_resizeSettle]: the next layout pass may re-set the book.
  bool _resizeDue = false;

  /// The pre-resize pages, fading out over the new layout.
  _Ghost? _ghost;
  late final AnimationController _ghostFade =
      AnimationController(vsync: this, duration: kPagedResizeFade)
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed) _dropGhost();
        });
  late final Animation<double> _ghostOpacity = Tween(
    begin: 1.0,
    end: 0.0,
  ).animate(CurvedAnimation(parent: _ghostFade, curve: Curves.easeOut));

  /// How many times the book has been laid out (for tests).
  int _layoutCount = 0;

  late final AnimationController _settle = AnimationController(vsync: this)
    ..addListener(_onSettleTick)
    ..addStatusListener(_onSettleStatus);
  _Turn? _turn;

  /// Where the finger went down, while a drag owns the turn (or the pull
  /// at the end of the book). Null once the drag is over or was taken
  /// away (a second finger, a resize, a jump): the rest of it is ignored.
  Offset? _dragDown;

  /// The page-turn drag recognizer, for its multi-touch verdict.
  PageTurnDragRecognizer? _dragRecognizer;

  /// A drag past the first or last page: how far the page gives (px,
  /// negative = pulled left), and the spring that lets it go.
  final ValueNotifier<double> _pull = ValueNotifier(0);
  bool _pulling = false;
  double _pullFrom = 0;
  late final AnimationController _pullBack = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  )..addListener(_onPullBackTick);

  /// The Line Guide band's first line, as an index into [_guideStops].
  int _guideLine = 0;
  bool _guidePlaying = false;
  Timer? _guideTimer;
  bool _guideDragging = false;

  /// The turn in flight was started by the guide running off its page (a
  /// step or auto-advance), so the band always lands on the new page's
  /// first (or, backward, last) lines whatever [LineGuideNewPage] says.
  bool _guideTurn = false;

  /// The book's total as shown: an estimate held steady while sections
  /// are still being laid out, then the exact count.
  final CalmCount _calmTotal = CalmCount();

  /// When the current page (or spread) came up, to learn the reading pace
  /// from how long it was read.
  DateTime _unitSince = DateTime.now();

  /// True while this view moves the shared cursor itself, so the cursor
  /// listener doesn't treat our own seek as an outside jump.
  bool _ownSeek = false;

  // ---- Selection state ----
  final ReaderSelection _selection = ReaderSelection();
  final OverlayPortalController _menuPortal = OverlayPortalController();

  /// The word a long-press landed on, while the finger is still down.
  int? _pressAnchor;

  /// Which handle is being dragged (true = start), and the offset from the
  /// finger to the caret it holds, so the text under the knob — not under
  /// the fingertip — decides the word.
  bool? _dragStartHandle;
  Offset _grabDelta = Offset.zero;

  /// Set from a handle's pointer-down until the gesture arena has settled,
  /// so the surface's own tap/long-press never react to a handle touch.
  bool _handleTouched = false;

  /// Holding a handle at the page edge turns the page after a beat.
  Timer? _edgeTurn;

  /// The book's highlights in reading order, from the live provider.
  List<Highlight> _highlights = const [];
  List<PaintedMark> _paintedMarks = const [];

  RsvpController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    unawaited(
      PageCurlShader.load().then((_) {
        if (mounted) setState(() {});
      }),
    );
    _c.currentIndex.addListener(_onCursor);
    widget.normalController?.attach(this, _hooks());
    _selection.addListener(_onSelectionChanged);
  }

  BookSurfaceHooks _hooks() => BookSurfaceHooks(
    revealToken: _reveal,
    flushPosition: _syncCursor,
    step: _step,
    toggleGuidePlayback: _toggleGuidePlayback,
    chapterPage: (c) => _numbers?.chapterStartPage(c),
    tokenPage: (t) => _numbers?.pageIndexOfToken(t),
    handoff: _handoffOut,
  );

  /// Pages → Scroll: the reading spot (as [_syncCursor] sets it) and the
  /// top of its line on screen, so the scroll opens with that line exactly
  /// where the page shows it.
  BookHandoff? _handoffOut() {
    _syncCursor();
    final y = _lineTopOnScreen(_c.index);
    return y == null ? null : BookHandoff(token: _c.index, y: y);
  }

  /// The top of [token]'s line on screen (global), when it is shown.
  double? _lineTopOnScreen(int token) {
    final frame = _frame;
    final box = context.findRenderObject() as RenderBox?;
    if (frame == null || box == null || !box.hasSize) return null;
    for (final s in _shown) {
      for (final line in s.page.lines) {
        if (token >= line.startToken && token < line.endToken) {
          return box.localToGlobal(Offset(0, frame.content.top + line.top)).dy;
        }
      }
    }
    return null;
  }

  /// The top of [token]'s line on screen, for tests.
  @visibleForTesting
  double? debugLineTopOnScreen(int token) => _lineTopOnScreen(token);

  @override
  void didUpdateWidget(PagedBookView old) {
    super.didUpdateWidget(old);
    if (old.normalController != widget.normalController) {
      old.normalController?.detach(this);
      widget.normalController?.attach(this, _hooks());
    }
  }

  @override
  void dispose() {
    widget.normalController?.detach(this);
    _c.currentIndex.removeListener(_onCursor);
    _paginate?.cancel();
    _resizeSettle?.cancel();
    _guideTimer?.cancel();
    _edgeTurn?.cancel();
    _selection.dispose();
    _settle.dispose();
    _pullBack.dispose();
    _pull.dispose();
    _ghostFade.dispose();
    _ghost?.layout.dispose();
    _turn?.dispose();
    _layout?.dispose();
    super.dispose();
  }

  // ---- Layout ------------------------------------------------------------

  /// The frame of one page of [size]. A spread's pages are narrower and
  /// set with a little more margin, so the gutter never crowds the text.
  PageFrame _frameFor(Size size, AppSettings s, {required bool spread}) {
    final pad = MediaQuery.paddingOf(context);
    // A comfortable measure on wide screens: never more than ~70
    // characters a line, centred — the same margin the scroll sets.
    final margin = bookPageMargin(
      s,
      size.width,
      spread: spread,
      insets: spread ? EdgeInsets.zero : pad,
    );
    const header = kBookHeaderBand, footer = kBookFooterBand;
    final content = Rect.fromLTRB(
      margin,
      pad.top + header,
      size.width - margin,
      math.max(pad.top + header + 40, size.height - pad.bottom - footer),
    );
    return PageFrame(
      size: size,
      content: content,
      headerBaseline: pad.top + header / 2 + 2,
      footerBaseline: size.height - pad.bottom - footer / 2,
    );
  }

  void _ensureLayout(Size size, AppSettings s, KaTheme ka) {
    final spread = showsSpread(s.pageSpread, size);
    final pageSize = spread ? Size(size.width / 2, size.height) : size;
    final frame = _frameFor(pageSize, s, spread: spread);
    final typography = bookTypographyFor(
      s,
      ka,
      MediaQuery.textScalerOf(context),
    );
    final key = _LayoutKey(
      size,
      typography,
      frame.content,
      spread,
      widget.figures,
    );
    if (key == _key && _layout != null) {
      // Back to the size the book is set for (a resize that returned).
      _resizeSettle?.cancel();
      _resizeSettle = null;
      _resizeDue = false;
      return;
    }
    final old = _layout;
    final oldKey = _key;
    // Only the surface changed (its size, or the safe-area insets that
    // shape the frame): keep the pages already set — letterboxed by the
    // build — until the size settles, then re-set once and crossfade.
    final geometryOnly =
        old != null &&
        oldKey != null &&
        !old.isEmpty &&
        oldKey.typography == typography &&
        identical(oldKey.figures, widget.figures) &&
        _laidSpreadSetting == s.pageSpread &&
        _laidMargin == s.bookMargin;
    if (geometryOnly && !_resizeDue) {
      _deferRelayout();
      return;
    }
    _resizeSettle?.cancel();
    _resizeSettle = null;
    _resizeDue = false;
    _paginate?.cancel();
    _cancelTurn();
    if (geometryOnly) {
      _ghost?.layout.dispose();
      _ghost = _Ghost(old, _placed(_ref), _frame!, _surfaceSize);
      _ghostFade.forward(from: 0);
    } else {
      _dropGhost(rebuild: false);
      old?.dispose();
    }
    _layoutCount++;
    _calmTotal.reset();
    final layout = BookLayout(
      tokens: _c.tokens,
      paragraphs: widget.paragraphs,
      chapters: widget.chapters,
      typography: typography,
      pageSize: frame.content.size,
      figures: widget.figures,
    );
    _layout = layout;
    _key = key;
    _frame = frame;
    _surfaceSize = size;
    _spread = spread;
    _laidSpreadSetting = s.pageSpread;
    _laidMargin = s.bookMargin;
    if (layout.isEmpty) return;
    // Re-anchor on the cursor: a font change keeps you on the same line.
    final anchor = _c.index;
    _ref = _anchorFor(layout.refForToken(anchor));
    _guideLine = _bandStartFor(anchor);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _publishStatus();
      _schedulePagination();
    });
  }

  /// (Re)arms the resize settle: the book is set again for the new size
  /// once it has held still for [kPagedResizeSettle].
  void _deferRelayout() {
    _resizeSettle?.cancel();
    _resizeSettle = Timer(kPagedResizeSettle, () {
      _resizeSettle = null;
      if (!mounted) return;
      // A turn in flight lands first, so the new layout anchors on the
      // page it was turning to.
      if (_turn != null) _finishTurnNow();
      setState(() => _resizeDue = true);
    });
  }

  /// True while the surface shows pages set for another size.
  bool get _resizing => _resizeSettle != null;

  void _dropGhost({bool rebuild = true}) {
    final ghost = _ghost;
    if (ghost == null) return;
    _ghostFade.stop();
    _ghost = null;
    ghost.layout.dispose();
    if (rebuild && mounted) setState(() {});
  }

  /// Lays out the rest of the book a section at a time, nearest first,
  /// leaving room for frames in between.
  void _schedulePagination() {
    _paginate?.cancel();
    final layout = _layout;
    if (layout == null || layout.isComplete) return;
    _paginate = Timer(const Duration(milliseconds: 12), () {
      if (!mounted || _layout != layout) return;
      // Never mid-turn or mid-resize: a section's layout would land as a
      // dropped frame (and mid-resize it is for a layout about to go).
      if (_turn == null && !_resizing) {
        layout.paginateNextPending(near: _ref.section);
        _publishStatus();
      }
      _schedulePagination();
    });
  }

  // ---- Pages and spreads -------------------------------------------------

  /// The anchor of the page (or spread) that shows [r].
  PageRef _anchorFor(PageRef r) {
    final layout = _layout;
    if (!_spread || layout == null) return r;
    return layout.spreadOf(r).first ?? r;
  }

  /// The pages of the unit anchored at [anchor]: one page, or a spread's
  /// left and right (either may be null — a blank facing page).
  List<PageRef?> _unitOf(PageRef anchor) {
    final layout = _layout;
    if (!_spread || layout == null) return [anchor];
    final s = layout.spreadOf(anchor);
    return [s.left, s.right];
  }

  /// The anchor of the unit after / before the one at [anchor].
  PageRef? _nextUnit(PageRef anchor) {
    final layout = _layout!;
    if (!_spread) return layout.next(anchor);
    return layout.nextSpread(layout.spreadOf(anchor))?.first;
  }

  PageRef? _previousUnit(PageRef anchor) {
    final layout = _layout!;
    if (!_spread) return layout.previous(anchor);
    return layout.previousSpread(layout.spreadOf(anchor))?.first;
  }

  /// The pages of the unit at [anchor], left to right.
  List<_Shown> _shownFor(PageRef anchor) {
    final layout = _layout;
    final frame = _frame;
    if (layout == null || frame == null || layout.isEmpty) return const [];
    final unit = _unitOf(anchor);
    return [
      for (var i = 0; i < unit.length; i++)
        if (unit[i] case final r?)
          _Shown(r, layout.page(r), frame.size.width * i),
    ];
  }

  /// The pages on screen, left to right. Asked for many times a frame, so
  /// it is kept until the anchor or the layout changes.
  List<_Shown> get _shown {
    final cached = _shownCache;
    if (cached != null &&
        _shownAnchor == _ref &&
        identical(_shownLayout, _layout)) {
      return cached;
    }
    _shownAnchor = _ref;
    _shownLayout = _layout;
    return _shownCache = _shownFor(_ref);
  }

  List<_Shown>? _shownCache;
  PageRef? _shownAnchor;
  BookLayout? _shownLayout;

  /// First and (exclusive) last token on screen.
  int get _startToken {
    final s = _shown;
    return s.isEmpty ? 0 : s.first.page.startToken;
  }

  int get _endToken {
    final s = _shown;
    return s.isEmpty ? 0 : s.last.page.endToken;
  }

  bool _onScreen(int token) => token >= _startToken && token < _endToken;

  /// The page under surface point [p] (the nearer one outside them all).
  _Shown? _shownAt(Offset p) {
    final shown = _shown;
    if (shown.isEmpty) return null;
    final w = _frame!.size.width;
    for (final s in shown) {
      if (p.dx >= s.dx && p.dx < s.dx + w) return s;
    }
    return p.dx < shown.first.dx ? shown.first : shown.last;
  }

  // ---- Cursor ----------------------------------------------------------

  /// Writes the reading spot (the guide's line, else the first word on
  /// screen) into the shared cursor.
  void _syncCursor() {
    final shown = _shown;
    if (shown.isEmpty) return;
    final s = ref.read(settingsProvider);
    final stops = _guideStops;
    final token = s.lineGuideEnabled && stops.isNotEmpty
        ? stops[_guideLine.clamp(0, stops.length - 1)].pageLine.startToken
        : shown.first.page.startToken;
    if (token == _c.index) return;
    _ownSeek = true;
    _c.seekTo(token);
    _ownSeek = false;
  }

  /// The cursor moved from outside (undo, scrubber, a sheet's jump).
  void _onCursor() {
    if (_ownSeek || _turn != null) return;
    final layout = _layout;
    if (layout == null || layout.isEmpty) return;
    final idx = _c.index;
    final onScreen = _onScreen(idx);
    if (onScreen && _bandStartFor(idx) == _guideLine) return;
    setState(() {
      if (!onScreen) _ref = _anchorFor(layout.refForToken(idx));
      _guideLine = _bandStartFor(idx);
    });
    _publishStatus();
  }

  void _reveal(int token) {
    final layout = _layout;
    if (layout == null || layout.isEmpty) return;
    _selection.clear();
    _cancelTurn();
    setState(() {
      _ref = _anchorFor(layout.refForToken(token));
      _guideLine = _bandStartFor(token);
    });
    _ownSeek = true;
    _c.seekTo(token);
    _ownSeek = false;
    _publishStatus();
  }

  /// Whole-book page numbers (exact, or estimated while paginating).
  LayoutPageNumbers? get _numbers {
    final layout = _layout;
    return layout == null || layout.isEmpty ? null : LayoutPageNumbers(layout);
  }

  void _publishStatus() {
    _prefetchFigures();
    final layout = _layout;
    final shown = _shown;
    final nc = widget.normalController;
    if (layout == null || shown.isEmpty || nc == null) return;
    final first = layout.globalPageIndex(shown.first.ref);
    final last = layout.globalPageIndex(shown.last.ref);
    final page = shown.first.page;
    final numbers = LayoutPageNumbers(layout);
    final total = _calmTotal.settle(numbers.total);
    final key = _key;
    if (key != null && numbers.tokensPerPage != null) {
      nc.metrics = PageFlowMetrics(
        typography: key.typography,
        surface: _surfaceSize,
        flow: PageFlow.ofLayout(layout),
        exact: layout.isComplete,
      );
    }
    nc.status.value = PageStatus(
      chapterTitle: widget.chapters.isEmpty
          ? null
          : widget.chapters[page.chapter].title,
      page: first == null ? null : first + 1,
      lastPage: last == null || shown.length < 2 ? null : last + 1,
      totalPages: layout.totalPages,
      pagesLeftInChapter: layout.pagesLeftInChapter(shown.last.ref),
      startToken: page.startToken,
      endToken: shown.last.page.endToken,
      at: numbers.pageOf(shown.first.ref),
      atLast: shown.length < 2 ? null : numbers.pageOf(shown.last.ref),
      total: total,
    );
  }

  /// A page (or spread) was read and left forward: learn the pace from it.
  void _notePageRead() {
    final now = DateTime.now();
    widget.normalController?.pace.observe(
      words: _endToken - _startToken,
      dwell: now.difference(_unitSince),
    );
    _unitSince = now;
  }

  // ---- Line Guide --------------------------------------------------------

  int _bandLines() => ref.read(settingsProvider).lineGuideLines;

  /// Every line the guide can rest on, across the pages on screen.
  List<_GuideStop> get _guideStops => [
    for (final s in _shown)
      for (var i = 0; i < s.page.lines.length; i++) _GuideStop(s, i),
  ];

  /// Index into [_guideStops] of the first line of shown page [index].
  int _firstStopOf(int index) {
    final shown = _shown;
    var n = 0;
    for (var i = 0; i < index && i < shown.length; i++) {
      n += shown[i].page.lines.length;
    }
    return n;
  }

  /// The band start that shows [token], aligned to its page's band grid
  /// (so stepping never re-reads a line, and a band never straddles the
  /// spine).
  int _bandStartFor(int token) {
    final shown = _shown;
    if (shown.isEmpty) return 0;
    var at = shown.lastIndexWhere((s) => s.page.startToken <= token);
    if (at < 0) at = 0;
    final page = shown[at].page;
    if (page.lines.isEmpty) return _firstStopOf(at);
    var line = page.lines.indexWhere((l) => token < l.endToken);
    if (line < 0) line = page.lines.length - 1;
    final n = _bandLines();
    return _firstStopOf(at) + (line ~/ n) * n;
  }

  void _step(int direction) {
    _selection.clear();
    final s = ref.read(settingsProvider);
    if (s.lineGuideEnabled) {
      _moveGuide(direction);
    } else {
      _turnByTap(forward: direction > 0);
    }
  }

  void _moveGuide(int direction) {
    final stops = _guideStops;
    if (stops.isEmpty) {
      // A page of pictures alone has no line to rest on: the next step
      // simply turns past it.
      widget.onActivity?.call();
      _turnByTap(forward: direction > 0, guide: true);
      return;
    }
    final shown = _shown;
    final n = _bandLines();
    final here = stops[_guideLine.clamp(0, stops.length - 1)];
    final page = shown.indexWhere((s) => s.ref == here.shown.ref);
    final local = _guideLine - _firstStopOf(page);
    final lines = here.shown.page.lines.length;
    widget.onActivity?.call();
    int? next;
    if (direction > 0) {
      if (local + n < lines) {
        next = _guideLine + n;
      } else if (page + 1 < shown.length &&
          shown[page + 1].page.lines.isNotEmpty) {
        next = _firstStopOf(page + 1); // over the spine to the right page
      }
    } else {
      if (local - n >= 0) {
        next = _guideLine - n;
      } else if (page > 0 && shown[page - 1].page.lines.isNotEmpty) {
        final prev = shown[page - 1].page.lines.length;
        next = _firstStopOf(page - 1) + (math.max(0, prev - 1) ~/ n) * n;
      }
    }
    if (next == null) {
      _turnByTap(forward: direction > 0, guide: true);
      return;
    }
    final to = next;
    setState(() => _guideLine = to);
    _syncCursor();
    if (_guidePlaying) _armGuideTimer();
  }

  void _toggleGuidePlayback() {
    final s = ref.read(settingsProvider);
    if (!s.lineGuideEnabled) return;
    if (!s.lineGuideAutoPace) {
      // Without auto-pace the band's "play" is simply the next line.
      _moveGuide(1);
      return;
    }
    Haptics.tap();
    setState(() => _guidePlaying = !_guidePlaying);
    if (_guidePlaying) {
      _armGuideTimer();
    } else {
      _guideTimer?.cancel();
    }
    widget.onGuidePlayback?.call(_guidePlaying);
  }

  void _armGuideTimer() {
    _guideTimer?.cancel();
    final s = ref.read(settingsProvider);
    final stops = _guideStops;
    final band = _bandStops(stops, s);
    if (band.isEmpty && stops.isNotEmpty) return;
    var words = 0;
    for (final stop in band) {
      words += stop.pageLine.wordCount;
    }
    // A page of pictures alone: a short look, then on — the pace never
    // stalls on a page without lines.
    final dwell = stops.isEmpty
        ? kGuidePictureDwell
        : lineGuideDwell(words: words, wpm: s.lineGuideWpm);
    _guideTimer = Timer(dwell, () {
      if (!mounted || !_guidePlaying) return;
      if (!ref.read(settingsProvider).lineGuideEnabled) {
        setState(() => _guidePlaying = false);
        return;
      }
      if (_turn != null) {
        _armGuideTimer(); // wait out the turn
        return;
      }
      _moveGuide(1);
    });
  }

  /// The stops the band lights: up to [AppSettings.lineGuideLines] lines
  /// from [_guideLine], never past the end of its page.
  List<_GuideStop> _bandStops(List<_GuideStop> stops, AppSettings s) {
    if (stops.isEmpty) return const [];
    final first = _guideLine.clamp(0, stops.length - 1);
    final page = stops[first].shown.ref;
    return [
      for (var i = first; i < stops.length && i < first + s.lineGuideLines; i++)
        if (stops[i].shown.ref == page) stops[i],
    ];
  }

  // ---- Turning -----------------------------------------------------------

  PageTurnStyle _effectiveStyle(AppSettings s) {
    if (MediaQuery.disableAnimationsOf(context)) return PageTurnStyle.fade;
    if (s.pageTurnStyle == PageTurnStyle.curl &&
        PageCurlShader.programOrNull == null) {
      return PageTurnStyle.slide;
    }
    return s.pageTurnStyle;
  }

  _Turn? _beginTurn({required bool forward, required Offset grab}) {
    final layout = _layout;
    final frame = _frame;
    if (layout == null || frame == null || layout.isEmpty) return null;
    final target = forward ? _nextUnit(_ref) : _previousUnit(_ref);
    if (target == null) {
      Haptics.tick();
      return null;
    }
    final s = ref.read(settingsProvider);
    final style = _effectiveStyle(s);
    final surface = _surfaceSize;
    final spine = frame.size.width;
    final turn = _Turn(
      forward: forward,
      target: target,
      grab: grab,
      turned: _spread
          ? spreadTurnedFinger(grab, spine)
          : fullyTurnedFinger(grab, frame.size),
      style: style,
      size: surface,
    );
    if (style == PageTurnStyle.curl) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final ka = KaTheme.of(context);
      ui.Image render(List<PlacedPage> pages) => renderPagesImage(
        layout: layout,
        pages: pages,
        frame: frame,
        visuals: _visuals(ka),
        pixelRatio: dpr,
        highlightQuery: widget.highlightQuery,
        marks: _marks(ka),
      );
      // Backward is a forward turn played in reverse: the leaf that comes
      // back is the previous unit's (right-hand) page.
      final from = forward ? _ref : target;
      final to = forward ? target : _ref;
      if (_spread) {
        // The leaf: `from`'s right page on its front, `to`'s left page on
        // its back. Beneath it: `from`'s left page and `to`'s right page.
        final a = _placed(from);
        final b = _placed(to);
        turn
          ..frontImage = render([a[1]])
          ..backImage = render([b[0]])
          ..underImage = render([a[0], b[1]]);
      } else {
        turn
          ..frontImage = render(_placed(from))
          ..underImage = render(_placed(to));
      }
      turn
        ..shader = PageCurlShader.programOrNull!.fragmentShader()
        ..curlOf = _spread
            ? (f) => curlForSpread(
                grab: grab,
                finger: f,
                size: surface,
                spineX: spine,
              )
            : (f) => curlFor(grab: grab, finger: f, size: surface);
      turn.finger = turn.finger; // the opening fold
    }
    _guideTimer?.cancel();
    return turn;
  }

  void _turnByTap({required bool forward, bool guide = false}) {
    if (_turn != null) _finishTurnNow();
    if (_pulling) {
      _dragDown = null;
      _releasePull(animate: false);
    }
    if (_frame == null) return;
    _guideTurn = guide;
    final size = _surfaceSize;
    // A canned turn lifts from just above the bottom corner and arcs, so
    // the fold sweeps through a diagonal like a thumb flicking the page.
    final turn = _beginTurn(
      forward: forward,
      grab: Offset(size.width, size.height * 0.9),
    );
    if (turn == null) {
      _guideTurn = false;
      return;
    }
    Haptics.tick();
    setState(() => _turn = turn);
    _animateTurn(commit: true, arch: true);
  }

  /// Settles the turn: on to fully turned ([commit]) or back. A canned
  /// turn ([arch]) eases in and out along an arc; a released drag eases
  /// out from about the finger's own [speed] (px/s toward the target).
  void _animateTurn({
    required bool commit,
    bool arch = false,
    double speed = 0,
  }) {
    final turn = _turn;
    if (turn == null) return;
    turn
      ..animFrom = turn.finger
      ..commit = commit
      ..arch = arch
      ..curve = arch ? Curves.easeInOutCubic : Curves.easeOutCubic
      ..animTo = commit
          ? (turn.forward ? turn.turned : turn.grab)
          : (turn.forward ? turn.grab : turn.turned);
    final full = switch (turn.style) {
      PageTurnStyle.curl => _spread ? 640 : 520,
      PageTurnStyle.slide => 340,
      _ => 240,
    };
    final span = (turn.grab.dx - turn.turned.dx).abs();
    _settle.duration = arch
        ? Duration(milliseconds: full)
        : turnSettleDuration(
            remaining: (turn.animTo - turn.finger).distance,
            span: span,
            speed: speed,
            full: full,
          );
    _settle.forward(from: 0);
  }

  void _onSettleTick() {
    final turn = _turn;
    if (turn == null) return;
    final t = turn.curve.transform(_settle.value);
    var f = Offset.lerp(turn.animFrom, turn.animTo, t)!;
    if (turn.arch) {
      final lift = math.sin(math.pi * _settle.value) * _surfaceSize.height;
      f = f.translate(0, -lift * 0.06);
    }
    turn.finger = f; // repaints the turn only
  }

  void _onSettleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _endTurn();
  }

  /// Lands the turn in flight at once: a settling one where it was going,
  /// one still in hand on whichever side it is nearer. The drag holding it
  /// (if any) is let go.
  void _finishTurnNow() {
    final turn = _turn;
    if (turn == null) return;
    final settling = _settle.isAnimating;
    _settle.stop();
    // Settling back means the reader let go of it: never commit that.
    if (!settling) turn.commit = turn.progress > 0.5;
    _dragDown = null;
    _endTurn();
  }

  void _endTurn() {
    final turn = _turn;
    if (turn == null) return;
    _turn = null;
    final layout = _layout;
    if (turn.commit && layout != null) {
      final s = ref.read(settingsProvider);
      if (turn.forward) {
        _notePageRead();
      } else {
        _unitSince = DateTime.now();
      }
      _ref = turn.target;
      if (s.lineGuideEnabled) {
        final n = s.lineGuideLines;
        final kept = _guideLine;
        final shown = _shown;
        final stops = _guideStops.length;
        if (!_guideTurn &&
            s.lineGuideNewPage == LineGuideNewPage.samePlace &&
            stops > 0) {
          // The same height on the page: the eye stays where it was.
          _guideLine = (math.min(kept, stops - 1) ~/ n) * n;
        } else if (turn.forward || shown.isEmpty) {
          _guideLine = 0;
        } else {
          final last = shown.length - 1;
          final lines = shown[last].page.lines.length;
          _guideLine = _firstStopOf(last) + (math.max(0, lines - 1) ~/ n) * n;
        }
      }
      _syncCursor();
      widget.onActivity?.call();
      widget.onPageTurned?.call();
      _publishStatus();
    }
    _guideTurn = false;
    turn.dispose();
    if (mounted) setState(() {});
    if (_guidePlaying) _armGuideTimer();
  }

  void _cancelTurn() {
    _guideTurn = false;
    _dragDown = null;
    _settle.stop();
    _turn?.dispose();
    _turn = null;
    _releasePull(animate: false);
  }

  // ---- Gestures ----------------------------------------------------------

  void _onTapUp(TapUpDetails d) {
    if (_frame == null || _handleTouched || _multiTouch) return;
    // Another finger's drag still owns the page: leave it be.
    if (_dragDown != null) return;
    // While something is selected a tap only puts it down again.
    if (_selection.isActive) {
      _selection.clear();
      return;
    }
    if (_openHighlightAt(d.localPosition)) return;
    final cycle = widget.onCycleReadout;
    if (cycle != null && _hitsFooter(d.localPosition, KaTheme.of(context))) {
      Haptics.tap();
      cycle();
      return;
    }
    final s = ref.read(settingsProvider);
    final x = d.localPosition.dx;
    final w = _surfaceSize.width;
    // A picture tapped in the middle of the page opens full screen (the
    // outer thirds still turn the page, even over a full-page plate).
    if (x >= w * 0.3 && x <= w * 0.7) {
      final figure = _figureAt(d.localPosition);
      final figures = _layout?.figures;
      if (figure != null && figures != null) {
        Haptics.tap();
        openFigureViewer(context, figures, figure);
        return;
      }
    }
    if (s.lineGuideEnabled && s.lineGuideTapToMove && _guideStops.isNotEmpty) {
      final band = _bandRect(s);
      final y = d.localPosition.dy;
      final inMiddle = x > w * 0.22 && x < w * 0.78;
      if (inMiddle && band != null) {
        if (y < band.top - 6) {
          Haptics.tick();
          _moveGuide(-1);
          return;
        }
        if (y > band.bottom + 6) {
          Haptics.tick();
          _moveGuide(1);
          return;
        }
        // Playing: the tap pauses (and the controls come back). Paused
        // with the controls showing: it plays. Paused with them away: it
        // only brings them back — the band is always a way to them.
        if (s.lineGuideAutoPace && (widget.chromeVisible || _guidePlaying)) {
          _toggleGuidePlayback();
        } else {
          widget.onSurfaceTap?.call();
        }
        return;
      }
    }
    // Thirds of the whole surface: on a spread the outer thirds turn it.
    if (x > w * 0.7) {
      _turnByTap(forward: true);
    } else if (x < w * 0.3) {
      _turnByTap(forward: false);
    } else {
      widget.onSurfaceTap?.call();
    }
  }

  /// The figure (index into [BookFigures.all]) drawn under surface point
  /// [p], if any.
  int? _figureAt(Offset p) {
    final frame = _frame;
    final shown = _shownAt(p);
    if (frame == null || shown == null) return null;
    final local = p - Offset(shown.dx + frame.content.left, frame.content.top);
    for (final f in shown.page.figures) {
      if (f.rect.inflate(6).contains(local)) return f.figure;
    }
    return null;
  }

  /// Decodes the pictures of the pages on screen and of the units either
  /// side, so a turn (and the curl's snapshot of the next page) finds them
  /// ready.
  void _prefetchFigures() {
    final layout = _layout;
    final frame = _frame;
    if (!mounted || layout == null || frame == null) return;
    if (layout.figures.isEmpty) return;
    final refs = <PageRef>[];
    for (final s in _shown) {
      refs.add(s.ref);
    }
    final next = _nextUnit(_ref);
    final previous = _previousUnit(_ref);
    for (final r in [?next, ?previous]) {
      refs.addAll(_unitOf(r).whereType<PageRef>());
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    for (final r in refs) {
      final pages = layout.pagesIfReady(r.section);
      if (pages == null || r.page >= pages.length) continue;
      for (final f in pages[r.page].figures) {
        layout.figures.request(
          f.figure,
          (f.rect.width * dpr).ceil().clamp(
            1,
            layout.figures.all[f.figure].width,
          ),
        );
      }
    }
  }

  /// A second finger is (or was) part of this touch: taps and long-presses
  /// then never act, so a pinch or a two-finger tap can't turn a page or
  /// open a menu.
  bool get _multiTouch => _dragRecognizer?.multiTouch ?? false;

  /// A one-finger horizontal drag passed its slop. Its direction decides
  /// the turn; the sheet is always held at its outer edge, level with
  /// where the finger went down (or by the corner, near the top or the
  /// bottom), wherever on the page the drag began.
  void _onDragStart(Offset down, Offset at) {
    if (_frame == null || _resizing || _selection.isActive) return;
    // A turn still settling lands first; this drag takes over from there.
    if (_turn != null) _finishTurnNow();
    _releasePull(animate: false);
    final turn = _beginTurn(
      forward: at.dx < down.dx,
      grab: grabPointFor(down, _surfaceSize),
    );
    _dragDown = down;
    if (turn == null) {
      // The first or last page: it gives a little and springs back.
      _pulling = true;
      _onDragUpdate(at);
      return;
    }
    setState(() => _turn = turn);
    _onDragUpdate(at);
  }

  void _onDragUpdate(Offset at) {
    final down = _dragDown;
    if (down == null) return;
    final delta = at - down;
    if (_pulling) {
      _pull.value = rubberBand(delta.dx, _surfaceSize.width);
      return;
    }
    final turn = _turn;
    if (turn == null || _settle.isAnimating) return;
    // Forward: the held edge follows the finger 1:1. Backward: the fold
    // follows the finger, which means the sheet's edge moves twice as far.
    turn.finger = turn.forward
        ? turn.grab + delta
        : turn.turned + Offset(delta.dx * 2, delta.dy);
    turn.peak = math.max(turn.peak, turn.progress);
  }

  void _onDragEnd(Velocity v) {
    if (_dragDown == null) return;
    _dragDown = null;
    if (_pulling) {
      _releasePull();
      return;
    }
    final turn = _turn;
    if (turn == null || _settle.isAnimating) return;
    final vx = v.pixelsPerSecond.dx;
    final commit = shouldCommitTurn(
      forward: turn.forward,
      progress: turn.progress,
      peak: turn.peak,
      velocityX: vx,
    );
    if (commit) Haptics.tick();
    // Forward commits and backward cancels settle leftward.
    final leftward = turn.forward == commit;
    final speed = math.max(0.0, leftward ? -vx : vx);
    // A backward turn's edge runs twice as fast as the finger.
    _animateTurn(commit: commit, speed: turn.forward ? speed : speed * 2);
  }

  /// The drag was taken away (a second finger, a cancelled pointer): the
  /// page settles back where it was.
  void _onDragCancel() {
    if (_dragDown == null) return;
    _dragDown = null;
    if (_pulling) {
      _releasePull();
      return;
    }
    if (_turn != null && !_settle.isAnimating) _animateTurn(commit: false);
  }

  /// Lets go of a pull at the end of the book: springs back, or (not
  /// [animate]) snaps back at once.
  void _releasePull({bool animate = true}) {
    _pulling = false;
    _pullBack.stop();
    if (_pull.value == 0) return;
    if (!animate) {
      _pullFrom = 0;
      // Never notify mid-build (a re-layout cancels from the build).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_pulling && !_pullBack.isAnimating) _pull.value = 0;
      });
      return;
    }
    _pullFrom = _pull.value;
    _pullBack.forward(from: 0);
  }

  void _onPullBackTick() {
    _pull.value =
        _pullFrom * (1 - Curves.easeOutCubic.transform(_pullBack.value));
  }

  void _onLongPressStart(LongPressStartDetails d) {
    if (_frame == null ||
        _shown.isEmpty ||
        _turn != null ||
        _dragDown != null ||
        _handleTouched ||
        _multiTouch) {
      return;
    }
    final s = ref.read(settingsProvider);
    if (s.lineGuideEnabled) {
      final band = _bandRect(s);
      if (band != null &&
          d.localPosition.dy >= band.top - 12 &&
          d.localPosition.dy <= band.bottom + 12) {
        Haptics.press();
        setState(() => _guideDragging = true);
        return;
      }
    }
    final token = _tokenAt(d.localPosition, strict: true);
    if (token == null) return;
    Haptics.press();
    _pressAnchor = token;
    _selection
      ..select(TokenRange(token, token + 1))
      ..menuHidden = true;
    widget.annotationHost?.onSelectionStarted?.call();
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
    final anchor = _pressAnchor;
    if (anchor != null) {
      final token = _tokenAt(d.localPosition);
      if (token == null) return;
      final next = rangeBetween(anchor, token);
      if (next != _selection.range) {
        Haptics.tick();
        _selection.extend(next);
      }
      return;
    }
    if (!_guideDragging) return;
    final frame = _frame;
    final under = _shownAt(d.localPosition);
    if (frame == null || under == null || under.page.lines.isEmpty) return;
    final lines = under.page.lines;
    final y = d.localPosition.dy - frame.content.top;
    var line = lines.indexWhere((l) => y < l.bottom);
    if (line < 0) line = lines.length - 1;
    final index = _shown.indexWhere((s) => s.ref == under.ref);
    final stop = _firstStopOf(index) + line;
    if (stop != _guideLine) {
      Haptics.tick();
      setState(() => _guideLine = stop);
    }
  }

  void _onLongPressEnd(LongPressEndDetails d) {
    if (_pressAnchor != null) {
      _pressAnchor = null;
      _selection.menuHidden = false;
      return;
    }
    if (!_guideDragging) return;
    setState(() => _guideDragging = false);
    _syncCursor();
    if (_guidePlaying) _armGuideTimer();
  }

  // ---- Selection ---------------------------------------------------------

  void _onSelectionChanged() {
    if (!mounted) return;
    // Page turns stop while something is selected (the drag recognizer
    // goes away with no word of it): settle a turn still in hand.
    if (_selection.isActive && _dragDown != null) _onDragCancel();
    final show = _selection.menuVisible;
    if (show && !_menuPortal.isShowing) {
      _menuPortal.show();
    } else if (!show && _menuPortal.isShowing) {
      _menuPortal.hide();
    }
    setState(() {});
  }

  /// The token under [p] (surface coordinates) on the page beneath it.
  ///
  /// [strict] demands the point actually be on a word (long-press, taps);
  /// otherwise the nearest word on that page is returned, which is what a
  /// handle dragged into a margin or a paragraph gap wants.
  int? _tokenAt(Offset p, {bool strict = false}) {
    final layout = _layout;
    final frame = _frame;
    final shown = _shownAt(p);
    if (layout == null || frame == null || shown == null) return null;
    final slots = [
      for (final s in shown.page.slots)
        if (s.height > 0) s,
    ];
    if (slots.isEmpty) return null;
    final y = p.dy - frame.content.top;
    final x = p.dx - shown.dx - frame.content.left;
    var slot = slots.last;
    for (var i = 0; i < slots.length; i++) {
      final s = slots[i];
      if (y < s.top + s.height) {
        // In the gap above this slot: take whichever neighbour is nearer.
        final prevBottom = i > 0
            ? slots[i - 1].top + slots[i - 1].height
            : double.negativeInfinity;
        slot = y < s.top && (s.top - y) > (y - prevBottom) ? slots[i - 1] : s;
        break;
      }
    }
    final laid = layout.paragraph(slot.paragraph);
    final ly =
        (y - slot.top).clamp(0.5, math.max(0.5, slot.height - 0.5)) +
        slot.sourceTop;
    final pos = laid.painter.getPositionForOffset(
      Offset((x - laid.dx).clamp(0.0, laid.painter.width), ly),
    );
    final token = laid
        .tokenAtChar(pos.offset)
        .clamp(slot.startToken, slot.endToken - 1);
    if (strict) {
      final hit = _rangeRects(
        token,
        token + 1,
      ).any((r) => r.inflate(10).contains(p));
      if (!hit) return null;
    }
    return token;
  }

  /// Line rects of tokens `[start, end)` across the pages on screen, in
  /// surface coordinates.
  List<Rect> _rangeRects(int start, int end) {
    final layout = _layout;
    final frame = _frame;
    if (layout == null || frame == null) return const [];
    return [
      for (final s in _shown)
        for (final r in pageRangeRects(layout, s.page, frame, start, end))
          r.shift(Offset(s.dx, 0)),
    ];
  }

  /// A tap on a highlight opens it for editing.
  bool _openHighlightAt(Offset p) {
    if (_highlights.isEmpty) return false;
    final token = _tokenAt(p, strict: true);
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

  /// The selection's line rects on screen (surface coordinates).
  List<Rect> _selectionRects() {
    final range = _selection.range;
    if (range == null) return const [];
    return _rangeRects(range.start, range.end);
  }

  /// The visible selection's bounds in global coordinates.
  Rect? _selectionAnchor() {
    final rects = _selectionRects();
    final box = context.findRenderObject() as RenderBox?;
    if (rects.isEmpty || box == null || !box.hasSize) return null;
    final bounds = rects.reduce((a, b) => a.expandToInclude(b));
    return Rect.fromPoints(
      box.localToGlobal(bounds.topLeft),
      box.localToGlobal(bounds.bottomRight),
    );
  }

  void _onHandleDown(bool start, Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    final rects = _selectionRects();
    if (box == null || rects.isEmpty) return;
    _handleTouched = true;
    _dragStartHandle = start;
    final local = box.globalToLocal(global);
    final caret = start
        ? Offset(rects.first.left + 1, rects.first.center.dy)
        : Offset(rects.last.right - 1, rects.last.center.dy);
    _grabDelta = caret - local;
    _selection.menuHidden = true;
  }

  void _onHandleMove(Offset global) {
    final start = _dragStartHandle;
    final range = _selection.range;
    final box = context.findRenderObject() as RenderBox?;
    final frame = _frame;
    if (start == null || range == null || box == null || frame == null) {
      return;
    }
    if (_turn != null) return; // the page is turning under the finger
    final local = box.globalToLocal(global);
    _armEdgeTurn(start, local, frame);
    final token = _tokenAt(local + _grabDelta);
    if (token == null) return;
    final next = dragHandle(range, start: start, token: token);
    if (next != range) {
      Haptics.tick();
      _selection.extend(next);
    }
  }

  void _onHandleUp() {
    _dragStartHandle = null;
    _edgeTurn?.cancel();
    _edgeTurn = null;
    _selection.menuHidden = false;
    // Let this pointer's tap / long-press resolve (and be ignored) first.
    scheduleMicrotask(() => _handleTouched = false);
  }

  /// Holding the end handle against the right edge (or below the text)
  /// turns forward; the start handle against the left edge (or above the
  /// text) turns back. The selection simply carries on onto the new page.
  void _armEdgeTurn(bool start, Offset local, PageFrame frame) {
    final w = _surfaceSize.width;
    final atEdge = start
        ? local.dx < 28 || local.dy < frame.content.top - 14
        : local.dx > w - 28 || local.dy > frame.content.bottom + 14;
    if (!atEdge) {
      _edgeTurn?.cancel();
      _edgeTurn = null;
      return;
    }
    _edgeTurn ??= Timer(const Duration(milliseconds: 650), () {
      _edgeTurn = null;
      final range = _selection.range;
      if (!mounted || _dragStartHandle == null) return;
      if (_layout == null || range == null) return;
      if (start) {
        final prev = _previousUnit(_ref);
        if (prev == null) return;
        _selection.extend(
          TokenRange(_shownFor(prev).last.page.endToken - 1, range.end),
        );
        _turnByTap(forward: false);
      } else {
        final next = _nextUnit(_ref);
        if (next == null) return;
        _selection.extend(
          TokenRange(range.start, _shownFor(next).first.page.startToken + 1),
        );
        _turnByTap(forward: true);
      }
    });
  }

  /// The live selection, for tests.
  @visibleForTesting
  ReaderSelection get debugSelection => _selection;

  /// Line rects of `[start, end)` on screen (both pages of a spread), for
  /// tests.
  @visibleForTesting
  List<Rect> debugRangeRects(int start, int end) => _rangeRects(start, end);

  /// The pages on screen, left to right (null = a blank facing page), for
  /// tests.
  @visibleForTesting
  List<PageRef?> get debugUnit => _layout == null ? const [] : _unitOf(_ref);

  /// How many times the book has been paginated from scratch, for tests.
  @visibleForTesting
  int get debugLayoutCount => _layoutCount;

  /// The surface size the current layout was set for, for tests.
  @visibleForTesting
  Size get debugLayoutSize => _surfaceSize;

  /// Whether a resize is waiting to settle, for tests.
  @visibleForTesting
  bool get debugResizePending => _resizing;

  /// Whether the pre-resize pages are still fading out, for tests.
  @visibleForTesting
  bool get debugCrossfading => _ghost != null;

  /// First token on screen, for tests.
  @visibleForTesting
  int get debugFirstToken => _startToken;

  /// Whether the surface shows two-page spreads, for tests.
  @visibleForTesting
  bool get debugSpread => _spread;

  /// The turn in flight, for tests: whether it goes forward, how far it
  /// has got (0 to 1), and whether it is settling (the finger let go).
  @visibleForTesting
  ({bool forward, double progress, bool settling})? get debugTurn {
    final t = _turn;
    if (t == null) return null;
    return (
      forward: t.forward,
      progress: t.progress,
      settling: _settle.isAnimating,
    );
  }

  /// The held edge of the turn in flight (after clamping), for tests.
  @visibleForTesting
  Offset? get debugTurnFinger => _turn?.finger;

  /// The fold of a curl in flight, for tests.
  @visibleForTesting
  CurlGeometry? get debugCurlGeometry => _turn?.geometry.value;

  /// How far the page is pulled past the first or last page, for tests.
  @visibleForTesting
  double get debugEdgePull => _pull.value;

  /// The Line Guide band (surface coordinates), for tests.
  @visibleForTesting
  Rect? get debugBandRect => _bandRect(ref.read(settingsProvider));

  AnnotationActions _actions() => AnnotationActions(
    ref: ref,
    context: context,
    book: widget.book,
    tokens: _c.tokens,
    selection: _selection,
    host: widget.annotationHost,
    anchor: _selectionAnchor,
  );

  Widget _menu(BuildContext overlayContext) {
    final anchor = _selectionAnchor();
    if (anchor == null || _turn != null || _resizing) {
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
    if (range == null || _shown.isEmpty || _selection.isEditing) {
      return const [];
    }
    if (_turn != null || _resizing) return const [];
    final rects = _selectionRects();
    if (rects.isEmpty) return const [];
    return [
      if (range.start >= _startToken)
        SelectionHandle(
          start: true,
          line: rects.first,
          color: ka.accent,
          onDragStart: (g) => _onHandleDown(true, g),
          onDragUpdate: _onHandleMove,
          onDragEnd: _onHandleUp,
        ),
      if (range.end <= _endToken)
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

  PageMarks _marks(KaTheme ka) => PageMarks(
    highlights: _paintedMarks,
    selection: _selection.isEditing ? null : _selection.range,
    style: MarkStyle(
      paper: ka.brightness,
      selection: ka.accent.withValues(alpha: 0.24),
    ),
  );

  // ---- Painting ----------------------------------------------------------

  PageVisuals _visuals(KaTheme ka) => PageVisuals(
    paper: ka.readerCanvas,
    furniture: ka.inkFaint,
    accent: ka.accent,
    highlight: ka.accent.withValues(alpha: 0.22),
    furnitureStyle: ka
        .ui(size: 11)
        .copyWith(
          color: ka.inkFaint,
          letterSpacing: 0.3,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
    gutter: Colors.black.withValues(
      alpha: ka.brightness == Brightness.dark ? 0.32 : 0.09,
    ),
  );

  /// Running header and folio for page [r]. On a spread ([side] = the edge
  /// bound into the spine) each page carries its folio on the outer corner
  /// like a printed book, the chapter countdown by the spine on the right
  /// page; a single page keeps "page of total" left and the countdown
  /// right.
  PageFurniture _furniture(PageRef r, BookPage page, {PageGutter? side}) {
    final layout = _layout!;
    final l10n = AppLocalizations.of(context)!;
    final bookmarks =
        ref.read(bookmarksProvider(widget.book.id)).value ?? const <Bookmark>[];
    final global = layout.globalPageIndex(r);
    final total = layout.totalPages;
    final left = layout.pagesLeftInChapter(r);
    final chapterTitle = widget.chapters.isEmpty
        ? null
        : widget.chapters[page.chapter].title;
    final opensChapter =
        widget.chapters.isNotEmpty &&
        page.indexInSection == 0 &&
        page.slots.isNotEmpty &&
        page.slots.first.paragraph ==
            widget.chapters[page.chapter].firstParagraph;
    final countdown = left == null
        ? null
        : left == 0
        ? l10n.readerLastPageInChapter
        : l10n.readerPagesLeftInChapter(left);
    final folio = global == null ? null : '${global + 1}';
    final header = opensChapter ? null : (chapterTitle ?? widget.book.title);
    final bookmarked = bookmarks.any((b) => page.containsToken(b.tokenIndex));
    // The footer follows the reader's readout choice (pages, time left or
    // percent) — the same setting the bottom bar cycles.
    final readout = ref.read(settingsProvider).pageReadout;
    final pace = widget.normalController?.pace;
    final length = widget.controller.length;
    if (readout == PageReadout.percent ||
        (readout == PageReadout.time && pace != null)) {
      final String outerLeft, outerRight;
      String? spine;
      if (readout == PageReadout.percent) {
        final f = length < 2
            ? 0.0
            : (page.startToken / (length - 1)).clamp(0.0, 1.0);
        // Single page: percent left, countdown right. Spread: each page's
        // percent on its outer corner, the countdown by the spine.
        outerLeft = '${(f * 100).round()}%';
        outerRight = side == PageGutter.left
            ? outerLeft
            : (countdown ?? folio ?? '');
        spine = countdown;
      } else {
        final p = pace!;
        final bookLeft = l10n.lg3LeftInBook(
          formatReadingTime(l10n, p.minutesFor(length - page.startToken)),
        );
        final chapterEnd = widget.chapters.isEmpty
            ? null
            : widget.chapters[page.chapter].endToken;
        outerLeft = chapterEnd == null
            ? bookLeft
            : l10n.lg3LeftInChapter(
                formatReadingTime(
                  l10n,
                  p.minutesFor(math.max(0, chapterEnd - page.startToken)),
                ),
              );
        // Chapter time left, book time right (on a spread: the left
        // page's and the right page's outer corners).
        outerRight = chapterEnd == null ? (folio ?? '') : bookLeft;
        spine = null;
      }
      return PageFurniture(
        header: header,
        footerLeft: switch (side) {
          PageGutter.right => outerLeft,
          PageGutter.left => spine,
          _ => outerLeft,
        },
        footerRight: switch (side) {
          PageGutter.right => null,
          PageGutter.left => outerRight,
          _ => outerRight,
        },
        bookmarked: bookmarked,
      );
    }
    return PageFurniture(
      // A chapter's opening page carries its own heading.
      header: header,
      footerLeft: switch (side) {
        PageGutter.right => folio, // left page: folio on the outer corner
        PageGutter.left => countdown, // right page: countdown by the spine
        _ =>
          global == null
              ? null
              : total == null
              ? '${global + 1}'
              : l10n.readerPageOfTotal(global + 1, total),
      },
      footerRight: switch (side) {
        PageGutter.right => null,
        PageGutter.left => folio,
        _ => countdown,
      },
      bookmarked: bookmarked,
    );
  }

  /// Whether [p] (surface coordinates) lands on the footer readout of the
  /// page(s) showing: the printed text plus a comfortable margin, at least
  /// 44 points tall. Everything else on the page keeps its page-turn tap.
  bool _hitsFooter(Offset p, KaTheme ka) {
    final frame = _frame;
    if (frame == null || _layout == null || _turn != null) return false;
    if ((p.dy - frame.footerBaseline).abs() > 22) return false;
    final placed = _placed(_ref);
    final style = _visuals(ka).furnitureStyle;
    for (var i = 0; i < placed.length; i++) {
      final dx = i * frame.size.width;
      final f = placed[i].furniture;
      for (final (text, left) in [
        (f.footerLeft, true),
        (f.footerRight, false),
      ]) {
        if (text == null || text.isEmpty) continue;
        final tp = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout(maxWidth: frame.content.width * 0.48);
        final w = tp.width;
        tp.dispose();
        final x0 = dx + (left ? frame.content.left : frame.content.right - w);
        if (p.dx >= x0 - 14 && p.dx <= x0 + w + 14) return true;
      }
    }
    return false;
  }

  /// The pages of the unit anchored at [anchor], ready to paint: one, or
  /// a spread's left and right (a missing one painted as blank paper).
  List<PlacedPage> _placed(PageRef anchor) {
    final layout = _layout!;
    final unit = _unitOf(anchor);
    if (unit.length == 1) {
      final r = unit.single!;
      final page = layout.page(r);
      return [PlacedPage(page: page, furniture: _furniture(r, page))];
    }
    PlacedPage side(PageRef? r, PageGutter gutter) {
      if (r == null) {
        return PlacedPage(
          page: null,
          furniture: const PageFurniture(),
          gutter: gutter,
        );
      }
      final page = layout.page(r);
      return PlacedPage(
        page: page,
        furniture: _furniture(r, page, side: gutter),
        gutter: gutter,
      );
    }

    return [side(unit[0], PageGutter.right), side(unit[1], PageGutter.left)];
  }

  /// The Line Guide band, across its own page only.
  Rect? _bandRect(AppSettings s) {
    final frame = _frame;
    if (frame == null) return null;
    final band = _bandStops(_guideStops, s);
    if (band.isEmpty) return null;
    final dx = band.first.shown.dx;
    final pad = s.lineGuidePadding;
    final top = frame.content.top + band.first.pageLine.top - pad;
    final bottom = frame.content.top + band.last.pageLine.bottom + pad;
    return Rect.fromLTRB(dx, top, dx + frame.size.width, bottom);
  }

  Widget _unitView(PageRef anchor, KaTheme ka) {
    return CustomPaint(
      size: Size.infinite,
      painter: BookPagesPainter(
        layout: _layout!,
        pages: _placed(anchor),
        frame: _frame!,
        visuals: _visuals(ka),
        highlightQuery: widget.highlightQuery,
        marks: _marks(ka),
        pixelRatio: MediaQuery.devicePixelRatioOf(context),
      ),
    );
  }

  Widget _surface(KaTheme ka) {
    final turn = _turn;
    if (turn == null) {
      // A new footer readout crossfades in: the text above is the same
      // pixels in both, so only the footer visibly changes. At rest the
      // page may also be pulled a little past the book's ends.
      return ValueListenableBuilder<double>(
        valueListenable: _pull,
        builder: (context, dx, child) => dx == 0
            ? child!
            : Transform.translate(offset: Offset(dx, 0), child: child),
        child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          child: KeyedSubtree(
            key: ValueKey(ref.read(settingsProvider).pageReadout),
            child: _unitView(_ref, ka),
          ),
        ),
      );
    }
    final w = _surfaceSize.width;
    switch (turn.style) {
      case PageTurnStyle.curl:
        final pageW = _frame!.size.width;
        return CustomPaint(
          size: Size.infinite,
          painter: PageCurlPainter(
            shader: turn.shader!,
            front: turn.frontImage!,
            under: turn.underImage!,
            back: turn.backImage,
            sheet: _spread
                ? Rect.fromLTWH(pageW, 0, pageW, _surfaceSize.height)
                : null,
            liveGeometry: turn.geometry,
            paper: ka.readerCanvas,
            dark: ka.brightness == Brightness.dark,
          ),
        );
      case PageTurnStyle.slide:
        final leaving = turn.forward ? _ref : turn.target;
        final arriving = turn.forward ? turn.target : _ref;
        // Built once per turn; only the offsets move with the finger.
        final arrivingView = _unitView(arriving, ka);
        final leavingView = DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 18,
              ),
            ],
          ),
          child: _unitView(leaving, ka),
        );
        return ClipRect(
          child: ValueListenableBuilder<Offset>(
            valueListenable: turn.fingerListenable,
            builder: (context, _, _) {
              final p = turn.progress;
              // Forward: the current page (spread) slides off left as the
              // next follows; backward: the previous slides back in from
              // the left.
              final shift = turn.forward ? -p * w : -(1 - p) * w;
              return Stack(
                children: [
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(shift + w, 0),
                      child: arrivingView,
                    ),
                  ),
                  Positioned.fill(
                    child: Transform.translate(
                      offset: Offset(shift, 0),
                      child: leavingView,
                    ),
                  ),
                ],
              );
            },
          ),
        );
      case PageTurnStyle.fade:
      case PageTurnStyle.scroll:
        final from = turn.forward ? _ref : turn.target;
        final to = turn.forward ? turn.target : _ref;
        return Stack(
          children: [
            Positioned.fill(child: _unitView(to, ka)),
            Positioned.fill(
              child: ValueListenableBuilder<Offset>(
                valueListenable: turn.fingerListenable,
                builder: (context, _, child) {
                  final p = turn.progress;
                  final t = turn.forward ? p : 1 - p;
                  return Opacity(opacity: 1 - t, child: child);
                },
                child: _unitView(from, ka),
              ),
            ),
          ],
        );
    }
  }

  /// What a screen reader announces: the words on screen with verse line
  /// breaks kept, a spread's two pages one after the other.
  String _pageSemantics() {
    final tokens = _c.tokens;
    final b = StringBuffer();
    for (final s in _shown) {
      final end = math.min(s.page.endToken, tokens.length);
      for (var i = s.page.startToken; i < end; i++) {
        if (b.isNotEmpty) {
          final sameParagraph =
              i > 0 && tokens[i].paragraphIndex == tokens[i - 1].paragraphIndex;
          b.write(
            sameParagraph ? ReaderContext.separatorBefore(tokens[i]) : '\n',
          );
        }
        b.write(tokens[i].text);
      }
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final settings = ref.watch(settingsProvider);
    // Repaint the ribbon when bookmarks change, the page when highlights do.
    ref.watch(bookmarksProvider(widget.book.id));
    final highlights =
        ref.watch(highlightsProvider(widget.book.id)).value ??
        const <Highlight>[];
    if (!identical(highlights, _highlights)) {
      _highlights = highlights;
      _paintedMarks = [for (final h in highlights) PaintedMark.of(h)];
    }
    if (!settings.lineGuideEnabled && _guidePlaying) {
      _guidePlaying = false;
      _guideTimer?.cancel();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (!size.isFinite || size.isEmpty) return const SizedBox.shrink();
        _ensureLayout(size, settings, ka);
        if (_shown.isEmpty) {
          return ColoredBox(color: ka.readerCanvas);
        }
        final band = settings.lineGuideEnabled && _turn == null
            ? _bandRect(settings)
            : null;
        final l10n = AppLocalizations.of(context)!;
        final selecting = _selection.isActive;
        // One element for screen readers: the page's words, with the page
        // turns as named actions (Switch Control, Voice Control and the
        // VoiceOver rotor list them) besides the three-finger scroll, and
        // activation showing the controls. The touch recognizers are kept
        // out of semantics: a synthesized tap lands at the page's corner
        // and would turn it back.
        final page = Semantics(
          container: true,
          label: _pageSemantics(),
          hint: l10n.readerPageTurnHint,
          onTap: widget.onSurfaceTap,
          onScrollLeft: () => _turnByTap(forward: true),
          onScrollRight: () => _turnByTap(forward: false),
          customSemanticsActions: {
            CustomSemanticsAction(label: l10n.a11yNextPage): () =>
                _turnByTap(forward: true),
            CustomSemanticsAction(label: l10n.a11yPreviousPage): () =>
                _turnByTap(forward: false),
          },
          child: RawGestureDetector(
            excludeFromSemantics: true,
            behavior: HitTestBehavior.opaque,
            gestures: {
              TapGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                    TapGestureRecognizer.new,
                    (t) => t.onTapUp = _onTapUp,
                  ),
              // No page turns while something is selected: a drag then
              // belongs to the handles (and a stray swipe can't lose it).
              if (!selecting)
                PageTurnDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      PageTurnDragRecognizer
                    >(
                      () => PageTurnDragRecognizer(debugOwner: this),
                      (d) => _dragRecognizer = d
                        ..onStart = _onDragStart
                        ..onUpdate = _onDragUpdate
                        ..onEnd = _onDragEnd
                        ..onCancel = _onDragCancel,
                    ),
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    LongPressGestureRecognizer
                  >(
                    () => LongPressGestureRecognizer(duration: kQuickLongPress),
                    (l) => l
                      ..onLongPressStart = _onLongPressStart
                      ..onLongPressMoveUpdate = _onLongPressMove
                      ..onLongPressEnd = _onLongPressEnd,
                  ),
            },
            child: Stack(
              children: [
                Positioned.fill(
                  child: OverlayPortal(
                    controller: _menuPortal,
                    overlayChildBuilder: _menu,
                    child: RepaintBoundary(child: _surface(ka)),
                  ),
                ),
                if (band != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: LineGuideVeil(
                        bandTop: band.top,
                        bandHeight: band.height,
                        bandLeft: _spread ? band.left : null,
                        bandRight: _spread ? band.right : null,
                        look: LineGuideLook.of(settings, ka),
                        textLeft: band.left + _frame!.content.left,
                        textRight: band.left + _frame!.content.right,
                        left: band.left + _frame!.content.left,
                        playing: _guidePlaying || _guideDragging,
                        animate: !_guideDragging,
                      ),
                    ),
                  ),
                ..._handles(ka),
              ],
            ),
          ),
        );
        final ghost = _ghost;
        return ColoredBox(
          color: ka.readerCanvas,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Mid-resize the pages set for the old size stay up, centred
              // (and scaled down if the surface shrank); input waits for
              // the re-set pages.
              IgnorePointer(
                ignoring: _resizing,
                child: ResizeLetterbox(childSize: _surfaceSize, child: page),
              ),
              if (ghost != null)
                IgnorePointer(
                  child: FadeTransition(
                    opacity: _ghostOpacity,
                    child: ResizeLetterbox(
                      childSize: ghost.size,
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: BookPagesPainter(
                          layout: ghost.layout,
                          pages: ghost.pages,
                          frame: ghost.frame,
                          visuals: _visuals(ka),
                          highlightQuery: widget.highlightQuery,
                          marks: _marks(ka),
                          pixelRatio: MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
