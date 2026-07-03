import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';

/// The Castelhano meter: a compact row of marks for the words in the
/// current sentence. Words already shown collapse to dots; upcoming words
/// stay as vertical bars. Gives a sense of clause length and position.
class SentenceMeter extends StatelessWidget {
  const SentenceMeter({
    super.key,
    required this.position,
    required this.length,
  });

  /// Zero-based index of the current word within its sentence.
  final int position;

  /// Total words in the current sentence.
  final int length;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SizedBox(
      height: 12,
      child: CustomPaint(
        size: const Size(double.infinity, 12),
        painter: _MeterPainter(
          position: position,
          length: length,
          accent: ka.accent,
          past: ka.inkFaint,
          upcoming: ka.inkMuted,
        ),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  _MeterPainter({
    required this.position,
    required this.length,
    required this.accent,
    required this.past,
    required this.upcoming,
  });

  final int position;
  final int length;
  final Color accent;
  final Color past;
  final Color upcoming;

  @override
  void paint(Canvas canvas, Size size) {
    if (length <= 0) return;
    // Cap the rendered marks so very long sentences stay readable.
    const maxMarks = 40;
    final count = length > maxMarks ? maxMarks : length;
    final scaledPos = length > maxMarks
        ? (position * maxMarks / length).floor()
        : position;

    const spacing = 7.0;
    final totalWidth = (count - 1) * spacing;
    final startX = (size.width - totalWidth) / 2;
    final centerY = size.height / 2;

    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final x = startX + i * spacing;
      if (i == scaledPos) {
        // Current word: a filled accent dot.
        paint
          ..style = PaintingStyle.fill
          ..color = accent;
        canvas.drawCircle(Offset(x, centerY), 2.4, paint);
      } else if (i < scaledPos) {
        // Shown: small dot.
        paint
          ..style = PaintingStyle.fill
          ..color = past;
        canvas.drawCircle(Offset(x, centerY), 1.2, paint);
      } else {
        // Upcoming: vertical bar.
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = upcoming.withValues(alpha: 0.5);
        canvas.drawLine(
          Offset(x, centerY - 3.5),
          Offset(x, centerY + 3.5),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MeterPainter old) =>
      old.position != position || old.length != length;
}
