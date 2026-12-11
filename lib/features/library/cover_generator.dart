import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format/letter_case.dart';
import '../../core/theme/ka_theme.dart';

/// A stable 32-bit FNV-1a hash of [text]. Unlike [String.hashCode] (which
/// Dart does not promise is stable across platforms, SDK versions or
/// runs), this gives a book the same jacket on every device, forever.
int stableCoverHash(String text) {
  var h = 0x811C9DC5;
  for (final unit in text.trim().toLowerCase().codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  // Final avalanche so neighbouring titles land far apart.
  h ^= h >> 16;
  h = (h * 0x7FEB352D) & 0xFFFFFFFF;
  h ^= h >> 15;
  return h;
}

/// One jacket colourway: a paper colour (with a slightly deeper lower
/// tone), the ink the type is set in, and a spot colour for ornaments.
@immutable
class CoverPalette {
  const CoverPalette(this.paper, this.paperLow, this.ink, this.spot);

  final Color paper;
  final Color paperLow;
  final Color ink;
  final Color spot;
}

/// Hand-picked colourways: printed-jacket colours rather than random hues,
/// so any shelf of generated covers looks curated.
const List<CoverPalette> kCoverPalettes = [
  CoverPalette(Color(0xFF1E2A3A), Color(0xFF151E2B), Color(0xFFF1E6CF), Color(0xFFC9A45C)), // midnight & brass
  CoverPalette(Color(0xFF2F4A3A), Color(0xFF223629), Color(0xFFF3EBD8), Color(0xFFE0B36A)), // forest
  CoverPalette(Color(0xFFC4673F), Color(0xFFAE5733), Color(0xFFFFF4E6), Color(0xFF2B1C14)), // terracotta
  CoverPalette(Color(0xFFE3B24C), Color(0xFFD29B33), Color(0xFF2A2117), Color(0xFF8C2F1E)), // ochre
  CoverPalette(Color(0xFF6E1F25), Color(0xFF56161C), Color(0xFFF6E7D7), Color(0xFFE7A87C)), // oxblood
  CoverPalette(Color(0xFFBCC6AA), Color(0xFFA8B593), Color(0xFF223022), Color(0xFF7A4B2A)), // sage
  CoverPalette(Color(0xFF4A3456), Color(0xFF392845), Color(0xFFF4E3EC), Color(0xFFF0A0A8)), // dusk plum
  CoverPalette(Color(0xFF1F5E63), Color(0xFF174B50), Color(0xFFEAF4EF), Color(0xFFF2B880)), // deep teal
  CoverPalette(Color(0xFFEEE6D7), Color(0xFFE0D5C1), Color(0xFF1F1B16), Color(0xFFC93030)), // bone & red
  CoverPalette(Color(0xFF2C4C8C), Color(0xFF213C72), Color(0xFFF4EFE4), Color(0xFFF5C451)), // ink blue
  CoverPalette(Color(0xFFECC6B8), Color(0xFFDFB2A2), Color(0xFF3A1F1C), Color(0xFF8E3B46)), // blush
  CoverPalette(Color(0xFF2A2A2C), Color(0xFF1E1E20), Color(0xFFF0ECE4), Color(0xFFF07F3C)), // charcoal & tangerine
  CoverPalette(Color(0xFF6B6A3A), Color(0xFF57562E), Color(0xFFF6F0DC), Color(0xFFE9C46A)), // olive
  CoverPalette(Color(0xFFAAC7D7), Color(0xFF94B6C9), Color(0xFF1C2B36), Color(0xFFB5452F)), // sky
];

/// The jacket typographic layouts.
enum CoverLayout { classic, band, sun, frame, stripe, arcs }

/// The palette and layout a title gets. Pure function of the title (and
/// author), so it is the same everywhere the book appears.
(CoverPalette, CoverLayout) coverDesignFor(String title, [String author = '']) {
  final h = stableCoverHash('$title\u0000$author');
  final palette = kCoverPalettes[h % kCoverPalettes.length];
  final layout = CoverLayout.values[(h ~/ 97) % CoverLayout.values.length];
  return (palette, layout);
}

/// A generated cover for books without an embedded image: one of
/// [kCoverPalettes] × [CoverLayout], chosen deterministically from the
/// title, with the title set in the display face and fitted to the box
/// (shrunk and wrapped, never cut mid-word) at any size from a thumbnail
/// to the detail hero.
///
/// It paints the artwork only; [BookCoverFrame] adds the spine, page edge
/// and shadow so real cover images get the same finish.
class GeneratedCover extends StatelessWidget {
  const GeneratedCover({
    super.key,
    required this.title,
    required this.author,
    this.seed = 0,
    this.format = '',
  });

  final String title;
  final String author;

  /// Legacy per-row seed. Not used for the design: it defaulted to 0 for
  /// many rows and was derived from the platform-dependent
  /// [String.hashCode], which is why every cover once came out the same.
  final int seed;
  final String format;

  @override
  Widget build(BuildContext context) {
    final (palette, layout) = coverDesignFor(title, author);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _CoverPainter(
          title: title.trim(),
          author: author.trim(),
          palette: palette,
          layout: layout,
          // A Turkish name gets Turkish capitals even in the English app.
          languageCode: looksTurkish(author)
              ? 'tr'
              : Localizations.maybeLocaleOf(context)?.languageCode,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter({
    required this.title,
    required this.author,
    required this.palette,
    required this.layout,
    this.languageCode,
  });

  final String title;
  final String author;
  final CoverPalette palette;
  final CoverLayout layout;
  final String? languageCode;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.paper, palette.paperLow],
        ).createShader(rect),
    );

    // Leave the spine strip (drawn by the frame) out of the type area.
    final spine = w * 0.06;
    final pad = w * 0.11;
    final left = spine + pad * 0.85;
    final right = w - pad;
    final showText = w >= 44;
    final line = math.max(0.6, w * 0.006);
    final spot = Paint()..color = palette.spot;
    final inkLine = Paint()
      ..color = palette.ink.withValues(alpha: 0.55)
      ..strokeWidth = line;

    switch (layout) {
      case CoverLayout.classic:
        // Rules framing a centred title, author at the foot.
        final top = h * 0.12, bottom = h * 0.80;
        canvas.drawLine(Offset(left, top), Offset(right, top), inkLine);
        canvas.drawLine(
          Offset(left, top + line * 3),
          Offset(right, top + line * 3),
          inkLine,
        );
        canvas.drawLine(Offset(left, bottom), Offset(right, bottom), inkLine);
        canvas.drawCircle(
          Offset((left + right) / 2, bottom),
          w * 0.018 + 1,
          spot,
        );
        if (showText) {
          _title(canvas, Rect.fromLTRB(left, top + h * 0.06, right, bottom - h * 0.05),
              palette.ink, align: TextAlign.center, vAlign: 0.5);
          _author(canvas, Rect.fromLTRB(left, bottom + h * 0.035, right, h - h * 0.05),
              palette.ink, align: TextAlign.center);
        }
      case CoverLayout.band:
        // A spot-colour band carrying the title.
        final bandTop = h * 0.40, bandBottom = h * 0.74;
        canvas.drawRect(Rect.fromLTRB(spine, bandTop, w, bandBottom), spot);
        canvas.drawRect(
          Rect.fromLTRB(spine, bandBottom + h * 0.018, w, bandBottom + h * 0.018 + line * 2),
          spot,
        );
        if (showText) {
          _author(canvas, Rect.fromLTRB(left, h * 0.1, right, bandTop - h * 0.04),
              palette.ink, align: TextAlign.left, vAlign: 0);
          _title(canvas,
              Rect.fromLTRB(left, bandTop + h * 0.035, right, bandBottom - h * 0.035),
              palette.paper, align: TextAlign.left, vAlign: 0.5);
        }
      case CoverLayout.sun:
        // A large disc rising off the top edge; title set low and flush left.
        final r = w * 0.52;
        canvas.drawCircle(Offset(w * 0.78, h * 0.12), r, spot);
        canvas.drawCircle(
          Offset(w * 0.78, h * 0.12),
          r * 0.62,
          Paint()..color = palette.paper.withValues(alpha: 0.18),
        );
        if (showText) {
          _title(canvas, Rect.fromLTRB(left, h * 0.46, right, h * 0.84),
              palette.ink, align: TextAlign.left, vAlign: 1);
          _author(canvas, Rect.fromLTRB(left, h * 0.865, right, h * 0.95),
              palette.ink, align: TextAlign.left);
        }
      case CoverLayout.frame:
        // An inset keyline frame with a small diamond ornament.
        final inset = w * 0.075;
        final frame = Rect.fromLTRB(spine + inset, inset, w - inset, h - inset);
        canvas.drawRect(
          frame,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = line * 1.4
            ..color = palette.spot,
        );
        final d = w * 0.035 + 1.5;
        final c = Offset(frame.center.dx, h * 0.25);
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - d)
            ..lineTo(c.dx + d, c.dy)
            ..lineTo(c.dx, c.dy + d)
            ..lineTo(c.dx - d, c.dy)
            ..close(),
          spot,
        );
        if (showText) {
          final l = frame.left + w * 0.07, r = frame.right - w * 0.07;
          _title(canvas, Rect.fromLTRB(l, h * 0.32, r, h * 0.76),
              palette.ink, align: TextAlign.center, vAlign: 0.4);
          _author(canvas, Rect.fromLTRB(l, h * 0.79, r, frame.bottom - h * 0.03),
              palette.ink, align: TextAlign.center);
        }
      case CoverLayout.stripe:
        // A bold vertical stripe beside the spine; title hangs from the top.
        final sx = spine + w * 0.07;
        canvas.drawRect(Rect.fromLTRB(sx, 0, sx + w * 0.07, h), spot);
        final tl = sx + w * 0.07 + w * 0.08;
        if (showText) {
          _title(canvas, Rect.fromLTRB(tl, h * 0.1, right, h * 0.74),
              palette.ink, align: TextAlign.left, vAlign: 0);
          _author(canvas, Rect.fromLTRB(tl, h * 0.84, right, h * 0.94),
              palette.ink, align: TextAlign.left);
        }
      case CoverLayout.arcs:
        // Concentric arcs from the lower corner; title up top.
        final centre = Offset(w * 1.02, h * 1.02);
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.035
          ..color = palette.spot;
        for (var i = 0; i < 4; i++) {
          stroke.color = palette.spot.withValues(alpha: 1 - i * 0.2);
          canvas.drawCircle(centre, w * (0.22 + i * 0.14), stroke);
        }
        if (showText) {
          _title(canvas, Rect.fromLTRB(left, h * 0.1, right, h * 0.56),
              palette.ink, align: TextAlign.left, vAlign: 0);
          _author(canvas, Rect.fromLTRB(left, h * 0.585, right * 0.8, h * 0.66),
              palette.ink, align: TextAlign.left);
        }
    }
  }

  /// Sets the title as large as fits [box]: wraps between words, and
  /// shrinks until every word fits a line and every line fits the box.
  void _title(
    Canvas canvas,
    Rect box,
    Color color, {
    required TextAlign align,
    double vAlign = 0.5,
  }) {
    if (title.isEmpty || box.width <= 4 || box.height <= 4) return;
    final maxSize = math.min(box.width * 0.26, box.height * 0.5);
    // Low floor: a single very long word must shrink rather than break.
    const minSize = 3.0;
    TextStyle style(double s) => TextStyle(
      fontFamily: kDisplayFamily,
      fontSize: s,
      fontWeight: FontWeight.w600,
      height: 1.08,
      letterSpacing: -s * 0.01,
      color: color,
    );
    final words = title.split(RegExp(r'\s+'));

    bool fits(double s) {
      for (final word in words) {
        if (_measure(word, style(s)).width > box.width) return false;
      }
      final tp = _painter(title, style(s), align)..layout(maxWidth: box.width);
      return tp.height <= box.height;
    }

    double size;
    if (fits(maxSize)) {
      size = maxSize;
    } else if (!fits(minSize)) {
      size = minSize;
    } else {
      var lo = minSize, hi = maxSize;
      for (var i = 0; i < 14; i++) {
        final mid = (lo + hi) / 2;
        if (fits(mid)) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
      size = lo;
    }
    final s = style(size);
    final lineH = size * 1.08;
    var tp = _painter(title, s, align)..layout(maxWidth: box.width);
    if (tp.height > box.height + 0.5) {
      // Only at absurdly small boxes: keep whole lines that fit.
      final lines = math.max(1, (box.height / lineH).floor());
      tp = _painter(title, s, align, maxLines: lines)
        ..layout(maxWidth: box.width);
    }
    final dx = switch (align) {
      TextAlign.center => box.left + (box.width - tp.width) / 2,
      _ => box.left,
    };
    final dy = box.top + (box.height - tp.height) * vAlign;
    tp.paint(canvas, Offset(dx, math.max(box.top, dy)));
  }

  /// The author in small spaced capitals, on one line, shrinking to fit.
  void _author(
    Canvas canvas,
    Rect box,
    Color color, {
    required TextAlign align,
    double vAlign = 0.5,
  }) {
    if (author.isEmpty || box.width <= 4 || box.height <= 3) return;
    final text = upperCaseFor(author, languageCode);
    var size = math.min(box.width * 0.075, box.height * 0.8);
    final minSize = math.max(3.5, box.width * 0.04);
    TextStyle style(double s) => TextStyle(
      fontFamily: kUiFamily,
      fontSize: s,
      fontWeight: FontWeight.w700,
      letterSpacing: s * 0.14,
      height: 1.1,
      color: color.withValues(alpha: 0.82),
    );
    while (size > minSize && _measure(text, style(size)).width > box.width) {
      size *= 0.92;
    }
    final tp = _painter(text, style(math.max(size, minSize)), align, maxLines: 1)
      ..layout(maxWidth: box.width);
    final dx = align == TextAlign.center
        ? box.left + (box.width - tp.width) / 2
        : box.left;
    final dy = box.top + (box.height - tp.height) * vAlign;
    tp.paint(canvas, Offset(dx, dy));
  }

  Size _measure(String text, TextStyle style) {
    final tp = _painter(text, style, TextAlign.left)..layout();
    return tp.size;
  }

  TextPainter _painter(
    String text,
    TextStyle style,
    TextAlign align, {
    int? maxLines,
  }) => TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: align,
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  );

  @override
  bool shouldRepaint(_CoverPainter old) =>
      old.title != title ||
      old.author != author ||
      old.palette != palette ||
      old.layout != layout ||
      old.languageCode != languageCode;
}
