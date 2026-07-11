import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Hand-painted stat visuals in the app's gauge language (see the reader's
/// speedometer): thin strokes, rounded caps, hairline scaffolding, a single
/// accent, ink-token text. All painters compare the scalar fields they use
/// in shouldRepaint.

/// Circular daily-goal ring: hairline track, accent progress from 12
/// o'clock. Past 100% a brighter lap runs over the first.
class GoalRingPainter extends CustomPainter {
  GoalRingPainter({
    required this.progress,
    required this.track,
    required this.accent,
    this.strokeWidth = 8,
  });

  /// 0..∞ — values past 1 draw a second, full-opacity lap.
  final double progress;
  final Color track;
  final Color accent;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const start = -math.pi / 2;

    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = track,
    );

    if (progress <= 0) return;
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = progress >= 1 ? accent : accent.withValues(alpha: 0.9);
    canvas.drawArc(
      rect,
      start,
      math.pi * 2 * progress.clamp(0.0, 1.0),
      false,
      base,
    );

    // Overtime lap: a thinner bright pass so beating the goal reads as a
    // win, not a stuck-full ring.
    if (progress > 1) {
      canvas.drawArc(
        rect,
        start,
        math.pi * 2 * math.min(progress - 1, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.45
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant GoalRingPainter old) =>
      old.progress != progress ||
      old.track != track ||
      old.accent != accent ||
      old.strokeWidth != strokeWidth;
}

/// Daily minutes for the last N days: thin bars with rounded data-ends
/// anchored to a hairline baseline, a dashed goal line, and weekday
/// letters beneath. Today is full accent; other days recede.
class BarChartPainter extends CustomPainter {
  BarChartPainter({
    required this.daySeconds,
    required this.dayLabels,
    required this.goalSeconds,
    required this.accent,
    required this.hairline,
    required this.labelStyle,
  }) : assert(daySeconds.length == dayLabels.length);

  /// Oldest → newest; the last entry is today.
  final List<int> daySeconds;
  final List<String> dayLabels;
  final int goalSeconds;
  final Color accent;
  final Color hairline;
  final TextStyle labelStyle;

  static const _labelBand = 18.0;
  static const _gap = 6.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (daySeconds.isEmpty) return;
    final plotHeight = size.height - _labelBand;
    final baseline = plotHeight;

    final maxSeconds = math.max(
      daySeconds.reduce(math.max),
      (goalSeconds * 1.15).round(),
    );
    if (maxSeconds <= 0) return;

    final slot = size.width / daySeconds.length;
    final barWidth = math.min(slot - _gap, 22.0);

    // Baseline first, so bars sit on it.
    final hairPaint = Paint()
      ..color = hairline
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, baseline),
      Offset(size.width, baseline),
      hairPaint,
    );

    for (var i = 0; i < daySeconds.length; i++) {
      final cx = slot * i + slot / 2;
      final isToday = i == daySeconds.length - 1;

      final frac = daySeconds[i] / maxSeconds;
      final h = math.max(frac * (plotHeight - 8), daySeconds[i] > 0 ? 3.0 : 0);
      if (h > 0) {
        final r = Rect.fromLTRB(
          cx - barWidth / 2,
          baseline - h,
          cx + barWidth / 2,
          baseline,
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            r,
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()
            ..color = isToday ? accent : accent.withValues(alpha: 0.38),
        );
      } else {
        // An empty day still gets a quiet tick so the axis stays legible.
        canvas.drawCircle(
          Offset(cx, baseline - 2.5),
          1.4,
          Paint()..color = hairline,
        );
      }

      final tp = TextPainter(
        text: TextSpan(text: dayLabels[i], style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(cx - tp.width / 2, baseline + (_labelBand - tp.height) / 2 + 1),
      );
    }

    // Dashed goal line over the bars.
    if (goalSeconds > 0) {
      final y = baseline - (goalSeconds / maxSeconds) * (plotHeight - 8);
      final dash = Paint()
        ..color = accent.withValues(alpha: 0.65)
        ..strokeWidth = 1.2;
      const dashW = 5.0, dashGap = 4.0;
      var x = 0.0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + dashW, size.width), y),
          dash,
        );
        x += dashW + dashGap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant BarChartPainter old) =>
      !listEquals(old.daySeconds, daySeconds) ||
      !listEquals(old.dayLabels, dayLabels) ||
      old.goalSeconds != goalSeconds ||
      old.accent != accent ||
      old.hairline != hairline;

  static bool listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Calendar heatmap (columns = weeks, rows = weekdays): a sequential
