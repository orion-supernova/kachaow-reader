import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/ka_theme.dart';
import 'annotations/annotation_painting.dart';
import 'book_paragraph.dart';
import 'book_typography.dart';
import 'figures/book_figures.dart';
import 'figures/figure_view.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';
import '../../core/theme/ka_tokens.dart';

/// Shared pieces of the two scrolling book surfaces (Read · Scroll and
/// Guided), built so a scroll sets the book exactly like a page does: the
/// same margins, the same space between paragraphs, the same header band —
/// so switching between Pages and Scroll keeps every line where it was.

// ---- Paragraph tile ------------------------------------------------------

/// One paragraph's frame on a scrolling surface: the page's own space above
/// it ([bookGapAbove], with a scene break's ornament centred in it), then
/// the text set [margin] in from each side. Nothing else adds height, so
/// the distance from one line to the next is the paged layout's.
class BookScrollTile extends StatelessWidget {
  const BookScrollTile({
    super.key,
    required this.slice,
    required this.previous,
    required this.typography,
    required this.margin,
    required this.ornamentColor,
    required this.child,
  });

  final ParagraphSlice slice;
  final ParagraphSlice? previous;
  final BookTypography typography;
  final double margin;
  final Color ornamentColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final gap = bookGapAbove(slice, previous, typography);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (gap > 0)
          slice.sectionBreakBefore && previous != null
              ? SectionOrnament(
                  color: ornamentColor,
                  em: typography.em,
                  height: gap,
                )
              : SizedBox(height: gap),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          // Chapter titles are headings to screen readers, so the
          // headings rotor (VoiceOver) / navigation (TalkBack) walks the
          // book chapter by chapter.
          child: slice.isHeading
              ? Semantics(header: true, child: child)
              : child,
        ),
      ],
    );
  }
}

/// A scrolling surface's list item for paragraph [paragraph]: its [tile],
/// then the pictures the book sets after it (see [BookFigures.after]).
/// The pictures sit outside the tile — below its text, never moving a
/// line of it, and out of reach of the tile's own gestures.
Widget bookScrollItem({
  required Widget tile,
  required int paragraph,
  required BookFigures? figures,
  required BookTypography typography,
  required double margin,
}) {
  final indices = figures?.after(paragraph) ?? const <int>[];
  if (figures == null || indices.isEmpty) return tile;
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      tile,
      BookFigureBlocks(
        figures: figures,
        indices: indices,
        typography: typography,
        margin: margin,
      ),
    ],
  );
}

// ---- Edge bands ----------------------------------------------------------

/// The scrolling surfaces' page edges: at the top, the header band of a
/// page (the running head on the paper, the text dissolving into it rather
/// than being cut off under the status bar); at the foot, a short fade so
/// the last line never ends on a hard edge by the home indicator.
class BookEdgeBands extends StatelessWidget {
  const BookEdgeBands({
    super.key,
    this.header,
    this.footerHeight = 28,
    this.showHeader = true,
  });

  /// The running head (the chapter), as the page prints it.
  final String? header;
  final double footerHeight;

