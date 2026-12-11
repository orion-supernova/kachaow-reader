import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../annotations/annotation_painting.dart';
import '../book_paragraph.dart';
import '../book_search.dart';
import '../figures/book_figures.dart';
import 'book_layout.dart';
import '../../../core/theme/ka_pigments.dart';

/// Where a page's parts sit inside the full page rect.
class PageFrame {
  const PageFrame({
    required this.size,
    required this.content,
    required this.headerBaseline,
    required this.footerBaseline,
  });

  /// The whole page (the reading surface).
  final Size size;

  /// The text block.
  final Rect content;

  /// Vertical centre lines of the running header and the folio.
  final double headerBaseline;
  final double footerBaseline;
}

/// Colours and type for page furniture.
class PageVisuals {
  const PageVisuals({
    required this.paper,
    required this.furniture,
    required this.accent,
    required this.highlight,
    required this.furnitureStyle,
    this.gutter = KaPigments.gutterShade,
  });

  final Color paper;

  /// The shade a spread's binding throws onto each page's inner edge.
  final Color gutter;

  /// Running header and folio colour.
  final Color furniture;
  final Color accent;

  /// Search-hit wash.
  final Color highlight;
  final TextStyle furnitureStyle;
}

/// The words printed around the text block.
class PageFurniture {
  const PageFurniture({
    this.header,
    this.footerLeft,
    this.footerRight,
    this.bookmarked = false,
  });

  final String? header;
  final String? footerLeft;
  final String? footerRight;
  final bool bookmarked;
}

/// Which edge of a page is bound into a spread's spine.
enum PageGutter { none, left, right }

/// Paints the soft shade where a page curves into the spine, on its
/// [side] edge.
void paintGutter(Canvas canvas, Size size, PageGutter side, Color shade) {
  if (side == PageGutter.none) return;
  final w = math.min(36.0, size.width * 0.06);
  final atLeft = side == PageGutter.left;
  final rect = atLeft
      ? Rect.fromLTWH(0, 0, w, size.height)
      : Rect.fromLTWH(size.width - w, 0, w, size.height);
  canvas.drawRect(
    rect,
    Paint()
      ..shader = ui.Gradient.linear(
        atLeft ? rect.topLeft : rect.topRight,
        atLeft ? rect.topRight : rect.topLeft,
        [
          shade,
          shade.withValues(alpha: shade.a * 0.35),
          shade.withValues(alpha: 0),
        ],
        const [0, 0.35, 1],
      ),
  );
}