/// single-hue ramp — accent alpha steps by fraction of the daily goal.
class HeatmapPainter extends CustomPainter {
  HeatmapPainter({
    required this.weeks,
    required this.goalSeconds,
    required this.accent,
    required this.empty,
  });

  /// weeks[w][d] = seconds read; d runs Monday(0)..Sunday(6). A negative
  /// value marks a cell outside the covered range (painted invisible).
  final List<List<int>> weeks;
  final int goalSeconds;
  final Color accent;
  final Color empty;

  static const _gap = 3.0;

  Color _cellColor(int seconds) {
    if (seconds <= 0) return empty;
    final goal = math.max(goalSeconds, 60);
    final f = seconds / goal;
    if (f < 0.34) return accent.withValues(alpha: 0.25);
    if (f < 0.67) return accent.withValues(alpha: 0.48);
    if (f < 1.0) return accent.withValues(alpha: 0.72);
    return accent;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (weeks.isEmpty) return;
    final cols = weeks.length;
    final cell = math.min(
      (size.width - _gap * (cols - 1)) / cols,
      (size.height - _gap * 6) / 7,
    );
    // Right-align so the newest week hugs the trailing edge.
    final left = size.width - (cols * cell + (cols - 1) * _gap);

    for (var w = 0; w < cols; w++) {
      for (var d = 0; d < 7; d++) {
        final seconds = weeks[w][d];
        if (seconds < 0) continue;
        final rect = Rect.fromLTWH(
          left + w * (cell + _gap),
          d * (cell + _gap),
          cell,
          cell,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(3)),
          Paint()..color = _cellColor(seconds),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant HeatmapPainter old) =>
      old.weeks != weeks ||
      old.goalSeconds != goalSeconds ||
      old.accent != accent ||
      old.empty != empty;
}

/// A small flame glyph, drawn (not an icon font) so it can be tinted and
/// hollowed. Lit = accent fill with a bright inner tongue; unlit = a
/// hairline outline.
class StreakFlamePainter extends CustomPainter {
  StreakFlamePainter({required this.color, required this.lit});

  final Color color;
  final bool lit;

  Path _flame(Size s) {
    final w = s.width, h = s.height;
    return Path()
      ..moveTo(w * 0.5, 0)
      // Right side: swells out, tucks into the base.
      ..cubicTo(w * 0.62, h * 0.28, w * 0.98, h * 0.38, w * 0.86, h * 0.72)
      ..cubicTo(w * 0.80, h * 0.92, w * 0.62, h, w * 0.5, h)
      // Left side mirrors, with a kink for the lick of flame.
      ..cubicTo(w * 0.30, h, w * 0.14, h * 0.86, w * 0.16, h * 0.62)
      ..cubicTo(w * 0.18, h * 0.46, w * 0.34, h * 0.42, w * 0.34, h * 0.24)
      ..cubicTo(w * 0.40, h * 0.16, w * 0.46, h * 0.08, w * 0.5, 0)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final flame = _flame(size);
    if (!lit) {
      canvas.drawPath(
        flame,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
      return;
    }
    canvas.drawPath(flame, Paint()..color = color);
    // Inner tongue.
    final w = size.width, h = size.height;
    final tongue = Path()
      ..moveTo(w * 0.5, h * 0.55)
      ..cubicTo(w * 0.62, h * 0.68, w * 0.66, h * 0.78, w * 0.58, h * 0.9)
      ..cubicTo(w * 0.54, h * 0.96, w * 0.44, h * 0.96, w * 0.4, h * 0.9)
      ..cubicTo(w * 0.33, h * 0.79, w * 0.4, h * 0.66, w * 0.5, h * 0.55)
      ..close();
    canvas.drawPath(
      tongue,
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant StreakFlamePainter old) =>
      old.color != color || old.lit != lit;
}
