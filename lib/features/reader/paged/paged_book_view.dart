import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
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
import '../line_guide.dart';
import '../normal_book_view.dart';
import '../reader_context.dart';
import 'book_layout.dart';
import 'page_painter.dart';
import 'page_turn.dart';

/// Read mode, paged: the book set as real pages, turned with a curl, a
/// slide or a fade.
///
///  * tap the right third / left third — next / previous page
///  * tap the middle — show or hide the reader chrome
///  * swipe — the page follows the finger; release past ~⅓ (or flick) to
///    turn, otherwise it settles back
///  * long-press — select the word under the finger (keep holding and
///    drag to extend); handles then adjust it word by word, across lines
///    and — held at the page edge — onto the next or previous page
///  * tap a highlight — its edit menu; tap anywhere else — clear the
///    selection (page turns pause while something is selected)
///
/// With the Line Guide on, taps above / below the band move it, a tap on
/// it toggles chrome (or auto-pace), and a long-press on it drags it. The
/// guide steps onto the next page by itself when it runs off the bottom.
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
    this.highlightQuery,
    this.annotationHost,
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

  /// A search term to wash on the page (after a search jump).
  final String? highlightQuery;

  /// Search and chrome hooks for the selection menu.
  final AnnotationHost? annotationHost;

  @override
  ConsumerState<PagedBookView> createState() => _PagedBookViewState();
}

/// Everything a layout depends on; a change re-paginates.
class _LayoutKey {
  const _LayoutKey(this.size, this.typography, this.content);
  final Size size;
  final BookTypography typography;
  final Rect content;

  @override
  bool operator ==(Object other) =>
      other is _LayoutKey &&
      other.size == size &&
      other.typography == typography &&
      other.content == content;

  @override
  int get hashCode => Object.hash(size, typography, content);
}

/// An in-flight page turn.
class _Turn {
  _Turn({
    required this.forward,
    required this.target,
    required this.grab,
    required this.turned,
    required this.style,
  }) : finger = forward ? grab : turned;

  /// Forward = the current page leaves; backward = the previous returns.
  final bool forward;

  /// The page that becomes current if the turn commits.
  final PageRef target;

  /// Where the turning sheet is held, and where the finger must reach for
  /// it to be fully turned away.
  final Offset grab;
  final Offset turned;
  final PageTurnStyle style;

  Offset finger;

  /// Curl textures and shader (curl style only).
  ui.Image? frontImage;
  ui.Image? underImage;
  ui.FragmentShader? shader;

  // Settle animation.
  Offset animFrom = Offset.zero;
  Offset animTo = Offset.zero;
  bool arch = false;
  bool commit = false;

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
    shader?.dispose();
  }
}

/// Horizontal drags that start on the left screen edge belong to the
/// route's swipe-back gesture, never to a page turn.
class _EdgeAwareDrag extends HorizontalDragGestureRecognizer {
  static const double _edge = 22;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event.position.dx <= _edge) return false;
    return super.isPointerAllowed(event);
  }
}