/// Paints one complete page — paper, header, text, folio, ribbon — so the
/// very same pixels can be shown live or rendered into the curl's textures.
/// On a spread, [gutter] shades the edge bound into the spine; a null
/// [page] is the blank facing page of a book's first (or last) spread.
void paintBookPage(
  Canvas canvas, {
  required BookLayout layout,
  required BookPage? page,
  required PageFrame frame,
  required PageVisuals visuals,
  required PageFurniture furniture,
  String? highlightQuery,
  PageMarks marks = PageMarks.none,
  PageGutter gutter = PageGutter.none,
  double pixelRatio = 2,
}) {
  final full = Offset.zero & frame.size;
  canvas.drawRect(full, Paint()..color = visuals.paper);
  if (page == null) {
    paintGutter(canvas, frame.size, gutter, visuals.gutter);
    return;
  }

  // Running header (chapter title) and folio.
  void furnitureText(String text, double centerY, TextAlign align) {
    final tp =
        TextPainter(
          text: TextSpan(text: text, style: visuals.furnitureStyle),
          textDirection: TextDirection.ltr,
          textAlign: align,
          maxLines: 1,
          ellipsis: '…',
        )..layout(
          maxWidth:
              frame.content.width * (align == TextAlign.center ? 0.8 : 0.48),
        );
    final dx = switch (align) {
      TextAlign.left => frame.content.left,
      TextAlign.right => frame.content.right - tp.width,
      _ => frame.content.left + (frame.content.width - tp.width) / 2,
    };
    tp.paint(canvas, Offset(dx, centerY - tp.height / 2));
    tp.dispose();
  }

  final header = furniture.header;
  if (header != null && header.isNotEmpty) {
    furnitureText(header, frame.headerBaseline, TextAlign.center);
  }
  if (furniture.footerLeft case final left?) {
    furnitureText(left, frame.footerBaseline, TextAlign.left);
  }
  if (furniture.footerRight case final right?) {
    furnitureText(right, frame.footerBaseline, TextAlign.right);
  }

  // Highlight and selection washes go down first, under every glyph.
  final style = marks.style;
  final visibleMarks = [
    for (final m in marks.highlights)
      if (m.start < page.endToken && m.end > page.startToken) m,
  ];
  final selection = marks.selection;
  final selectionHere =
      selection != null && selection.overlaps(page.startToken, page.endToken);
  List<Rect> rectsFor(int start, int end) =>
      pageRangeRects(layout, page, frame, start, end);
  if (style != null && (visibleMarks.isNotEmpty || selectionHere)) {
    paintMarkWashes(
      canvas,
      marks: visibleMarks,
      selection: selectionHere ? selection : null,
      style: style,
      rectsFor: rectsFor,
    );
  }

  // Text block: each slot draws a strip of its paragraph's own layout.
  final origin = frame.content.topLeft;
  final query = highlightQuery == null
      ? null
      : foldForSearch(highlightQuery.trim());
  for (final y in page.ornaments) {
    paintSectionOrnament(
      canvas,
      Offset(origin.dx + frame.content.width / 2, origin.dy + y),
      color: layout.typography.ornament,
      em: layout.typography.em,
    );
  }
  for (final slot in page.slots) {
    if (slot.height <= 0) continue;
    final laid = layout.paragraph(slot.paragraph);
    final dx = origin.dx + laid.dx;
    final dy = origin.dy + slot.top - slot.sourceTop;
    canvas.save();
    // A little horizontal bleed so italic overhangs and justified edges are
    // never shaved; vertical clipping is exact to the slot's lines.
    canvas.clipRect(
      Rect.fromLTWH(
        origin.dx - 8,
        origin.dy + slot.top,
        frame.content.width + 16,
        slot.height,
      ),
    );
    if (query != null && query.isNotEmpty) {
      _paintMatches(canvas, laid, query, Offset(dx, dy), visuals.highlight);
    }
    laid.painter.paint(canvas, Offset(dx, dy));
    canvas.restore();
  }
  for (final figure in page.figures) {
    _paintFigure(canvas, layout, figure, frame, visuals, pixelRatio);
  }

  // Underlines and note glyphs ride on top of the text.
  if (style != null && visibleMarks.isNotEmpty) {
    paintMarkOverlays(
      canvas,
      marks: visibleMarks,
      style: style,
      rectsFor: rectsFor,
    );
  }

  paintGutter(canvas, frame.size, gutter, visuals.gutter);

  if (furniture.bookmarked) {
    // A ribbon hanging from the top edge, right of the header.
    final w = 14.0, h = 30.0;
    final x = frame.content.right - w;
    final path = Path()
      ..moveTo(x, 0)
      ..lineTo(x + w, 0)
      ..lineTo(x + w, h)
      ..lineTo(x + w / 2, h - 6)
      ..lineTo(x, h)
      ..close();
    canvas.drawPath(path, Paint()..color = visuals.accent);
  }
}

/// Highlights and the live selection to draw on a page.
class PageMarks {
  const PageMarks({this.highlights = const [], this.selection, this.style});

  static const none = PageMarks();

  /// Every highlight of the book (or at least of this page), any order.
  final List<PaintedMark> highlights;
  final TokenRange? selection;

  /// Null paints no marks at all.
  final MarkStyle? style;

  @override
  bool operator ==(Object other) =>
      other is PageMarks &&
      other.selection == selection &&
      other.style == style &&
      _listEquals(other.highlights, highlights);

