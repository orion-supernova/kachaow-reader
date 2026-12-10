import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'book_typography.dart';
import 'line_guide.dart';
import 'reader_context.dart';

/// What a Read-mode surface reports for the bottom bar's page readout.
class PageStatus {
  const PageStatus({
    required this.chapterTitle,
    this.page,
    this.totalPages,
    this.pagesLeftInChapter,
    this.startToken,
    this.endToken,
  });

  final String? chapterTitle;

  /// The token range on screen (paged surface), for the bookmark ribbon.
  final int? startToken;
  final int? endToken;

  /// 1-based page in the book, once known.
  final int? page;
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
  });

  final void Function(int tokenIndex)? revealToken;
  final VoidCallback? flushPosition;

  /// Moves one unit forward (+1) or back (−1): a page, or a Line Guide line.
  final void Function(int direction)? step;
  final VoidCallback? toggleGuidePlayback;

  /// 0-based first page of a chapter, once paginated (paged surface only).
  final int? Function(int chapter)? chapterPage;
}

/// Bridges the Read-mode surface and its host, so the top bar's sheets can
/// ask the page to jump, the keyboard can turn pages, and a mode switch can
/// flush the read-to position into the cursor before the view goes.
class NormalBookController {
  BookSurfaceHooks? _hooks;
  Object? _owner;

  /// Page readout for the bottom bar (null on the scrolling surface).
  final ValueNotifier<PageStatus?> status = ValueNotifier(null);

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

  void dispose() => status.dispose();
}