class _PagedBookViewState extends ConsumerState<PagedBookView>
    with TickerProviderStateMixin {
  BookLayout? _layout;
  _LayoutKey? _key;
  PageFrame? _frame;
  PageRef _ref = const PageRef(0, 0);
  Timer? _paginate;

  late final AnimationController _settle = AnimationController(vsync: this)
    ..addListener(_onSettleTick)
    ..addStatusListener(_onSettleStatus);
  _Turn? _turn;
  Offset? _dragStart;

  /// First line of the Line Guide band on the current page.
  int _guideLine = 0;
  bool _guidePlaying = false;
  Timer? _guideTimer;
  bool _guideDragging = false;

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
    chapterPage: (c) => _layout?.chapterStartPage(c),
  );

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
    _guideTimer?.cancel();
    _edgeTurn?.cancel();
    _selection.dispose();
    _settle.dispose();
    _turn?.dispose();
    _layout?.dispose();
    super.dispose();
  }

  // ---- Layout ------------------------------------------------------------

  PageFrame _frameFor(Size size, AppSettings s) {
    final pad = MediaQuery.paddingOf(context);
    // A comfortable measure on wide screens: never more than ~70
    // characters a line, centred.
    final maxText = s.bookFontSize * 36;
    final margin = math.max(s.bookMargin, (size.width - maxText) / 2);
    const header = 44.0, footer = 40.0;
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
    final frame = _frameFor(size, s);
    final typography = bookTypographyFor(
      s,
      ka,
      MediaQuery.textScalerOf(context),
    );
    final key = _LayoutKey(size, typography, frame.content);
    if (key == _key && _layout != null) return;
    _paginate?.cancel();
    _cancelTurn();
    _layout?.dispose();
    final layout = BookLayout(
      tokens: _c.tokens,
      paragraphs: widget.paragraphs,
      chapters: widget.chapters,
      typography: typography,
      pageSize: frame.content.size,
    );
    _layout = layout;
    _key = key;
    _frame = frame;
    if (layout.isEmpty) return;
    // Re-anchor on the cursor: a font change keeps you on the same line.
    final anchor = _c.index;
    _ref = layout.refForToken(anchor);
    _guideLine = _bandStartFor(layout.page(_ref), anchor);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _publishStatus();
      _schedulePagination();
    });
  }

  /// Lays out the rest of the book a section at a time, nearest first,
  /// leaving room for frames in between.
  void _schedulePagination() {
    _paginate?.cancel();
    final layout = _layout;
    if (layout == null || layout.isComplete) return;
    _paginate = Timer(const Duration(milliseconds: 12), () {
      if (!mounted || _layout != layout) return;
      // Never mid-turn: a section's layout would land as a dropped frame.
      if (_turn == null) {
        layout.paginateNextPending(near: _ref.section);
        _publishStatus();
      }
      _schedulePagination();
    });
  }

  // ---- Cursor ----------------------------------------------------------

  BookPage? get _page {
    final layout = _layout;
    if (layout == null || layout.isEmpty) return null;
    return layout.page(_ref);
  }

  /// Writes the reading spot (the guide's line, else the page's first
  /// word) into the shared cursor.
  void _syncCursor() {
    final page = _page;
    if (page == null) return;
    final s = ref.read(settingsProvider);
    final token = s.lineGuideEnabled && page.lines.isNotEmpty
        ? page.lines[_guideLine.clamp(0, page.lines.length - 1)].startToken
        : page.startToken;
    if (token == _c.index) return;
    _ownSeek = true;
    _c.seekTo(token);
    _ownSeek = false;
  }

  /// The cursor moved from outside (undo, scrubber, a sheet's jump).
  void _onCursor() {
    if (_ownSeek || _turn != null) return;
    final layout = _layout;
    final page = _page;
    if (layout == null || page == null) return;
    final idx = _c.index;
    final guideLine = _bandStartFor(page, idx);
    if (page.containsToken(idx) && guideLine == _guideLine) return;
    setState(() {
      if (!page.containsToken(idx)) _ref = layout.refForToken(idx);
      _guideLine = _bandStartFor(layout.page(_ref), idx);
    });
    _publishStatus();
  }

  void _reveal(int token) {
    final layout = _layout;
    if (layout == null || layout.isEmpty) return;
    _selection.clear();
    _cancelTurn();
    setState(() {
      _ref = layout.refForToken(token);
      _guideLine = _bandStartFor(layout.page(_ref), token);
    });
    _ownSeek = true;
    _c.seekTo(token);
    _ownSeek = false;
    _publishStatus();
  }

  void _publishStatus() {
    final layout = _layout;
    final page = _page;
    final nc = widget.normalController;
    if (layout == null || page == null || nc == null) return;
    final global = layout.globalPageIndex(_ref);
    nc.status.value = PageStatus(
      chapterTitle: widget.chapters.isEmpty
          ? null
          : widget.chapters[page.chapter].title,
      page: global == null ? null : global + 1,
      totalPages: layout.totalPages,
      pagesLeftInChapter: layout.pagesLeftInChapter(_ref),
      startToken: page.startToken,
      endToken: page.endToken,
    );
  }

  // ---- Line Guide --------------------------------------------------------

  int _bandLines() => ref.read(settingsProvider).lineGuideLines;

  /// The band start that shows [token] on [page], aligned to the band grid
  /// (so stepping never re-reads a line).
  int _bandStartFor(BookPage page, int token) {
    if (page.lines.isEmpty) return 0;
    var line = page.lines.indexWhere((l) => token < l.endToken);
    if (line < 0) line = page.lines.length - 1;
    final n = _bandLines();
    return (line ~/ n) * n;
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
    final page = _page;
    if (page == null) return;
    final n = _bandLines();
    final next = _guideLine + direction * n;
    widget.onActivity?.call();
    if (next >= page.lines.length) {
      _turnByTap(forward: true);
      return;
    }
    if (next < 0) {
      _turnByTap(forward: false);
      return;
    }
    setState(() => _guideLine = next);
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
  }

  void _armGuideTimer() {
    _guideTimer?.cancel();
    final page = _page;
    if (page == null || page.lines.isEmpty) return;
    final s = ref.read(settingsProvider);
    final end = math.min(_guideLine + s.lineGuideLines, page.lines.length);
    var words = 0;
    for (var i = _guideLine; i < end; i++) {
      words += page.lines[i].wordCount;
    }
    _guideTimer = Timer(lineGuideDwell(words: words, wpm: s.targetWpm), () {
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
    final target = forward ? layout.next(_ref) : layout.previous(_ref);
    if (target == null) {
      Haptics.tick();
      return null;
    }
    final s = ref.read(settingsProvider);
    final style = _effectiveStyle(s);
    final size = frame.size;
    final turn = _Turn(
      forward: forward,
      target: target,
      grab: grab,
      turned: fullyTurnedFinger(grab, size),
      style: style,
    );
    if (style == PageTurnStyle.curl) {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final ka = KaTheme.of(context);
      final current = layout.page(_ref);
      final other = layout.page(target);
      ui.Image render(BookPage p, PageRef r) => renderPageImage(
        layout: layout,
        page: p,
        frame: frame,
        visuals: _visuals(ka),
        furniture: _furniture(r, p),
        pixelRatio: dpr,
        highlightQuery: widget.highlightQuery,
        marks: _marks(ka),
      );
      turn
        ..frontImage = forward ? render(current, _ref) : render(other, target)
        ..underImage = forward ? render(other, target) : render(current, _ref)
        ..shader = PageCurlShader.programOrNull!.fragmentShader();
    }
    _guideTimer?.cancel();
    return turn;
  }

  void _turnByTap({required bool forward}) {
    if (_turn != null) _finishTurnNow();
    final frame = _frame;
    if (frame == null) return;
    final size = frame.size;
    // A canned turn lifts from just above the bottom corner and arcs, so
    // the fold sweeps through a diagonal like a thumb flicking the page.
    final turn = _beginTurn(
      forward: forward,
      grab: Offset(size.width, size.height * 0.9),
    );
    if (turn == null) return;
    Haptics.tick();
    setState(() => _turn = turn);
    _animateTurn(commit: true, arch: true);
  }

  void _animateTurn({required bool commit, bool arch = false}) {
    final turn = _turn;
    if (turn == null) return;
    turn
      ..animFrom = turn.finger
      ..commit = commit
      ..arch = arch
      ..animTo = commit
          ? (turn.forward ? turn.turned : turn.grab)
          : (turn.forward ? turn.grab : turn.turned);
    final full = switch (turn.style) {
      PageTurnStyle.curl => 520,
      PageTurnStyle.slide => 340,
      _ => 240,
    };
    final span = (turn.grab.dx - turn.turned.dx).abs();
    final remaining = span == 0
        ? 1.0
        : ((turn.animTo.dx - turn.finger.dx).abs() / span).clamp(0.0, 1.0);
    _settle.duration = Duration(
      milliseconds: math.max(110, (full * (arch ? 1.0 : remaining)).round()),
    );
    _settle.forward(from: 0);
  }

  void _onSettleTick() {
    final turn = _turn;
    if (turn == null) return;
    final t = Curves.easeInOutCubic.transform(_settle.value);
    var f = Offset.lerp(turn.animFrom, turn.animTo, t)!;
    if (turn.arch) {
      final lift =
          math.sin(math.pi * _settle.value) * (_frame?.size.height ?? 0);
      f = f.translate(0, -lift * 0.06);
    }
    setState(() => turn.finger = f);
  }

  void _onSettleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _endTurn();
  }

  void _finishTurnNow() {
    final turn = _turn;
    if (turn == null) return;
    _settle.stop();
    if (!turn.commit) {
      // A drag still in hand or settling back — land it where it's going.
      turn.commit = turn.progress > 0.5;
    }
    _endTurn();
  }

  void _endTurn() {
    final turn = _turn;
    if (turn == null) return;
    _turn = null;
    final layout = _layout;
    if (turn.commit && layout != null) {
      final s = ref.read(settingsProvider);
      final page = layout.page(turn.target);
      _ref = turn.target;
      if (s.lineGuideEnabled) {
        final n = s.lineGuideLines;
        _guideLine = turn.forward
            ? 0
            : (math.max(0, page.lines.length - 1) ~/ n) * n;
      }
      _syncCursor();
      widget.onActivity?.call();
      widget.onPageTurned?.call();
      _publishStatus();
    }
    turn.dispose();
    if (mounted) setState(() {});
    if (_guidePlaying) _armGuideTimer();
  }

  void _cancelTurn() {
    _settle.stop();
    _turn?.dispose();
    _turn = null;
  }

  // ---- Gestures ----------------------------------------------------------

  void _onTapUp(TapUpDetails d) {
    final frame = _frame;
    if (frame == null || _handleTouched) return;
    // While something is selected a tap only puts it down again.
    if (_selection.isActive) {
      _selection.clear();
      return;
    }
    if (_openHighlightAt(d.localPosition)) return;
    final s = ref.read(settingsProvider);
    final x = d.localPosition.dx;
    final w = frame.size.width;
    final page = _page;
    if (s.lineGuideEnabled && page != null && page.lines.isNotEmpty) {
      final band = _bandRect(page, s);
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
        if (s.lineGuideAutoPace) {
          _toggleGuidePlayback();
        } else {
          widget.onSurfaceTap?.call();
        }
        return;
      }
    }
    if (x > w * 0.7) {
      _turnByTap(forward: true);
    } else if (x < w * 0.3) {
      _turnByTap(forward: false);
    } else {
      widget.onSurfaceTap?.call();
    }
  }

  void _onDragStart(DragStartDetails d) {
    if (_turn != null) _finishTurnNow();
    _dragStart = d.localPosition;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final start = _dragStart;
    final frame = _frame;
    if (start == null || frame == null) return;
    final delta = d.localPosition - start;
    var turn = _turn;
    if (turn == null) {
      if (delta.dx.abs() < 2) return;
      turn = _beginTurn(
        forward: delta.dx < 0,
        grab: grabPointFor(start, frame.size),
      );
      if (turn == null) {
        _dragStart = null; // edge of the book — ignore the rest of it
        return;
      }
      _turn = turn;
    }
    final w = frame.size.width;
    // Forward: the held edge follows the finger 1:1. Backward: the fold
    // follows the finger, which means the sheet's edge moves twice as far.
    final f = turn.forward
        ? turn.grab + delta
        : turn.turned + Offset(delta.dx * 2, delta.dy);
    setState(() => turn!.finger = Offset(math.min(f.dx, w), f.dy));
  }

  void _onDragEnd(DragEndDetails d) {
    final turn = _turn;
    _dragStart = null;
    if (turn == null) return;
    final vx = d.velocity.pixelsPerSecond.dx;
    final p = turn.progress;
    final commit = turn.forward
        ? vx < -320 || (vx < 320 && p > 0.33)
        : vx > 320 || (vx > -320 && p > 0.33);
    if (commit) Haptics.tick();
    _animateTurn(commit: commit);
  }

  void _onDragCancel() {
    _dragStart = null;
    if (_turn != null && !_settle.isAnimating) _animateTurn(commit: false);
  }

  void _onLongPressStart(LongPressStartDetails d) {
    final frame = _frame;
    final page = _page;
    if (frame == null || page == null || _turn != null || _handleTouched) {
      return;
    }
    final s = ref.read(settingsProvider);
    if (s.lineGuideEnabled) {
      final band = _bandRect(page, s);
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
    final page = _page;
    if (frame == null || page == null || page.lines.isEmpty) return;
    final y = d.localPosition.dy - frame.content.top;
    var line = page.lines.indexWhere((l) => y < l.bottom);
    if (line < 0) line = page.lines.length - 1;
    if (line != _guideLine) {
      Haptics.tick();
      setState(() => _guideLine = line);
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
    final show = _selection.menuVisible;
    if (show && !_menuPortal.isShowing) {
      _menuPortal.show();
    } else if (!show && _menuPortal.isShowing) {
      _menuPortal.hide();
    }
    setState(() {});
  }

  /// The token under [p] (surface coordinates) on the current page.
  ///
  /// [strict] demands the point actually be on a word (long-press, taps);
  /// otherwise the nearest word on the page is returned, which is what a
  /// handle dragged into a margin or a paragraph gap wants.
  int? _tokenAt(Offset p, {bool strict = false}) {
    final layout = _layout;
    final frame = _frame;
    final page = _page;
    if (layout == null || frame == null || page == null) return null;
    final slots = [
      for (final s in page.slots)
        if (s.height > 0) s,
    ];
    if (slots.isEmpty) return null;
    final y = p.dy - frame.content.top;
    final x = p.dx - frame.content.left;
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
      final hit = pageRangeRects(
        layout,
        page,
        frame,
        token,
        token + 1,
      ).any((r) => r.inflate(10).contains(p));
      if (!hit) return null;
    }
    return token;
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

  /// The selection's line rects on the current page (surface coordinates).
  List<Rect> _selectionRects() {
    final range = _selection.range;
    final layout = _layout;
    final frame = _frame;
    final page = _page;
    if (range == null || layout == null || frame == null || page == null) {
      return const [];
    }
    return pageRangeRects(layout, page, frame, range.start, range.end);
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
    final w = frame.size.width;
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
      final layout = _layout;
      final range = _selection.range;
      if (!mounted || _dragStartHandle == null) return;
      if (layout == null || range == null) return;
      if (start) {
        final prev = layout.previous(_ref);
        if (prev == null) return;
        _selection.extend(
          TokenRange(layout.page(prev).endToken - 1, range.end),
        );
        _turnByTap(forward: false);
      } else {
        final next = layout.next(_ref);
        if (next == null) return;
        _selection.extend(
          TokenRange(range.start, layout.page(next).startToken + 1),
        );
        _turnByTap(forward: true);
      }
    });
  }

  /// The live selection, for tests.
  @visibleForTesting
  ReaderSelection get debugSelection => _selection;

  /// Line rects of `[start, end)` on the current page, for tests.
  @visibleForTesting
  List<Rect> debugRangeRects(int start, int end) {
    final layout = _layout;
    final frame = _frame;
    final page = _page;
    if (layout == null || frame == null || page == null) return const [];
    return pageRangeRects(layout, page, frame, start, end);
  }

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
    if (anchor == null || _turn != null) return const SizedBox.shrink();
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
    final page = _page;
    if (range == null || page == null || _selection.isEditing) return const [];
    if (_turn != null) return const [];
    final rects = _selectionRects();
    if (rects.isEmpty) return const [];
    return [
      if (range.start >= page.startToken)
        SelectionHandle(
          start: true,
          line: rects.first,
          color: ka.accent,
          onDragStart: (g) => _onHandleDown(true, g),
          onDragUpdate: _onHandleMove,
          onDragEnd: _onHandleUp,
        ),
      if (range.end <= page.endToken)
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
  );

  PageFurniture _furniture(PageRef r, BookPage page) {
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
    return PageFurniture(
      header:
          page.indexInSection == 0 &&
              page.slots.first.paragraph ==
                  widget.chapters[page.chapter].firstParagraph
          ? null // a chapter's opening page carries its own heading
          : (chapterTitle ?? widget.book.title),
      footerLeft: global == null
          ? null
          : total == null
          ? '${global + 1}'
          : l10n.readerPageOfTotal(global + 1, total),
      footerRight: left == null
          ? null
          : left == 0
          ? l10n.readerLastPageInChapter
          : l10n.readerPagesLeftInChapter(left),
      bookmarked: bookmarks.any((b) => page.containsToken(b.tokenIndex)),
    );
  }

  Rect? _bandRect(BookPage page, AppSettings s) {
    final frame = _frame;
    if (frame == null || page.lines.isEmpty) return null;
    final first = _guideLine.clamp(0, page.lines.length - 1);
    final last = math.min(first + s.lineGuideLines, page.lines.length) - 1;
    final top = frame.content.top + page.lines[first].top - 3;
    final bottom = frame.content.top + page.lines[last].bottom + 3;
    return Rect.fromLTRB(0, top, frame.size.width, bottom);
  }

  Widget _pageView(PageRef r, KaTheme ka) {
    final layout = _layout!;
    final page = layout.page(r);
    return CustomPaint(
      size: Size.infinite,
      painter: BookPagePainter(
        layout: layout,
        page: page,
        frame: _frame!,
        visuals: _visuals(ka),
        furniture: _furniture(r, page),
        highlightQuery: widget.highlightQuery,
        marks: _marks(ka),
      ),
    );
  }

  Widget _surface(KaTheme ka) {
    final turn = _turn;
    if (turn == null) return _pageView(_ref, ka);
    final w = _frame!.size.width;
    final p = turn.progress;
    switch (turn.style) {
      case PageTurnStyle.curl:
        return CustomPaint(
          size: Size.infinite,
          painter: PageCurlPainter(
            shader: turn.shader!,
            front: turn.frontImage!,
            under: turn.underImage!,
            geometry: curlFor(
              grab: turn.grab,
              finger: turn.finger,
              size: _frame!.size,
            ),
            paper: ka.readerCanvas,
            dark: ka.brightness == Brightness.dark,
          ),
        );
      case PageTurnStyle.slide:
        final leaving = turn.forward ? _ref : turn.target;
        final arriving = turn.forward ? turn.target : _ref;
        // Forward: the current page slides off left as the next follows;
        // backward: the previous page slides back in from the left.
        final shift = turn.forward ? -p * w : -(1 - p) * w;
        return ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: Transform.translate(
                  offset: Offset(shift + w, 0),
                  child: _pageView(arriving, ka),
                ),
              ),
              Positioned.fill(
                child: Transform.translate(
                  offset: Offset(shift, 0),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.18),
                          blurRadius: 18,
                        ),
                      ],
                    ),
                    child: _pageView(leaving, ka),
                  ),
                ),
              ),
            ],
          ),
        );
      case PageTurnStyle.fade:
      case PageTurnStyle.scroll:
        final from = turn.forward ? _ref : turn.target;
        final to = turn.forward ? turn.target : _ref;
        final t = turn.forward ? p : 1 - p;
        return Stack(
          children: [
            Positioned.fill(child: _pageView(to, ka)),
            Positioned.fill(
              child: Opacity(opacity: 1 - t, child: _pageView(from, ka)),
            ),
          ],
        );
    }
  }

  String _pageSemantics(BookPage page) {
    final tokens = _c.tokens;
    final b = StringBuffer();
    for (var i = page.startToken; i < page.endToken && i < tokens.length; i++) {
      if (b.isNotEmpty) b.write(' ');
      b.write(tokens[i].text);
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
        final page = _page;
        if (page == null) {
          return ColoredBox(color: ka.readerCanvas);
        }
        final band = settings.lineGuideEnabled && _turn == null
            ? _bandRect(page, settings)
            : null;
        final l10n = AppLocalizations.of(context)!;
        final selecting = _selection.isActive;
        return RawGestureDetector(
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
              _EdgeAwareDrag:
                  GestureRecognizerFactoryWithHandlers<_EdgeAwareDrag>(
                    _EdgeAwareDrag.new,
                    (d) => d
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
          child: Semantics(
            container: true,
            label: _pageSemantics(page),
            hint: l10n.readerPageTurnHint,
            onScrollLeft: () => _turnByTap(forward: true),
            onScrollRight: () => _turnByTap(forward: false),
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
                        dim: settings.lineGuideDim,
                        veil: ka.readerCanvas,
                        accent: ka.accent,
                        left: _frame!.content.left,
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
      },
    );
  }
}
