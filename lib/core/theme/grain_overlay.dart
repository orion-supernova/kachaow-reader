import 'dart:math';

import 'package:flutter/material.dart';

/// A subtle static film-grain texture, painted procedurally (no asset).
/// Used by the Obsidian identity on non-reading surfaces for depth.
class GrainOverlay extends StatelessWidget {
  const GrainOverlay({super.key, required this.opacity});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    if (opacity <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: const CustomPaint(painter: _GrainPainter(), size: Size.infinite),
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Deterministic speckle field, cheap enough to paint once (static).
    final random = Random(7);
    final paint = Paint()..color = Colors.white;
    final count = (size.width * size.height / 220).clamp(200, 12000).toInt();
    for (var i = 0; i < count; i++) {
      final x = random.nextDouble() * size.width;
      final y = random.nextDouble() * size.height;
      final radius = random.nextDouble() * 0.7 + 0.2;
      paint.color = Colors.white.withValues(alpha: random.nextDouble() * 0.5);
      canvas.drawCircle(Offset(x, y), radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GrainPainter oldDelegate) => false;
}
