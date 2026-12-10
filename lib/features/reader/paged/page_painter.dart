import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../book_search.dart';
import 'book_layout.dart';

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
  });

  final Color paper;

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

/// Paints one complete page — paper, header, text, folio, ribbon — so the
/// very same pixels can be shown live or rendered into the curl's textures.
void paintBookPage(
  Canvas canvas, {
  required BookLayout layout,
  required BookPage page,
  required PageFrame frame,
  required PageVisuals visuals,
  required PageFurniture furniture,
  String? highlightQuery,
}) {
  final full = Offset.zero & frame.size;
  canvas.drawRect(full, Paint()..color = visuals.paper);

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

  // Text block: each slot draws a strip of its paragraph's own layout.
  final origin = frame.content.topLeft;
  final query = highlightQuery == null
      ? null
      : foldForSearch(highlightQuery.trim());
  for (final slot in page.slots) {
    if (slot.height <= 0) continue;
    final laid = layout.paragraph(slot.paragraph);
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
      _paintMatches(
        canvas,
        laid,
        query,
        Offset(origin.dx, dy),
        visuals.highlight,
      );
    }
    laid.painter.paint(canvas, Offset(origin.dx, dy));
    canvas.restore();
  }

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

void _paintMatches(
  Canvas canvas,
  LaidOutParagraph laid,
  String query,
  Offset at,
  Color color,
) {
  final text = foldForSearch(laid.painter.plainText);
  final paint = Paint()..color = color;
  var from = 0;
  while (true) {
    final i = text.indexOf(query, from);
    if (i < 0) break;
    final boxes = laid.painter.getBoxesForSelection(
      TextSelection(baseOffset: i, extentOffset: i + query.length),
    );
    for (final b in boxes) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          b.toRect().shift(at).inflate(1.5),
          const Radius.circular(3),
        ),
        paint,
      );
    }
    from = i + query.length;
  }
}

/// Renders a page into an image at [pixelRatio], for the curl shader.
ui.Image renderPageImage({
  required BookLayout layout,
  required BookPage page,
  required PageFrame frame,
  required PageVisuals visuals,
  required PageFurniture furniture,
  required double pixelRatio,
  String? highlightQuery,
}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  paintBookPage(
    canvas,
    layout: layout,
    page: page,
    frame: frame,
    visuals: visuals,
    furniture: furniture,
    highlightQuery: highlightQuery,
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(
    (frame.size.width * pixelRatio).ceil(),
    (frame.size.height * pixelRatio).ceil(),
  );
  picture.dispose();
  return image;
}

/// A [CustomPainter] for showing a page live.
class BookPagePainter extends CustomPainter {
  BookPagePainter({
    required this.layout,
    required this.page,
    required this.frame,
    required this.visuals,
    required this.furniture,
    this.highlightQuery,
  });

  final BookLayout layout;
  final BookPage page;
  final PageFrame frame;
  final PageVisuals visuals;
  final PageFurniture furniture;
  final String? highlightQuery;

  @override
  void paint(Canvas canvas, Size size) => paintBookPage(
    canvas,
    layout: layout,
    page: page,
    frame: frame,
    visuals: visuals,
    furniture: furniture,
    highlightQuery: highlightQuery,
  );

  @override
  bool shouldRepaint(BookPagePainter old) =>
      old.layout != layout ||
      old.page != page ||
      old.frame.size != frame.size ||
      old.frame.content != frame.content ||
      old.visuals.paper != visuals.paper ||
      old.visuals.furniture != visuals.furniture ||
      old.furniture.header != furniture.header ||
      old.furniture.footerLeft != furniture.footerLeft ||
      old.furniture.footerRight != furniture.footerRight ||
      old.furniture.bookmarked != furniture.bookmarked ||
      old.highlightQuery != highlightQuery;
}