  /// The head fades away while the reader chrome's own title is up.
  final bool showHeader;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = ka.readerCanvas;
    final head = header?.trim();
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: kBookHeaderBand,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [paper, paper, paper.withValues(alpha: 0)],
                  stops: const [0, 0.74, 1],
                ),
              ),
              child: head == null || head.isEmpty
                  ? null
                  : AnimatedOpacity(
                      opacity: showHeader ? 1 : 0,
                      duration: KaMotion.swift,
                      child: Padding(
                        // The paged header's centre line.
                        padding: const EdgeInsets.fromLTRB(48, 0, 48, 0),
                        child: Align(
                          alignment: const Alignment(0, -0.05),
                          child: Text(
                            head,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ka
                                .ui(size: 11)
                                .copyWith(
                                  color: ka.inkFaint,
                                  letterSpacing: 0.3,
                                ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: footerHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [paper, paper.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Line geometry -------------------------------------------------------

/// A line of text on a scrolling surface, in some reference box's
/// coordinates: its paragraph, the token it opens with, and its box.
class ScrollLine {
  const ScrollLine({
    required this.paragraph,
    required this.token,
    required this.top,
    required this.bottom,
  });

  final int paragraph;
  final int token;
  final double top;
  final double bottom;

  double get height => bottom - top;
}

/// The line box (top and bottom, in [rp]'s own coordinates) holding
/// character [char].
(double, double)? charLineBox(RenderParagraph rp, int char) {
  final boxes = rp.getBoxesForSelection(
    TextSelection(baseOffset: char, extentOffset: char + 1),
    boxHeightStyle: ui.BoxHeightStyle.max,
  );
  if (boxes.isEmpty) {
    final at = TextPosition(offset: char);
    final top = rp.getOffsetForCaret(at, Rect.zero).dy;
    return (top, top + rp.getFullHeightForCaret(at));
  }
  var top = boxes.first.top, bottom = boxes.first.bottom;
  for (final b in boxes.skip(1)) {
    top = math.min(top, b.top);
    bottom = math.max(bottom, b.bottom);
  }
  return (top, bottom);
}

/// The top of the line [token] sits on, in [rp]'s coordinates.
double? tokenLineTop(RenderParagraph rp, TokenCharIndex index, int token) {
  final i = token - index.firstToken;
  if (i < 0 || i >= index.starts.length) return null;
  return charLineBox(rp, index.starts[i])?.$1;
}

/// The lines of [rp] that tokens `[start, end)` sit on, as boxes spanning
/// the text's whole width (in [rp]'s coordinates).
List<Rect> tokenLines(
  RenderParagraph rp,
  TokenCharIndex index,
  int start,
  int end,
) {
  final a = math.max(start, index.firstToken);
  final b = math.min(end, index.endToken);
  if (a >= b) return const [];
  final boxes = rp.getBoxesForSelection(
    index.charSelection(a, b),
    boxHeightStyle: ui.BoxHeightStyle.max,
  );
  return mergeLineBoxes(boxes);
}

/// The line of [rp] at local height [y] (clamped into the paragraph):
/// its first character and its box.
(int, double, double)? _lineAt(RenderParagraph rp, String text, double y) {
  final h = rp.size.height;
  if (h <= 0) return null;
  // The far left of the line resolves to its first character, however
  // the line is aligned.
  final pos = rp.getPositionForOffset(Offset(-1, y.clamp(0.0, h - 0.01)));
  var first = pos.offset;
  // A verse continuation (or an indented first line) opens with its
  // indent placeholder; a hard break leaves its newline at the head.
  while (first < text.length - 1 &&
      (text.codeUnitAt(first) == 0xFFFC || text.codeUnitAt(first) == 0x0A)) {
    first++;
  }
  final box = charLineBox(rp, math.min(first, math.max(0, text.length - 1)));
  if (box == null) return null;
  return (first, box.$1, box.$2);
}

/// The first line whose top lies at or below [y] (within half a pixel),
/// among the paragraphs [built] (ascending), measured in [ref]'s
/// coordinates. This is what "the line at the top of the page" means on a
/// scrolling surface.
ScrollLine? firstLineAtOrBelow({
  required double y,
  required Iterable<int> built,
  required RenderParagraph? Function(int paragraph) paragraphOf,
  required TokenCharIndex? Function(int paragraph) indexOf,
  required RenderBox ref,
}) {
  for (final i in built) {
    final rp = paragraphOf(i);
    final index = indexOf(i);
    if (rp == null || index == null) continue;
    final top = rp.localToGlobal(Offset.zero, ancestor: ref).dy;
    final h = rp.size.height;
    if (top + h <= y - 0.5) continue; // wholly above
    final text = rp.text.toPlainText(includeSemanticsLabels: false);
    var probe = math.max(0.0, y - top);
    for (var guard = 0; guard < 400 && probe < h; guard++) {
      final line = _lineAt(rp, text, probe);
      if (line == null) break;
      final (char, lineTop, lineBottom) = line;
      if (top + lineTop >= y - 0.5) {
        final int token = index
            .tokenAtChar(char)
            .clamp(
              index.firstToken,
              math.max(index.firstToken, index.endToken - 1),
            );
        return ScrollLine(
          paragraph: i,
          token: token,
          top: top + lineTop,
          bottom: top + lineBottom,
        );
      }
      if (lineBottom <= probe) break; // no progress
      probe = lineBottom + 0.5;
    }
  }
  return null;
}

// ---- Resize-anchored scrolling -------------------------------------------

/// A scroll controller whose position can re-pin the reading line inside
/// the viewport's own layout pass — so a re-wrapped page is corrected
/// before it is ever painted (a post-frame jump would show one wrong frame
/// per resize frame: jitter).
class AnchoredScrollController extends ScrollController {
  AnchoredScrollController({
    super.initialScrollOffset,
    super.keepScrollOffset,
    required this.correction,
    required this.onMoved,
  });

  /// How far the pinned line has drifted in the layout being performed,
  /// or null when nothing is pinned.
  final double? Function() correction;

  /// The list moved by a drag, a fling, a jump or the wheel.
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

/// A line pinned through a resize: [token]'s line stays [y] below the top
/// of the viewport.
class ScrollAnchor {
  const ScrollAnchor({
    required this.paragraph,
    required this.token,
    required this.y,
  });
  final int paragraph;
  final int token;
  final double y;
}

/// The list's viewport, the frame of reference for a pinned line.
RenderBox? viewportOf(RenderObject child) {
  final viewport = RenderAbstractViewport.maybeOf(child);
  return viewport is RenderBox ? viewport as RenderBox : null;
}
