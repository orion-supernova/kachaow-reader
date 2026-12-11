import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/ka_pigments.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_tokens.dart';
import '../../../l10n/app_localizations.dart';
import 'preview_clock.dart';
import 'preview_paint.dart';

/// Little illustrated cards for the wellbeing settings: the daily goal
/// filling, the 20-20-20 rest, and a Pomodoro round — each a small loop
/// in the app's own colours.

const _breakGreen = KaPigments.sea;

TextStyle _num(KaTheme ka, double size, {Color? color}) => ka
    .ui(size: size, weight: FontWeight.w700, color: color ?? ka.ink)
    .copyWith(fontFeatures: const [FontFeature.tabularFigures()], height: 1);

/// A preview card in the chrome: the stage colour, rounded, with a fixed
/// height. [dimmed] when the feature is off.
class _Card extends StatelessWidget {
  const _Card({required this.child, this.dimmed = false});

  final Widget child;
  final bool dimmed;

  static const height = 112.0;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ExcludeSemantics(
      child: AnimatedOpacity(
        opacity: dimmed ? 0.55 : 1,
        duration: KaMotion.settle,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            color: previewStageColor(ka),
            borderRadius: BorderRadius.circular(14),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A ring that fills, the goal's minutes inside, and a week of days
/// lighting up beside it.
class DailyGoalPreview extends StatelessWidget {
  const DailyGoalPreview({
    super.key,
    required this.minutes,
    this.playing = true,
  });

  final int minutes;

  /// False rests the ring on its filled frame (see [PreviewLoop.playing]).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return _Card(
      child: PreviewLoop(
        stillAt: 4.5,
        playing: playing,
        builder: (context, time) => Row(
          children: [
            const SizedBox(width: 18),
            SizedBox(
              width: 80,
              height: 80,
              child: CustomPaint(
                painter: _RingPainter(
                  time: time,
                  ka: ka,
                  progress: (t) => phase(t.t, 0.4, 3.6, Curves.easeOutCubic),
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('$minutes', style: _num(ka, 22)),
                      const SizedBox(height: 2),
                      Text(
                        l10n.min,
                        style: ka.ui(size: 11, color: ka.inkMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.pv3GoalLine(minutes),
                    style: ka.ui(size: 13.5, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 22,
                    child: CustomPaint(
                      size: const Size(double.infinity, 22),
                      painter: _WeekPainter(time: time, ka: ka),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.time, required this.ka, required this.progress})
    : super(repaint: time);

  final PreviewTime time;
  final KaTheme ka;
  final double Function(PreviewTime) progress;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 5;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = ka.ink.withValues(alpha: 0.08);
    canvas.drawCircle(c, r, track);
    final p = progress(time);
    if (p <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      2 * math.pi * p,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round
        ..color = ka.accent,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.ka != ka;
}

class _WeekPainter extends CustomPainter {
  _WeekPainter({required this.time, required this.ka}) : super(repaint: time);

  final PreviewTime time;
  final KaTheme ka;

  @override
  void paint(Canvas canvas, Size size) {
    const days = 7;
    final w = math.min(22.0, (size.width - 6 * 6) / days);
    for (var d = 0; d < days; d++) {
      final lit = phase(
        time.t,
        0.6 + d * 0.42,
        0.9 + d * 0.42,
        Curves.easeOutBack,
      );
      final x = d * (w + 6);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, 0, w, size.height),
        const Radius.circular(6),
      );
      canvas.drawRRect(rect, Paint()..color = ka.ink.withValues(alpha: 0.07));
      if (lit > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: rect.center,
              width: w * lit,
              height: size.height * lit,
            ),
            const Radius.circular(6),
          ),
          Paint()..color = ka.accent.withValues(alpha: 0.85),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_WeekPainter old) => old.ka != ka;
}

/// The 20-20-20 rule drawn out: an eye looks up from the page to a far
/// hill while a twenty-second ring runs down, then back to the book.
class RestReminderPreview extends StatelessWidget {
  const RestReminderPreview({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return _Card(
      dimmed: !enabled,
      child: PreviewLoop(
        stillAt: 2.6,
        // Off, it's a picture of what you'd get — no need to move.
        playing: enabled,
        builder: (context, time) => Row(
          children: [
            Expanded(
              flex: 5,
              child: CustomPaint(
                size: Size.infinite,
                painter: _RestPainter(time: time, ka: ka),
              ),
            ),
            Expanded(
              flex: 4,
              child: Padding(
                padding: const EdgeInsets.only(right: 14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, line) in [
                      l10n.pv3RestEvery,
                      l10n.pv3RestLook,
                      l10n.pv3RestFor,
                    ].indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2.5),
                        child: Row(
                          children: [
                            Container(
                              width: 18,
                              height: 18,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: ka.accent.withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${i + 1}',
                                style: _num(ka, 10, color: ka.accent),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                line,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ka.ui(
                                  size: 12.5,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestPainter extends CustomPainter {
  _RestPainter({required this.time, required this.ka}) : super(repaint: time);

  final PreviewTime time;
  final KaTheme ka;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.t;
    // 0 → reading, 1 → looking far away.
    final away = phase(t, 0.8, 1.4) * (1 - phase(t, 4.6, 5.2));
    final h = size.height;
    final w = size.width;

    // The far hills and a sun, on the right.
    final hills = Path()
      ..moveTo(w * 0.42, h * 0.74)
      ..quadraticBezierTo(w * 0.6, h * 0.42, w * 0.76, h * 0.62)
      ..quadraticBezierTo(w * 0.86, h * 0.5, w * 0.98, h * 0.66)
      ..lineTo(w * 0.98, h * 0.74)
      ..close();
    canvas.drawPath(
      hills,
      Paint()..color = _breakGreen.withValues(alpha: 0.25 + 0.35 * away),
    );
    canvas.drawCircle(
      Offset(w * 0.84, h * 0.3),
      7,
      Paint()
        ..color = KaPigments.ochre.withValues(alpha: 0.35 + 0.5 * away),
    );
    // An open book, bottom left.
    final bc = Offset(w * 0.22, h * 0.76);
    final bw = w * 0.13;
    final pagePaint = Paint()..color = ka.ink.withValues(alpha: 0.14);
    for (final side in [-1.0, 1.0]) {
      final page = Path()
        ..moveTo(bc.dx, bc.dy)
        ..quadraticBezierTo(
          bc.dx + side * bw * 0.5,
          bc.dy - 5,
          bc.dx + side * bw,
          bc.dy - 2,
        )
        ..lineTo(bc.dx + side * bw, bc.dy + 8)
        ..quadraticBezierTo(
          bc.dx + side * bw * 0.5,
          bc.dy + 5,
          bc.dx,
          bc.dy + 10,
        )
        ..close();
      canvas.drawPath(page, pagePaint);
    }
    // The eye.
    final eye = Offset(w * 0.22, h * 0.36);
    const ew = 30.0, eh = 17.0;
    final lid = Path()
      ..moveTo(eye.dx - ew / 2, eye.dy)
      ..quadraticBezierTo(eye.dx, eye.dy - eh, eye.dx + ew / 2, eye.dy)
      ..quadraticBezierTo(eye.dx, eye.dy + eh, eye.dx - ew / 2, eye.dy)
      ..close();
    canvas.drawPath(lid, Paint()..color = ka.surfaceRaised);
    canvas.save();
    canvas.clipPath(lid);
    // Looking down at the book, then up and out to the hills.
    final look = Offset.lerp(const Offset(-3, 4), const Offset(7, -2), away)!;
    canvas.drawCircle(
      eye + look,
      6,
      Paint()..color = ka.ink.withValues(alpha: 0.85),
    );
    canvas.drawCircle(
      eye + look + const Offset(1.8, -1.8),
      1.6,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
    canvas.restore();
    canvas.drawPath(
      lid,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = ka.ink.withValues(alpha: 0.7),
    );
    // Sight line to the hills while resting.
    if (away > 0.05) {
      final dash = Paint()
        ..color = ka.accent.withValues(alpha: 0.7 * away)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      final from = eye + const Offset(ew / 2 + 4, -2);
      final to = Offset(w * 0.62, h * 0.48);
      for (var k = 0.0; k < 1; k += 0.16) {
        canvas.drawLine(
          Offset.lerp(from, to, k)!,
          Offset.lerp(from, to, math.min(1, k + 0.08))!,
          dash,
        );
      }
    }
    // The twenty-second ring, counting down while away.
    final ringC = Offset(w * 0.22, h * 0.36);
    final run = phase(t, 1.4, 4.6, Curves.linear);
    if (away > 0.01) {
      canvas.drawArc(
        Rect.fromCircle(center: ringC, radius: 22),
        -math.pi / 2,
        2 * math.pi * (1 - run),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = ka.accent.withValues(alpha: away),
      );
    }
  }

  @override
  bool shouldRepaint(_RestPainter old) => old.ka != ka;
}

/// One Pomodoro round as a dial: the focus stretch and the break in
/// proportion, a hand sweeping round, and which part you're in.
class PomodoroPreview extends StatelessWidget {
  const PomodoroPreview({
    super.key,
    required this.workMinutes,
    required this.breakMinutes,
    this.enabled = true,
  });

  final int workMinutes;
  final int breakMinutes;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final total = workMinutes + breakMinutes;
    final workShare = workMinutes / total;
    return _Card(
      dimmed: !enabled,
      child: PreviewLoop(
        stillAt: 2.0,
        playing: enabled,
        builder: (context, time) => Row(
          children: [
            const SizedBox(width: 18),
            SizedBox(
              width: 80,
              height: 80,
              child: CustomPaint(
                painter: _DialPainter(time: time, ka: ka, workShare: workShare),
                child: Center(
                  child: ListenableBuilder(
                    listenable: time,
                    builder: (context, _) {
                      final onBreak = _sweep(time.t) > workShare;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${onBreak ? breakMinutes : workMinutes}',
                            style: _num(
                              ka,
                              20,
                              color: onBreak ? _breakGreen : ka.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            l10n.min,
                            style: ka.ui(size: 10.5, color: ka.inkMuted),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _LegendLine(
                    color: ka.accent,
                    label: l10n.pv3PomodoroFocus(workMinutes),
                  ),
                  const SizedBox(height: 8),
                  _LegendLine(
                    color: _breakGreen,
                    label: l10n.pv3PomodoroBreak(breakMinutes),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
          ],
        ),
      ),
    );
  }
}

/// How far round the dial's hand is at [t] (one round per cycle).
double _sweep(double t) => phase(t, 0.3, 5.7, Curves.easeInOutSine);

class _LegendLine extends StatelessWidget {
  const _LegendLine({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Row(
      children: [
        Container(
          width: 14,
          height: 6,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka.ui(size: 13, weight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.time, required this.ka, required this.workShare})
    : super(repaint: time);

  final PreviewTime time;
  final KaTheme ka;
  final double workShare;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 5;
    final rect = Rect.fromCircle(center: c, radius: r);
    const start = -math.pi / 2;
    const gap = 0.07;
    Paint arc(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = color;
    final workSweep = 2 * math.pi * workShare;
    canvas.drawArc(
      rect,
      start + gap,
      workSweep - gap * 2,
      false,
      arc(ka.accent.withValues(alpha: 0.22)),
    );
    canvas.drawArc(
      rect,
      start + workSweep + gap,
      2 * math.pi - workSweep - gap * 2,
      false,
      arc(_breakGreen.withValues(alpha: 0.25)),
    );
    final p = _sweep(time.t);
    final done = 2 * math.pi * p;
    if (done > gap) {
      canvas.drawArc(
        rect,
        start + gap,
        math.min(done, workSweep - gap) - gap,
        false,
        arc(ka.accent),
      );
    }
    if (done > workSweep + gap) {
      canvas.drawArc(
        rect,
        start + workSweep + gap,
        done - workSweep - gap,
        false,
        arc(_breakGreen),
      );
    }
    final hand = start + done;
    canvas.drawCircle(
      c + Offset(math.cos(hand), math.sin(hand)) * r,
      5.5,
      Paint()..color = ka.surfaceRaised,
    );
    canvas.drawCircle(
      c + Offset(math.cos(hand), math.sin(hand)) * r,
      5.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = p * 2 * math.pi > workSweep ? _breakGreen : ka.accent,
    );
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.ka != ka || old.workShare != workShare;
}
