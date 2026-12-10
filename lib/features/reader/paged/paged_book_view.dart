import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_toast.dart';
import '../../../data/db/app_database.dart';
import '../../../engine/rsvp_controller.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../providers.dart';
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
///  * long-press — bookmark the paragraph under the finger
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
    if (frame == null) return;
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
    if (frame == null || page == null || _turn != null) return;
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
    final y = d.localPosition.dy - frame.content.top;
    for (final slot in page.slots) {
      if (y >= slot.top - 6 && y <= slot.top + slot.height + 6) {
        unawaited(_toggleBookmark(slot.paragraph));
        return;
      }
    }
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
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
    if (!_guideDragging) return;
    setState(() => _guideDragging = false);
    _syncCursor();
    if (_guidePlaying) _armGuideTimer();
  }

  Future<void> _toggleBookmark(int paragraph) async {
    final repo = ref.read(libraryRepositoryProvider);
    final bookmarks =
        ref.read(bookmarksProvider(widget.book.id)).value ?? const <Bookmark>[];
    final slice = widget.paragraphs[paragraph];
    final existing = bookmarks
        .where((b) => slice.contains(b.tokenIndex))
        .firstOrNull;
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    if (existing != null) {
      Haptics.tick();
      await repo.removeBookmark(existing.id);
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.bookmarkRemoved,
          icon: icons.bookmark,
        );
      }
    } else {
      Haptics.press();
      final text = slice.text;
      await repo.addBookmark(
        bookId: widget.book.id,
        tokenIndex: slice.startToken,
        preview: text.length <= 96 ? text : '${text.substring(0, 96)}…',
      );
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.bookmarkAdded,
          icon: icons.bookmarkFilled,
        );
      }
    }
  }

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
    // Repaint the ribbon when bookmarks change.
    ref.watch(bookmarksProvider(widget.book.id));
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
        return RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            TapGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (t) => t.onTapUp = _onTapUp,
                ),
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
                Positioned.fill(child: RepaintBoundary(child: _surface(ka))),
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
              ],
            ),
          ),
        );
      },
    );
  }
}
