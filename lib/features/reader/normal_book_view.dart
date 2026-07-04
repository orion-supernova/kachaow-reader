import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import 'reader_context.dart';

/// Bridges the Normal book view and its host, so the top bar's bookmark
/// sheet can ask the list to scroll to a bookmarked spot.
class NormalBookController {
  void Function(int tokenIndex)? _revealToken;

  void revealToken(int tokenIndex) => _revealToken?.call(tokenIndex);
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
    this.onSurfaceTap,
  });

  final Book book;

  /// The reader's shared cursor. Never played in this mode; used only to
  /// read the resume position and write the scrolled-to position back.
  final RsvpController controller;

  final NormalBookController? normalController;

  /// A plain tap on the page (not a scroll, not a bookmark long-press) —
  /// the host uses it to toggle the chrome for distraction-free reading.
  final VoidCallback? onSurfaceTap;

  @override
  ConsumerState<NormalBookView> createState() => _NormalBookViewState();
}

class _NormalBookViewState extends ConsumerState<NormalBookView> {
  late final List<ParagraphSlice> _paragraphs;
  late final ScrollController _scroll;

  /// Contexts of currently-built paragraph tiles, so position tracking and
  /// bookmark jumps work on real layout instead of height guesses.
  final Map<int, BuildContext> _tiles = {};

  List<Token> get _tokens => widget.controller.tokens;

  @override
  void initState() {
    super.initState();
    _paragraphs = ReaderContext.paragraphs(_tokens);
    _scroll = ScrollController();
    widget.normalController?._revealToken = _revealTokenIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealPara(_paraIndexFor(widget.controller.index), animate: false);
    });
  }

  @override
  void didUpdateWidget(NormalBookView old) {
    super.didUpdateWidget(old);
    if (widget.normalController != old.normalController) {
      widget.normalController?._revealToken = _revealTokenIndex;
    }
  }

  @override
  void dispose() {
    widget.normalController?._revealToken = null;
    _scroll.dispose();
    super.dispose();
  }

  int _paraIndexFor(int tokenIndex) {
    final found = _paragraphs.indexWhere((p) => p.contains(tokenIndex));
    return found < 0 ? 0 : found;
  }

  void _revealTokenIndex(int tokenIndex) =>
      _revealPara(_paraIndexFor(tokenIndex));

  /// Scrolls paragraph [index] into view. Far targets aren't built yet, so
  /// this estimates by list fraction and retries frame-by-frame until the
  /// paragraph lays out — the same converging approach as the guided view.
  void _revealPara(int index, {bool animate = true, int attempts = 14}) {
    if (!mounted || !_scroll.hasClients || _paragraphs.isEmpty) return;
    final ctx = _tiles[index];
    if (ctx != null && (ctx as Element).mounted) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.18,
        duration: animate ? const Duration(milliseconds: 260) : Duration.zero,
        curve: Curves.easeOut,
      );
      return;
    }
    if (attempts <= 0) return;

    final pos = _scroll.position;
    final max = pos.maxScrollExtent;
    final count = _paragraphs.length;
    var target = ((index / count) * max).clamp(0.0, max);
    if ((target - pos.pixels).abs() < 2) {
      final avgExtent = count > 0 ? max / count : 0;
      final approxIndex = avgExtent > 0 ? pos.pixels / avgExtent : 0;
      final dir = index >= approxIndex ? 1 : -1;
      target = (pos.pixels + dir * pos.viewportDimension).clamp(0.0, max);
    }
    _scroll.jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _revealPara(index, animate: animate, attempts: attempts - 1),
    );
  }

  /// Writes the topmost visible paragraph back to the shared cursor. Called
  /// when a scroll settles; the host persists the position as usual.
  void _trackPosition() {
    final selfBox = context.findRenderObject() as RenderBox?;
    if (selfBox == null || !selfBox.attached) return;
    int? topmost;
    var topmostDy = double.infinity;
    for (final entry in _tiles.entries) {
      final element = entry.value as Element;
      if (!element.mounted) continue;
      final box = element.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final top = box.localToGlobal(Offset.zero, ancestor: selfBox).dy;
      if (top + box.size.height < 64) continue; // scrolled fully past
      if (top < topmostDy) {
        topmostDy = top;
        topmost = entry.key;
      }
    }
    if (topmost != null) {
      widget.controller.seekTo(_paragraphs[topmost].startToken);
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
          message: 'Bookmark removed',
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
          message: 'Bookmarked',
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

    return NotificationListener<ScrollEndNotification>(
      onNotification: (_) {
        _trackPosition();
        return false;
      },
      // Translucent tap layer under the list: toggles the chrome without
      // blocking scroll drags or the paragraphs' bookmark long-press.
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onSurfaceTap,
        child: ListView.builder(
          controller: _scroll,
          cacheExtent: 800,
          padding: const EdgeInsets.fromLTRB(24, 56, 24, 48),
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
    final size = slice.isHeading
        ? widget.settings.readingFontSize * 0.62
        : widget.settings.readingFontSize * 0.44;
    final style = readingTextStyle(
      widget.settings.readingFont,
      size: size,
      color: ka.readerInk,
      weight: slice.isHeading ? FontWeight.w700 : FontWeight.w400,
      height: 1.55,
    );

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
            Expanded(child: Text(slice.text, style: style)),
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
              ref.watch(bookmarksProvider(bookId)).value ??
              const <Bookmark>[];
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
                    'BOOKMARKS',
                    style: ka
                        .ui(size: 11, weight: FontWeight.w600)
                        .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                  ),
                ),
                if (bookmarks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                    child: Text(
                      'No bookmarks yet.\nLong-press a paragraph to keep your place.',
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

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final d = bookmark.createdAt;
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
                    '${d.day} ${_months[d.month - 1]} ${d.year}',
                    style: ka.ui(size: 11).copyWith(color: ka.inkFaint),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Delete bookmark',
              onPressed: onDelete,
              icon: Icon(context.icons.delete, size: 18, color: ka.inkMuted),
            ),
          ],
        ),
      ),
    );
  }
}