  @override
  int get hashCode => Object.hash(selection, style, Object.hashAll(highlights));
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// The visible part of tokens `[start, end)` on [page], as one rect per
/// visual line in page coordinates. Lines of a paragraph that belong to
/// the previous or next page are left out, so a highlight spanning a page
/// break paints exactly its share on each side.
List<Rect> pageRangeRects(
  BookLayout layout,
  BookPage page,
  PageFrame frame,
  int start,
  int end,
) {
  final out = <Rect>[];
  for (final slot in page.slots) {
    if (slot.height <= 0) continue;
    // A slot's token span is half-open at its last line, but a word broken
    // across the page (hyphenated, or a long word the layout had to split)
    // shows its first part here too — so reach one token past the slot and
    // let the line filter below keep only what this slot actually shows.
    final slice = layout.paragraphs[slot.paragraph];
    final a = start > slot.startToken ? start : slot.startToken;
    final reach = math.min(slot.endToken + 1, slice.endToken);
    final b = end < reach ? end : reach;
    if (a >= b) continue;
    final laid = layout.paragraph(slot.paragraph);
    final from = laid.charRangeOf(a).start;
    final to = laid.charRangeOf(b - 1).end;
    if (to <= from) continue;
    final boxes = laid.painter.getBoxesForSelection(
      TextSelection(baseOffset: from, extentOffset: to),
    );
    final top = slot.sourceTop - 0.5;
    final bottom = slot.sourceTop + slot.height + 0.5;
    final shift = Offset(
      frame.content.left + laid.dx,
      frame.content.top + slot.top - slot.sourceTop,
    );
    for (final r in mergeLineBoxes(boxes)) {
      final cy = r.center.dy;
      if (cy < top || cy > bottom) continue;
      out.add(r.shift(shift));
    }
  }
  return out;
}

/// One illustration: its picture once decoded (a faint plate until then —
/// the page repaints when it arrives), dimmed a touch on a dark page, and
/// its caption centred under it.
void _paintFigure(
  Canvas canvas,
  BookLayout layout,
  PageFigure figure,
  PageFrame frame,
  PageVisuals visuals,
  double pixelRatio,
) {
  final origin = frame.content.topLeft;
  final rect = figure.rect.shift(origin);
  final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(2));
  final image = layout.figures.imageFor(
    figure.figure,
    targetWidth: rect.width * pixelRatio,
  );
  if (image == null) {
    canvas.drawRRect(
      rrect,
      Paint()..color = visuals.furniture.withValues(alpha: 0.08),
    );
  } else {
    canvas.save();
    canvas.clipRRect(rrect);
    paintImage(
      canvas: canvas,
      rect: rect,
      image: image,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      colorFilter: figureDimsOn(visuals.paper)
          ? const ColorFilter.mode(kFigureDarkModulate, BlendMode.modulate)
          : null,
    );
    canvas.restore();
  }
  final top = figure.captionTop;
  final caption = top == null ? null : layout.captionPainter(figure.figure);
  if (caption != null && top != null) {
    caption.paint(
      canvas,
      Offset(
        origin.dx + (frame.content.width - caption.width) / 2,
        origin.dy + top,
      ),
    );
  }
}

void _paintMatches(
  Canvas canvas,
  LaidOutParagraph laid,
  String query,
  Offset at,
  Color color,
) {
  final paint = Paint()..color = color;
  for (final r in searchMatchRects(laid, query)) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        r.shift(at).inflate(1.5),
        const Radius.circular(3),
      ),
      paint,
    );
  }
}

/// Rects (in the paragraph's own coordinates) of every match of [query]
/// (already folded with [foldForSearch]) in [laid].
///
/// Matching runs on the paragraph's *source* text — the tokens joined by
/// one separator each, exactly what the search sheet searched — not on the
/// laid-out text, which carries display-only characters: a wrapped verse
/// line's `\n` + indent placeholder (two characters where the source has
/// one space), a first-line indent, soft hyphens. Each match is then mapped
/// back to display offsets, split around indent placeholders, so a phrase
/// that runs over a verse wrap or a hard line break, or through a
/// hyphenated word, lights every one of its glyphs and nothing else.
List<Rect> searchMatchRects(LaidOutParagraph laid, String query) {
  if (query.isEmpty) return const [];
  final display = laid.painter.plainText;
  final map = laid.offsets;
  final text = foldForSearch(map.sourceText(display));
  final out = <Rect>[];
  var from = 0;
  while (true) {
    final i = text.indexOf(query, from);
    if (i < 0) break;
    for (final (a, b) in map.displayRanges(display, i, i + query.length)) {
      for (final box in laid.painter.getBoxesForSelection(
        TextSelection(baseOffset: a, extentOffset: b),
      )) {
        final r = box.toRect();
        if (r.width > 0) out.add(r);
      }
    }
    from = i + query.length;
  }
  return out;
}

