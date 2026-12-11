import 'dart:math' as math;

import 'package:flutter/material.dart';


/// Hand-painted stat visuals in the app's gauge language (see the reader's
/// speedometer): rounded strokes, quiet scaffolding, a single accent,
/// ink-token text. All painters compare the scalar fields they use in
/// shouldRepaint.

/// Circular daily-goal ring: a soft track, and accent progress from 12
/// o'clock that deepens along its sweep and ends in a small bright cap.
/// Past 100% a lighter lap runs over the first.
///
/// With [ink] it is drawn in the Ink & Light manner instead: a hairline
/// circle, the progress as an ink stroke ending in the accent pivot dot,
/// and past 100% a second, finer ink lap.
class GoalRingPainter extends CustomPainter {
  GoalRingPainter({
    required this.progress,
    required this.track,
    required this.accent,
    this.strokeWidth = 8,
    this.ink,
  });

  /// Draw as an ink line ending in the dot (see the class note).
  final Color? ink;

  /// 0..∞ — values past 1 draw a second, lighter lap.
  final double progress;
  final Color track;
  final Color accent;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (ink case final ink?) return _paintInk(canvas, size, ink);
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

  void _paintInk(Canvas canvas, Size size, Color ink) {
    final dot = strokeWidth * 1.6;
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - dot * 2) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    const start = -math.pi / 2;
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = track,
    );
    final sweep = math.pi * 2 * progress.clamp(0.0, 1.0);
    if (sweep > 0) {
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..color = ink,
      );
    }
    if (progress > 1) {
      canvas.drawArc(
        rect.deflate(strokeWidth * 2.2),
        start,
        math.pi * 2 * math.min(progress - 1, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 0.5
          ..color = ink.withValues(alpha: 0.7),
      );
    }
    // The pivot dot: where today stands (at the top before anything).
    final a = start + sweep;
    canvas.drawCircle(
      center + Offset(math.cos(a), math.sin(a)) * radius,
      dot,
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(covariant GoalRingPainter old) =>
      old.ink != ink ||
      old.progress != progress ||
      old.track != track ||
      old.accent != accent ||
      old.strokeWidth != strokeWidth;
}

/// Daily minutes for the last N days, drawn as ink: each day a fine stem
/// rising from a hairline baseline and ending in a dot, like a line of
/// type ending in the pivot dot. Today's dot is the accent; days that met
/// the goal end in a solid ink dot, the rest in a hollow one. The goal is
/// a dotted hairline with its word in small capitals at the leading end.
/// With [ghost], nothing has been read yet and faint stems sketch what
/// will be there.
class BarChartPainter extends CustomPainter {
  BarChartPainter({
    required this.daySeconds,
    required this.dayLabels,
    required this.goalSeconds,
    required this.accent,
    required this.hairline,
    required this.labelStyle,
    required this.ink,
    this.todayLabelStyle,
    this.goalLabel,
    this.goalLabelStyle,
    this.ghost = false,
  }) : assert(daySeconds.length == dayLabels.length);

  /// Oldest → newest; the last entry is today.
  final List<int> daySeconds;
  final List<String> dayLabels;
  final int goalSeconds;
  final Color accent;
  final Color hairline;
  final TextStyle labelStyle;

  /// The stems and dots.
  final Color ink;

  /// Style for today's weekday letter; defaults to [labelStyle].
  final TextStyle? todayLabelStyle;

  /// A short word set at the goal line's leading end ("goal").
  final String? goalLabel;
  final TextStyle? goalLabelStyle;
  final bool ghost;

  static const _labelBand = 22.0;
  static const _top = 14.0;
  static const _stem = 1.4;
  static const _dot = 3.6;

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

    // The goal's word stands in the margin at the leading edge, level
    // with its dotted line; the days are set in the room beside it.
    final showGoal = goalSeconds > 0 && maxSeconds > 0 && !ghost;
    TextPainter? goalTp;
    if (showGoal && goalLabel != null) {
      goalTp = TextPainter(
        text: TextSpan(text: goalLabel, style: goalLabelStyle ?? labelStyle),
        textDirection: TextDirection.ltr,
      )..layout();
    }
    final inset = goalTp == null ? 0.0 : goalTp.width + 8;
    final n = daySeconds.length;
    final slot = (size.width - inset) / n;

    canvas.drawLine(
      Offset(inset, baseline + 0.5),
      Offset(size.width, baseline + 0.5),
      Paint()
        ..color = hairline
        ..strokeWidth = 0.8,
    );

    // The goal first, so the stems are drawn over it.
    if (showGoal) {
      final y = baseline - (goalSeconds / maxSeconds) * usable;
      final dots = Paint()..color = ink.withValues(alpha: 0.45);
      for (var x = inset + 1; x < size.width; x += 5) {
        canvas.drawCircle(Offset(x, y), 0.8, dots);
      }
      if (goalTp != null) {
        goalTp.paint(canvas, Offset(0, y - goalTp.height / 2));
        goalTp.dispose();
      }
    }

    for (var i = 0; i < n; i++) {
      final cx = inset + slot * i + slot / 2;
      final isToday = i == n - 1;
      final seconds = daySeconds[i];

      double h;
      if (ghost) {
        h = _ghostShape[i % _ghostShape.length] * usable * 0.5;
      } else {
        h = maxSeconds <= 0 ? 0 : seconds / maxSeconds * usable;
        if (seconds > 0) h = math.max(h, _dot * 2.5);
      }
      final met = !ghost && goalSeconds > 0 && seconds >= goalSeconds;

      if (h > 0) {
        final top = Offset(cx, baseline - h);
        canvas.drawLine(
          Offset(cx, baseline),
          top,
          Paint()
            ..color = ghost ? hairline : ink.withValues(alpha: 0.8)
            ..strokeWidth = _stem,
        );
        if (ghost) {
          canvas.drawCircle(top, _dot * 0.7, Paint()..color = hairline);
        } else if (isToday) {
          canvas.drawCircle(top, _dot + 0.6, Paint()..color = accent);
        } else if (met) {
          canvas.drawCircle(top, _dot, Paint()..color = ink);
        } else {
          canvas.drawCircle(
            top,
            _dot - 0.6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.1
              ..color = ink.withValues(alpha: 0.8),
          );
        }
      } else {
        // An empty day keeps a quiet dot so the axis stays legible.
        canvas.drawCircle(
          Offset(cx, baseline - 2),
          1.4,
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
  }

  @override
  bool shouldRepaint(covariant BarChartPainter old) =>
      !listEquals(old.daySeconds, daySeconds) ||
      !listEquals(old.dayLabels, dayLabels) ||
      old.goalSeconds != goalSeconds ||
      old.accent != accent ||
      old.hairline != hairline ||
      old.ink != ink ||
      old.labelStyle != labelStyle ||
      old.todayLabelStyle != todayLabelStyle ||
      old.goalLabel != goalLabel ||
      old.goalLabelStyle != goalLabelStyle ||
      old.ghost != ghost;

  static bool listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Calendar of dots (columns = weeks, rows = weekdays): every day a dot,
/// its ink deepening with the time read; a day that met the goal is the
/// accent dot; a day with nothing read is a fine ring.
class HeatmapPainter extends CustomPainter {
  HeatmapPainter({
    required this.weeks,
    required this.goalSeconds,
    required this.accent,
    required this.empty,
    required this.ink,
  });

  /// weeks[w][d] = seconds read; d runs Monday(0)..Sunday(6). A negative
  /// value marks a cell outside the covered range (painted invisible).
  final List<List<int>> weeks;
  final int goalSeconds;
  final Color accent;
  final Color empty;
  final Color ink;

  static const _gap = 3.0;

  /// The dot's colour and how much of its cell it fills, for [seconds].
  static (double, double) level(int seconds, int goalSeconds) {
    if (seconds <= 0) return (0, 0);
    final goal = math.max(goalSeconds, 60);
    final f = seconds / goal;
    if (f < 0.34) return (0.35, 0.5);
    if (f < 0.67) return (0.6, 0.62);
    if (f < 1.0) return (0.85, 0.74);
    return (1, 0.86);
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
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = empty;

    for (var w = 0; w < cols; w++) {
      for (var d = 0; d < 7; d++) {
        final seconds = weeks[w][d];
        if (seconds < 0) continue;
        final c = Offset(
          left + w * (cell + _gap) + cell / 2,
          d * (cell + _gap) + cell / 2,
        );
        final (alpha, fill) = level(seconds, goalSeconds);
        if (fill == 0) {
          canvas.drawCircle(c, cell * 0.18, ring);
          continue;
        }
        canvas.drawCircle(
          c,
          cell / 2 * fill,
          Paint()..color = alpha >= 1 ? accent : ink.withValues(alpha: alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant HeatmapPainter old) =>
      old.weeks != weeks ||
      old.goalSeconds != goalSeconds ||
      old.accent != accent ||
      old.empty != empty ||
      old.ink != ink;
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
