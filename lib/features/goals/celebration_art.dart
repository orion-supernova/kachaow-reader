import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import 'celebration.dart';
import '../../core/theme/ka_pigments.dart';

/// The celebration's timeline, as fractions of [kCelebrationDuration]:
/// the ring sweeps closed, the disc swells inside it, the mark draws, and
/// a burst of confetti leaves from the ring.
const kCelebrationDuration = Duration(milliseconds: 2600);

double _phase(double t, double from, double to, [Curve curve = Curves.linear]) {
  if (t <= from) return 0;
  if (t >= to) return 1;
  return curve.transform((t - from) / (to - from));
}

/// Ring sweep, 0→1.
double ringPhase(double t) => _phase(t, 0.04, 0.42, Curves.easeInOutCubic);

/// Disc swell, 0→1 (springy).
double discPhase(double t) => _phase(t, 0.38, 0.56, Curves.easeOutBack);

/// Mark (check / flame) draw-on, 0→1.
double markPhase(double t) => _phase(t, 0.5, 0.66, Curves.easeOutCubic);

/// Confetti flight, 0→1.
double burstPhase(double t) => _phase(t, 0.44, 1.0);

/// The emblem: a ring that closes into a filled disc carrying a check (goal)
/// or the streak flame ([glyph]) — or, for a finished book, a ring closing
/// around its cover, which the caller lays on top.
///
/// [compact] (list rows, badges) drops the ring and halo: just the disc
/// and its mark, which read better at 30pt.
class CelebrationEmblemPainter extends CustomPainter {
  CelebrationEmblemPainter({
    required this.t,
    required this.kind,
    required this.accent,
    required this.track,
    required this.onAccent,
    this.glyph,
    this.compact = false,
  });

  final double t;
  final CelebrationKind kind;
  final Color accent;
  final Color track;
  final Color onAccent;

  /// The streak's mark (the app's flame glyph); a check is drawn when null.
  final IconData? glyph;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final stroke = r * 0.085;
    final ringR = r - stroke / 2;

    if (!compact) {
      // Halo: a soft glow that blooms as the ring closes.
      final glow = ringPhase(t);
      if (glow > 0) {
        canvas.drawCircle(
          c,
          r * (1.0 + 0.12 * glow),
          Paint()
            ..shader = RadialGradient(
              colors: [
                accent.withValues(alpha: 0.20 * glow),
                accent.withValues(alpha: 0),
              ],
            ).createShader(Rect.fromCircle(center: c, radius: r * 1.25)),
        );
      }

      // Track and sweep.
      canvas.drawCircle(
        c,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = track,
      );
      final sweep = ringPhase(t);
      if (sweep > 0) {
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: ringR),
          -math.pi / 2,
          2 * math.pi * sweep,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.round
            ..color = accent,
        );
      }
    }

    if (kind == CelebrationKind.bookFinished && !compact) return;

    // Disc.
    final disc = compact ? 1.0 : discPhase(t);
    final fullR = compact ? r : ringR - stroke * 1.4;
    if (disc > 0) {
      final discR = fullR * disc;
      canvas.drawCircle(
        c,
        discR,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.3, -0.4),
            radius: 1.1,
            colors: [Color.lerp(accent, Colors.white, 0.14)!, accent],
          ).createShader(Rect.fromCircle(center: c, radius: discR)),
      );
    }

    // Mark, sized to the disc.
    final mark = compact ? 1.0 : markPhase(t);
    if (mark <= 0) return;
    final g = glyph;
    if (g == null) {
      final s = fullR * 0.56;
      final path = Path()
        ..moveTo(c.dx - s * 0.52, c.dy + s * 0.02)
        ..lineTo(c.dx - s * 0.14, c.dy + s * 0.40)
        ..lineTo(c.dx + s * 0.58, c.dy - s * 0.36);
      final metric = path.computeMetrics().first;
      canvas.drawPath(
        metric.extractPath(0, metric.length * mark),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fullR * 0.13
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = onAccent,
      );
    } else {
      // The glyph rises into place as it fades in.
      final tp = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(g.codePoint),
          style: TextStyle(
            fontFamily: g.fontFamily,
            package: g.fontPackage,
            fontSize: fullR * 1.05,
            height: 1,
            color: onAccent.withValues(alpha: mark),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        c -
            Offset(tp.width / 2, tp.height / 2) +
            Offset(0, (1 - mark) * fullR * 0.25),
      );
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(CelebrationEmblemPainter old) =>
      old.t != t ||
      old.kind != kind ||
      old.accent != accent ||
      old.track != track ||
      old.onAccent != onAccent ||
      old.glyph != glyph ||
      old.compact != compact;
}

/// One confetti piece's fixed traits; motion is derived from the phase.
class _Piece {
  _Piece(math.Random rnd)
    : angle = rnd.nextDouble() * 2 * math.pi,
      speed = 0.55 + rnd.nextDouble() * 0.6,
      spin = (rnd.nextDouble() - 0.5) * 10,
      size = 0.6 + rnd.nextDouble() * 0.7,
      hue = rnd.nextInt(4),
      round = rnd.nextDouble() < 0.35,
      delay = rnd.nextDouble() * 0.12,
      sway = rnd.nextDouble() * 2 * math.pi;