/// Plain, self-paced reading: the whole book as scrollable paragraphs with
/// no pacing engine and no moving highlight. The scroll position *is* the
/// reading position — the topmost visible paragraph is written back to the
/// shared cursor so progress and resume keep working across modes.
/// Long-press a paragraph to bookmark it.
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

  @override
  void initState() {
    super.initState();
    _paragraphs = widget.paragraphs ?? ReaderContext.paragraphs(_tokens);
    // keepScrollOffset: false — the route's PageStorage would otherwise
    // override the seeded offset with a stale one on repeat mode entries.
    _scroll = ScrollController(
      initialScrollOffset: widget.initialOffset ?? 0,
      keepScrollOffset: false,
    )..addListener(_reportScroll);
    _settled = widget.initialOffset != null;
    _attach();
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
    _guideTicker?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _attach() => widget.normalController?.attach(
    this,
    BookSurfaceHooks(
      revealToken: _revealTokenIndex,
      flushPosition: _trackPosition,
      step: _step,
      toggleGuidePlayback: _toggleAutoScroll,
    ),
  );

  // ---- Line Guide (scrolling) ------------------------------------------
  //
  // On the scrolling surface the guide is a fixed reading band the text
  // moves under. Steps scroll by exactly one body line; auto-pace becomes a
  // smooth auto-scroll at the reader's target WPM.

  Ticker? _guideTicker;
  Duration _lastTick = Duration.zero;

  /// The band's top, as a fraction of the viewport.
  static const double _bandFraction = 0.3;

  bool get _autoScrolling => _guideTicker?.isActive ?? false;

  double _lineExtent() => bookLineExtent(
    ref.read(settingsProvider),
    MediaQuery.textScalerOf(context),
  );

  /// Keyboard / host step: one line with the guide on, else most of a
  /// screen (the next "page" of a scroll).
  void _step(int direction) {
    if (!_scroll.hasClients) return;
    final s = ref.read(settingsProvider);
    final pos = _scroll.position;
    final delta = s.lineGuideEnabled
        ? _lineExtent() * s.lineGuideLines
        : pos.viewportDimension * 0.85;
    _scroll.animateTo(
      (pos.pixels + direction * delta).clamp(0.0, pos.maxScrollExtent),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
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
      wpm: s.targetWpm,
      lineExtent: _lineExtent(),
      textWidth: width - s.bookMargin * 2,
      fontSize: MediaQuery.textScalerOf(context).scale(s.bookFontSize),
    );
    final next = pos.pixels + pxPerSec * dt;
    if (next >= pos.maxScrollExtent) {
      _scroll.jumpTo(pos.maxScrollExtent);
      _guideTicker?.stop();
      setState(() {});
      return;
    }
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

  void _revealTokenIndex(int tokenIndex) =>
      _revealPara(_paraIndexFor(tokenIndex));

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
    if (tracked != null) {
      widget.controller.seekTo(_paragraphs[tracked].startToken);
      // The seek changed the cursor — re-report so the saved offset stays
      // paired with the index it was captured at.
      _reportScroll();
    }
  }

  Future<void> _toggleBookmark(int paraIndex, Bookmark? existing) async {
    final repo = ref.read(libraryRepositoryProvider);
    if (existing != null) {
      Haptics.tick();
      await repo.removeBookmark(existing.id);
      if (mounted) {
        KaToast.show(
          context,
          message: AppLocalizations.of(context)!.bookmarkRemoved,
          icon: context.icons.bookmark,
        );
      }
    } else {
      Haptics.press();
      final para = _paragraphs[paraIndex];
      final text = para.text;
      final preview = text.length <= 96 ? text : '${text.substring(0, 96)}…';
      await repo.addBookmark(
        bookId: widget.book.id,
        tokenIndex: para.startToken,
        preview: preview,
      );
      if (mounted) {
        KaToast.show(
          context,
          message: AppLocalizations.of(context)!.bookmarkAdded,
          icon: context.icons.bookmarkFilled,
        );
      }
    }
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
        itemBuilder: (context, i) => _NormalParagraphTile(
          index: i,
          slice: _paragraphs[i],
          bookmarked: marked.containsKey(i),
          settings: settings,
          ka: ka,
          registry: _tiles,
          onToggleBookmark: () => _toggleBookmark(i, marked[i]),
        ),
      ),
    );

    return NotificationListener<ScrollEndNotification>(
      onNotification: (_) {
        _trackPosition();
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.maxHeight;
          final bandHeight =
              bookLineExtent(settings, MediaQuery.textScalerOf(context)) *
                  settings.lineGuideLines +
              8;
          final bandTop = viewport * _bandFraction;
          // Translucent tap layer under the list: toggles the chrome (or
          // steps the Line Guide) without blocking scroll drags or the
          // paragraphs' bookmark long-press.
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: guideOn ? null : widget.onSurfaceTap,
            onTapUp: guideOn
                ? (d) => _onGuideTap(d, viewport, bandTop, bandHeight)
                : null,
            child: Stack(
              children: [
                Positioned.fill(child: list),
                if (guideOn)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: LineGuideVeil(
                        bandTop: bandTop,
                        bandHeight: bandHeight,
                        dim: settings.lineGuideDim,
                        veil: ka.readerCanvas,
                        accent: ka.accent,
                        playing: _autoScrolling,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// One paragraph in Normal mode. Registers its context with the list for
/// position tracking, and toggles its bookmark on a quick long-press.
class _NormalParagraphTile extends StatefulWidget {
  const _NormalParagraphTile({
    required this.index,
    required this.slice,
    required this.bookmarked,
    required this.settings,
    required this.ka,
    required this.registry,
    required this.onToggleBookmark,
  });

  final int index;
  final ParagraphSlice slice;
  final bool bookmarked;
  final AppSettings settings;
  final KaTheme ka;

  /// Shared index → context map owned by the list. Registration follows the
  /// widget's index because the list recycles elements: a tile that starts
  /// as paragraph 5 can be rebuilt as paragraph 40 after a long jump.
  final Map<int, BuildContext> registry;

  final VoidCallback onToggleBookmark;

  @override
  State<_NormalParagraphTile> createState() => _NormalParagraphTileState();
}

class _NormalParagraphTileState extends State<_NormalParagraphTile> {
  @override
  void initState() {
    super.initState();
    widget.registry[widget.index] = context;
  }

  @override
  void didUpdateWidget(_NormalParagraphTile old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      if (identical(old.registry[old.index], context)) {
        old.registry.remove(old.index);
      }
      widget.registry[widget.index] = context;
    }
  }

  @override
  void dispose() {
    if (identical(widget.registry[widget.index], context)) {
      widget.registry.remove(widget.index);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = widget.ka;
    final slice = widget.slice;
    final style = slice.isHeading
        ? bookHeadingStyle(widget.settings, color: ka.readerInk)
        : bookBodyStyle(widget.settings, color: ka.readerInk);

    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: kQuickLongPress),
              (l) => l.onLongPressStart = (_) => widget.onToggleBookmark(),
            ),
      },
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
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
            Expanded(
              child: Text(
                slice.text,
                style: style,
                textAlign: slice.isHeading
                    ? TextAlign.start
                    : bookTextAlign(widget.settings),
              ),
            ),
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
    );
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
