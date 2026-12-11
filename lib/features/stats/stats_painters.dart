import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';

/// Hand-painted stat visuals in the app's gauge language (see the reader's
/// speedometer): rounded strokes, quiet scaffolding, a single accent,
/// ink-token text. All painters compare the scalar fields they use in
/// shouldRepaint.

/// Circular daily-goal ring: a soft track, and accent progress from 12
/// o'clock that deepens along its sweep and ends in a small bright cap.
/// Past 100% a lighter lap runs over the first.
class GoalRingPainter extends CustomPainter {
  GoalRingPainter({
    required this.progress,
    required this.track,
    required this.accent,
    this.strokeWidth = 8,
  });

  /// 0..∞ — values past 1 draw a second, lighter lap.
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
    final sweep = math.pi * 2 * progress.clamp(0.0, 1.0);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    // A gentle tonal sweep (lighter at the start, full accent at the head)
    // reads as motion; thin badge rings stay a flat colour.
    if (strokeWidth >= 6 && sweep > 0.2) {
      arc.shader = SweepGradient(
        startAngle: 0,
        endAngle: sweep,
        colors: [Color.lerp(accent, Colors.white, 0.28)!, accent],
        transform: const GradientRotation(start),
      ).createShader(rect);
    } else {
      arc.color = accent;
    }
    canvas.drawArc(rect, start, sweep, false, arc);

    // The head: a small light cap that marks where today stands.
    if (strokeWidth >= 6 && progress < 1) {
      final a = start + sweep;
      final head = center + Offset(math.cos(a), math.sin(a)) * radius;
      canvas.drawCircle(
        head,
        strokeWidth * 0.22,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }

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
          ..strokeWidth = strokeWidth * 0.4
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.6),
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

/// Daily minutes for the last N days: rounded bars on a quiet baseline, a
/// dashed goal line with a small label, and weekday letters beneath.
/// Today is full accent; other days recede; days that met the goal sit a
/// step brighter than the rest. With [ghost], nothing has been read yet and
/// the chart draws a faint placeholder silhouette instead of data.
class BarChartPainter extends CustomPainter {
  BarChartPainter({
    required this.daySeconds,
    required this.dayLabels,
    required this.goalSeconds,
    required this.accent,
    required this.hairline,
    required this.labelStyle,
    this.todayLabelStyle,
    this.goalLabel,
    this.ghost = false,
    this.neutral,
  }) : assert(daySeconds.length == dayLabels.length);

  /// Oldest → newest; the last entry is today.
  final List<int> daySeconds;
  final List<String> dayLabels;
  final int goalSeconds;
  final Color accent;
  final Color hairline;
  final TextStyle labelStyle;

  /// Style for today's weekday letter; defaults to [labelStyle].
  final TextStyle? todayLabelStyle;

  /// A short word drawn at the goal line's end ("goal").
  final String? goalLabel;
  final bool ghost;

  /// Fill for days short of the goal; defaults to [hairline].
  final Color? neutral;

  static const _labelBand = 22.0;
  static const _top = 14.0;

  /// Placeholder heights for [ghost] mode.
  static const _ghostShape = [
    .30,
    .45,
    .25,
    .60,
    .40,
    .70,
    .35,
    .50,
    .80,
    .45,
    .65,
    .55,
    .90,
    .60,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (daySeconds.isEmpty) return;
    final plotHeight = size.height - _labelBand;
    final baseline = plotHeight;
    final usable = plotHeight - _top;

    final maxSeconds = math.max(
      daySeconds.reduce(math.max),
      (goalSeconds * 1.2).round(),
    );

    final n = daySeconds.length;
    final slot = size.width / n;
    final barWidth = math.min(slot * 0.56, 18.0);

    canvas.drawLine(
      Offset(0, baseline + 0.5),
      Offset(size.width, baseline + 0.5),
      Paint()
        ..color = hairline
        ..strokeWidth = 1,
    );

    for (var i = 0; i < n; i++) {
      final cx = slot * i + slot / 2;
      final isToday = i == n - 1;
      final seconds = daySeconds[i];

      double h;
      Color color;
      if (ghost) {
        h = _ghostShape[i % _ghostShape.length] * usable * 0.5;
        color = hairline.withValues(alpha: 0.6);
      } else {
        h = maxSeconds <= 0 ? 0 : seconds / maxSeconds * usable;
        if (seconds > 0) h = math.max(h, barWidth * 0.6);
        final met = goalSeconds > 0 && seconds >= goalSeconds;
        // Red means "goal met" (and today); other days stay neutral, so
        // the chart reads at a glance without turning into a red wall.
        color = isToday
            ? accent
            : met
            ? accent.withValues(alpha: 0.55)
            : neutral ?? hairline;
      }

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
            topLeft: Radius.circular(barWidth / 2),
            topRight: Radius.circular(barWidth / 2),
            bottomLeft: const Radius.circular(2),
            bottomRight: const Radius.circular(2),
          ),
          Paint()..color = color,
        );
      } else {
        // An empty day keeps a quiet dot so the axis stays legible.
        canvas.drawCircle(
          Offset(cx, baseline - 3),
          1.6,
          Paint()..color = hairline,
        );
      }

      final style = isToday && !ghost
          ? (todayLabelStyle ?? labelStyle)
          : labelStyle;
      final tp = TextPainter(
        text: TextSpan(text: dayLabels[i], style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(cx - tp.width / 2, baseline + (_labelBand - tp.height) / 2 + 2),
      );
      tp.dispose();
    }

    // Dashed goal line across the bars, its label a small accent tab
    // sitting on the line at the leading end — drawn over the bars, so it
    // stays legible whatever is underneath (it used to tuck under today's
    // bar at the far end).
    if (goalSeconds > 0 && maxSeconds > 0 && !ghost) {
      final y = baseline - (goalSeconds / maxSeconds) * usable;
      final dash = Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..strokeWidth = 1.2
        ..strokeCap = StrokeCap.round;
      const dashW = 4.0, dashGap = 4.0;
      var x = 0.0;
      while (x < size.width) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + dashW, size.width), y),
          dash,
        );
        x += dashW + dashGap;
      }
      if (goalLabel != null) {
        final label = TextPainter(
          text: TextSpan(
            text: goalLabel,
            style: labelStyle.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: (labelStyle.fontSize ?? 12) * 0.9,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        const padX = 5.0, padY = 1.5;
        final tab = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            0,
            y - label.height - padY * 2 - 2,
            label.width + padX * 2,
            label.height + padY * 2,
          ),
          const Radius.circular(5),
        );
        canvas.drawRRect(tab, Paint()..color = KaTheme.accentFillFor(accent));
        label.paint(canvas, Offset(padX, tab.top + padY));
        label.dispose();
      }
    }
  }

  @override
  bool shouldRepaint(covariant BarChartPainter old) =>
      !listEquals(old.daySeconds, daySeconds) ||
      !listEquals(old.dayLabels, dayLabels) ||
      old.goalSeconds != goalSeconds ||
      old.accent != accent ||
      old.hairline != hairline ||
      old.labelStyle != labelStyle ||
      old.todayLabelStyle != todayLabelStyle ||
      old.goalLabel != goalLabel ||
      old.ghost != ghost ||
      old.neutral != neutral;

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
          RRect.fromRectAndRadius(rect, Radius.circular(cell * 0.28)),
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