/// One page placed on the surface: which page, its furniture, and which
/// edge (if any) is bound into a spread's spine. A null [page] is a blank
/// facing page.
class PlacedPage {
  const PlacedPage({
    required this.page,
    required this.furniture,
    this.gutter = PageGutter.none,
  });

  final BookPage? page;
  final PageFurniture furniture;
  final PageGutter gutter;

  @override
  bool operator ==(Object other) =>
      other is PlacedPage &&
      other.page == page &&
      other.gutter == gutter &&
      other.furniture.header == furniture.header &&
      other.furniture.footerLeft == furniture.footerLeft &&
      other.furniture.footerRight == furniture.footerRight &&
      other.furniture.bookmarked == furniture.bookmarked;

  @override
  int get hashCode => Object.hash(
    page,
    gutter,
    furniture.header,
    furniture.footerLeft,
    furniture.footerRight,
    furniture.bookmarked,
  );
}

/// Paints [pages] side by side, each [frame] wide — one page, or the two
/// facing pages of a spread with a hairline spine between them.
void paintBookPages(
  Canvas canvas, {
  required BookLayout layout,
  required List<PlacedPage> pages,
  required PageFrame frame,
  required PageVisuals visuals,
  String? highlightQuery,
  PageMarks marks = PageMarks.none,
  double pixelRatio = 2,
}) {
  for (var i = 0; i < pages.length; i++) {
    canvas.save();
    canvas.translate(frame.size.width * i, 0);
    canvas.clipRect(Offset.zero & frame.size);
    paintBookPage(
      canvas,
      layout: layout,
      page: pages[i].page,
      frame: frame,
      visuals: visuals,
      furniture: pages[i].furniture,
      highlightQuery: highlightQuery,
      marks: marks,
      gutter: pages[i].gutter,
      pixelRatio: pixelRatio,
    );
    canvas.restore();
  }
  if (pages.length == 2) {
    final x = frame.size.width;
    canvas.drawRect(
      Rect.fromLTWH(x - 0.5, 0, 1, frame.size.height),
      Paint()..color = visuals.gutter,
    );
  }
}

/// Renders [pages] (one page, or a spread) into an image at [pixelRatio],
/// for the curl shader.
ui.Image renderPagesImage({
  required BookLayout layout,
  required List<PlacedPage> pages,
  required PageFrame frame,
  required PageVisuals visuals,
  required double pixelRatio,
  String? highlightQuery,
  PageMarks marks = PageMarks.none,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  paintBookPages(
    canvas,
    layout: layout,
    pages: pages,
    frame: frame,
    visuals: visuals,
    highlightQuery: highlightQuery,
    marks: marks,
    pixelRatio: pixelRatio,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(
    (frame.size.width * pages.length * pixelRatio).ceil(),
    (frame.size.height * pixelRatio).ceil(),
  );
  picture.dispose();
  return image;
}

/// A [CustomPainter] for showing one page, or a spread, live.
class BookPagesPainter extends CustomPainter {
  BookPagesPainter({
    required this.layout,
    required this.pages,
    required this.frame,
    required this.visuals,
    this.highlightQuery,
    this.marks = PageMarks.none,
    this.pixelRatio = 2,
  }) : super(repaint: layout.figures);

  final BookLayout layout;
  final List<PlacedPage> pages;
  final PageFrame frame;
  final PageVisuals visuals;
  final String? highlightQuery;
  final PageMarks marks;

  /// Device pixels per logical pixel: pictures are decoded for it.
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) => paintBookPages(
    canvas,
    layout: layout,
    pages: pages,
    frame: frame,
    visuals: visuals,
    highlightQuery: highlightQuery,
    marks: marks,
    pixelRatio: pixelRatio,
  );

  @override
  bool shouldRepaint(BookPagesPainter old) =>
      old.layout != layout ||
      !_listEquals(old.pages, pages) ||
      old.frame.size != frame.size ||
      old.frame.content != frame.content ||
      old.visuals.paper != visuals.paper ||
      old.visuals.furniture != visuals.furniture ||
      old.visuals.gutter != visuals.gutter ||
      old.highlightQuery != highlightQuery ||
      old.pixelRatio != pixelRatio ||
      old.marks != marks;
}
