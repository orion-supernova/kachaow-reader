import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../ingestion/enrichment/orp_calculator.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';

/// Renders a single RSVP word with its ORP pivot letter locked to a fixed
/// vertical axis, so the eye never has to move between words. Bionic
/// bolding and source italics are honored. Optional crosshair ticks mark
/// the axis.
///
/// The word is laid out once with a three-part [TextSpan] (pre-pivot,
/// pivot, post-pivot); the pivot's horizontal center is measured with
/// [TextPainter.getBoxesForSelection] and the whole word is translated so
/// that center sits on the axis.
class OrpWordPainter extends CustomPainter {
  OrpWordPainter({
    required this.token,
    required this.settings,
    required this.ka,
    required this.axisFraction,
  });

  final Token? token;
  final AppSettings settings;
  final KaTheme ka;
  final double axisFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final axisX = size.width * axisFraction;
    final centerY = size.height / 2;

    if (settings.crosshairs) {
      _paintCrosshairs(canvas, size, axisX, centerY);
    }

    final t = token;
    if (t == null || t.text.isEmpty) return;

    final painter = _buildPainter(t);
    painter.layout();

    // Horizontal offset so the pivot letter's center lands on the axis.
    double pivotCenter;
    if (settings.orpEnabled) {
      final orp = orpIndexFor(t.text, offsetPct: settings.orpOffsetPct);
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: orp, extentOffset: orp + 1),
      );
      pivotCenter = boxes.isNotEmpty
          ? (boxes.first.left + boxes.first.right) / 2
          : painter.width / 2;
    } else {
      pivotCenter = painter.width / 2;
    }

    final dx = axisX - pivotCenter;
    final dy = centerY - painter.height / 2;
    painter.paint(canvas, Offset(dx, dy));
  }

  void _paintCrosshairs(
    Canvas canvas,
    Size size,
    double axisX,
    double centerY,
  ) {
    final gap = settings.readingFontSize * 1.15;
    const tick = 9.0;
    // The reticle: two hairline rails above and below the word that fade
    // out toward their ends, so the eye has a calm frame and the ticks a
    // line to stand on.
    final reach = (size.width * 0.42).clamp(80.0, 340.0);
    for (final y in [centerY - gap, centerY + gap]) {
      final rail = Paint()
        ..strokeWidth = 1
        ..shader = LinearGradient(
          colors: [
            ka.readerInk.withValues(alpha: 0),
            ka.readerInk.withValues(alpha: 0.14),
            ka.readerInk.withValues(alpha: 0.14),
            ka.readerInk.withValues(alpha: 0),
          ],
          stops: const [0, 0.3, 0.7, 1],
        ).createShader(Rect.fromLTRB(axisX - reach, y, axisX + reach, y + 1));
      canvas.drawLine(Offset(axisX - reach, y), Offset(axisX + reach, y), rail);
    }
    final paint = Paint()
      ..color = ka.accent.withValues(alpha: 0.8)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    // Ticks drop from each rail toward the pivot letter.
    canvas.drawLine(
      Offset(axisX, centerY - gap),
      Offset(axisX, centerY - gap + tick),
      paint,
    );
    canvas.drawLine(
      Offset(axisX, centerY + gap - tick),
      Offset(axisX, centerY + gap),
      paint,
    );
  }

  /// Bionic split recomputed live so the strength slider applies without
  /// re-ingesting (the baked [Token.bionicBoldEnd] only holds the default).
  int _liveBoldEnd(Token t) => bionicBoldEndFor(
    t.text,
    intensity: settings.bionicIntensity,
    isFrequent: t.isFrequent,
  );

  TextPainter _buildPainter(Token t) {
    final text = t.text;
    final size = settings.readingFontSize;
    final baseColor = ka.readerInk;
    final fontStyle = t.isItalic ? FontStyle.italic : FontStyle.normal;
    final boldEnd = _liveBoldEnd(t);

    TextStyle styleAt(int index) {
      final bold = settings.bionicEnabled && index < boldEnd;
      return readingTextStyle(
        settings.readingFont,
        size: size,
        color: baseColor,
        weight: (bold || t.isBold) ? FontWeight.w700 : FontWeight.w400,
        style: fontStyle,
        height: 1.0,
      );
    }

    if (!settings.orpEnabled) {
      // Still honor bionic split even without the pivot highlight.
      return TextPainter(
        text: _spanWithBionic(t, styleAt),
        textDirection: TextDirection.ltr,
      );
    }

    final orp = orpIndexFor(
      text,
      offsetPct: settings.orpOffsetPct,
    ).clamp(0, text.length - 1);

    // Build spans char-by-char so bionic bolding and the pivot color
    // compose. Grouping identical adjacent styles keeps the span list tiny.
    final spans = <TextSpan>[];
    final buffer = StringBuffer();
    TextStyle? runStyle;

    void flush() {
      if (buffer.isNotEmpty && runStyle != null) {
        spans.add(TextSpan(text: buffer.toString(), style: runStyle));
        buffer.clear();
      }
    }

    for (var i = 0; i < text.length; i++) {
      final isPivot = i == orp;
      final style = isPivot
          ? styleAt(i).copyWith(color: ka.accent, fontWeight: FontWeight.w700)
          : styleAt(i);
      if (runStyle == null || style != runStyle) {
        flush();
        runStyle = style;
      }
      buffer.write(text[i]);
    }
    flush();

    return TextPainter(
      text: TextSpan(children: spans),
      textDirection: TextDirection.ltr,
    );
  }

  TextSpan _spanWithBionic(Token t, TextStyle Function(int) styleAt) {
    final boldEnd = _liveBoldEnd(t);
    if (!settings.bionicEnabled || boldEnd <= 0) {
      return TextSpan(text: t.text, style: styleAt(0));
    }
    final split = boldEnd.clamp(0, t.text.length);
    return TextSpan(
      children: [
        TextSpan(text: t.text.substring(0, split), style: styleAt(0)),
        TextSpan(
          text: t.text.substring(split),
          style: styleAt(split.clamp(0, t.text.length - 1)),
        ),
      ],
    );
  }

  @override
  bool shouldRepaint(covariant OrpWordPainter old) =>
      old.token?.text != token?.text ||
      old.settings != settings ||
      old.ka.id != ka.id ||
      old.axisFraction != axisFraction;
}
