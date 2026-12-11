import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../core/theme/ka_tokens.dart';

/// Live WPM readout. In the Velocity identity it becomes a speedometer arc
/// with a red-line zone; elsewhere it's a calm numeric display. Either way
/// it reflects the target WPM and dims toward the ramped value while the
/// resume ramp is easing up to speed.
class WpmGauge extends StatelessWidget {
  const WpmGauge({super.key, required this.controller, this.maxWpm});

  final RsvpController controller;

  /// Listen mode with an on-device voice: the pace it can say cleanly. The
  /// gauge shows the pace actually heard, never a target above it.
  final int? maxWpm;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        // currentIndex fires each advance, giving a live effective WPM.
        return ValueListenableBuilder<int>(
          valueListenable: controller.currentIndex,
          builder: (context, index, child) {
            final cap = maxWpm;
            var target = controller.settings.targetWpm;
            var effective = controller.effectiveWpm.round();
            if (cap != null) {
              target = math.min(target, cap);
              effective = math.min(effective, cap);
            }
            if (ka.velocityChrome) {
              return _Speedometer(
                target: target,
                effective: effective,
                accent: ka.accent,
                ka: ka,
              );
            }
            return _NumericWpm(
              target: target,
              effective: effective,
              isPlaying: controller.isPlaying,
              ka: ka,
            );
          },
        );
      },
    );
  }
}

class _NumericWpm extends StatelessWidget {
  const _NumericWpm({
    required this.target,
    required this.effective,
    required this.isPlaying,
    required this.ka,
  });

  final int target;
  final int effective;
  final bool isPlaying;
  final KaTheme ka;

  @override
  Widget build(BuildContext context) {
    final ramping = isPlaying && effective < target - 2;
    final l10n = AppLocalizations.of(context)!;
    // One baseline: the figure large and tabular (no jitter as it ticks),
    // the unit small beside it.
    return Semantics(
      label: '${ramping ? effective : target} ${l10n.wpm}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          AnimatedDefaultTextStyle(
            duration: KaMotion.settle,
            style: ka
                .ui(
                  size: 34,
                  weight: FontWeight.w700,
                  color: ramping ? ka.inkMuted : ka.ink,
                )
                .copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                  letterSpacing: -0.8,
                  height: 1.1,
                ),
            child: Text('${ramping ? effective : target}'),
          ),
          const SizedBox(width: 5),
          Text(
            l10n.wpm,
            style: ka
                .ui(size: 12.5, weight: FontWeight.w600, color: ka.inkFaint)
                .copyWith(letterSpacing: 0.4),
          ),
        ],
      ),
    );
  }
}

class _Speedometer extends StatelessWidget {
  const _Speedometer({
    required this.target,
    required this.effective,
    required this.accent,
    required this.ka,
  });

  final int target;
  final int effective;
  final Color accent;
  final KaTheme ka;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      height: 76,
      child: CustomPaint(
        painter: _SpeedometerPainter(
          value: effective.toDouble(),
          target: target.toDouble(),
          accent: accent,
          track: ka.hairline,
          ka: ka,
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.only(top: 22),
            child: Text(
              '$target',
              style: ka
                  .ui(size: 26, weight: FontWeight.w700)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      ),
    );
  }
}

class _SpeedometerPainter extends CustomPainter {
  _SpeedometerPainter({
    required this.value,
    required this.target,
    required this.accent,
    required this.track,
    required this.ka,
  });

  final double value;
  final double target;
  final Color accent;
  final Color track;
  final KaTheme ka;

  static const double _minWpm = 100;
  static const double _maxWpm = 900;
  static const double _redlineWpm = 650;
  static const double _startAngle = math.pi * 0.85;
  static const double _sweep = math.pi * 1.3;

  double _frac(double wpm) =>
      ((wpm - _minWpm) / (_maxWpm - _minWpm)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 6);
    final radius = size.width / 2 - 6;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Base track.
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(rect, _startAngle, _sweep, false, trackPaint);

    // Red-line zone.
    final redStart = _startAngle + _sweep * _frac(_redlineWpm);
    final redSweep = _sweep * (1 - _frac(_redlineWpm));
    canvas.drawArc(
      rect,
      redStart,
      redSweep,
      false,
      trackPaint..color = accent.withValues(alpha: 0.4),
    );

    // Active value arc.
    final valuePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = value >= _redlineWpm ? accent : ka.ink;
    canvas.drawArc(rect, _startAngle, _sweep * _frac(value), false, valuePaint);

    // Needle at the target.
    final needleAngle = _startAngle + _sweep * _frac(target);
    final needle = Offset(
      center.dx + radius * math.cos(needleAngle),
      center.dy + radius * math.sin(needleAngle),
    );
    canvas.drawLine(
      center,
      needle,
      Paint()
        ..color = accent
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 3, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _SpeedometerPainter old) =>
      old.value != value || old.target != target || old.accent != accent;
}