  final double angle, speed, spin, size, delay, sway;
  final int hue;
  final bool round;
}

/// A burst of confetti from the emblem's rim: deterministic (seeded), so
/// the same frame always paints the same way. Pieces fly out, slow, drift
/// down with a little sway and fade.
class ConfettiPainter extends CustomPainter {
  ConfettiPainter({
    required this.t,
    required this.colors,
    required this.emblemRadius,
    this.count = 44,
    this.seed = 7,
  }) : _pieces = _generate(count, seed);

  final double t;
  final List<Color> colors;
  final double emblemRadius;
  final int count;
  final int seed;
  final List<_Piece> _pieces;

  static List<_Piece> _generate(int n, int seed) {
    final rnd = math.Random(seed);
    return List.generate(n, (_) => _Piece(rnd));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final p = burstPhase(t);
    if (p <= 0 || p >= 1) return;
    final c = size.center(Offset.zero);
    final reach = emblemRadius * 2.1;
    final unit = emblemRadius * 0.075;
    for (final piece in _pieces) {
      final local = ((p - piece.delay) / (1 - piece.delay)).clamp(0.0, 1.0);
      if (local <= 0) continue;
      // Fast out, easing to a drift; gravity pulls later on.
      final out = Curves.easeOutCubic.transform(local);
      final dist = emblemRadius * 0.9 + reach * piece.speed * out;
      final fall = emblemRadius * 0.9 * local * local;
      final sway = math.sin(piece.sway + local * 7) * unit * 1.5 * local;
      final pos =
          c +
          Offset(math.cos(piece.angle), math.sin(piece.angle)) * dist +
          Offset(sway, fall);
      final fade = local < 0.7 ? 1.0 : 1 - (local - 0.7) / 0.3;
      final paint = Paint()
        ..color = colors[piece.hue % colors.length].withValues(
          alpha: fade.clamp(0.0, 1.0),
        );
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(piece.spin * local);
      final s = unit * piece.size;
      if (piece.round) {
        canvas.drawCircle(Offset.zero, s * 0.8, paint);
      } else {
        // A confetti strip, foreshortened as it tumbles.
        final flip = math.cos(piece.spin * local * 2).abs() * 0.8 + 0.2;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: s * 2.4,
              height: s * 1.1 * flip,
            ),
            Radius.circular(s * 0.4),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter old) =>
      old.t != t || old.colors != colors || old.emblemRadius != emblemRadius;
}

/// Confetti hues for a theme: the accent, a warm gold, a sage and a rose —
/// festive, but of the house palette.
List<Color> confettiColors(KaTheme ka) => [
  ka.accent,
  KaPigments.confettiGold,
  KaPigments.confettiSage,
  KaPigments.confettiRose,
];

/// Seven days, Monday first: goal met (filled with a tick), read but short
/// of the goal (a partial ring), nothing (an empty dot), and days still to
/// come (a faint outline). Today wears a small accent underline.
class WeekDotsPainter extends CustomPainter {
  WeekDotsPainter({
    required this.days,
    required this.progress,
    required this.todayIndex,
    required this.accent,
    required this.fill,
    required this.faint,
    required this.onAccent,
  });

  final List<WeekDayState> days;

  /// Per-day fraction of the goal (for partial rings).
  final List<double> progress;
  final int todayIndex;
  final Color accent, fill, faint, onAccent;

  @override
  void paint(Canvas canvas, Size size) {
    final n = days.length;
    final slot = size.width / n;
    final r = math.min(slot * 0.36, size.height * 0.4);
    for (var i = 0; i < n; i++) {
      final c = Offset(slot * (i + 0.5), r + 1);
      switch (days[i]) {
        case WeekDayState.goal:
          canvas.drawCircle(c, r, Paint()..color = accent);
          final s = r * 0.5;
          canvas.drawPath(
            Path()
              ..moveTo(c.dx - s * 0.55, c.dy + s * 0.02)
              ..lineTo(c.dx - s * 0.12, c.dy + s * 0.44)
              ..lineTo(c.dx + s * 0.6, c.dy - s * 0.38),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round
              ..color = onAccent,
          );
        case WeekDayState.read:
          canvas.drawCircle(c, r, Paint()..color = fill);
          canvas.drawArc(
            Rect.fromCircle(center: c, radius: r - r * 0.12),
            -math.pi / 2,
            2 * math.pi * progress[i].clamp(0.08, 0.95),
            false,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = r * 0.24
              ..strokeCap = StrokeCap.round
              ..color = accent,
          );
        case WeekDayState.none:
          canvas.drawCircle(c, r, Paint()..color = fill);
        case WeekDayState.future:
          canvas.drawCircle(
            c,
            r - 0.75,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = faint.withValues(alpha: 0.35),
          );
      }
      if (i == todayIndex) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(c.dx, size.height - 1.5),
              width: r * 0.8,
              height: 3,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = accent,
        );
      }
    }
  }

  @override
  bool shouldRepaint(WeekDotsPainter old) => true;
}
