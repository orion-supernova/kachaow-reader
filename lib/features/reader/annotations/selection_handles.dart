import 'package:flutter/widgets.dart';

/// The teardrop selection handles, iOS style: a thin caret bar the height
/// of the line with a round knob — above the first line for the start
/// handle, below the last line for the end handle — in the accent colour.
///
/// Handles listen with a raw [Listener] rather than gesture recognisers:
/// the surfaces beneath own tap, long-press and drag recognisers of their
/// own, and a handle grab must never lose the gesture arena to them.
/// Positions are reported in global coordinates.
class SelectionHandle extends StatelessWidget {
  const SelectionHandle({
    super.key,
    required this.start,
    required this.line,
    required this.color,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  /// Start (knob on top) or end (knob below).
  final bool start;

  /// The line rect the handle stands on, in the parent Stack's coordinates.
  final Rect line;
  final Color color;
  final void Function(Offset global) onDragStart;
  final void Function(Offset global) onDragUpdate;
  final VoidCallback onDragEnd;

  static const double knob = 5.5;

  /// Generous touch target around the slim glyph.
  static const double _hitWidth = 44;
  static const double _hitPad = 22;

  @override
  Widget build(BuildContext context) {
    final x = start ? line.left : line.right;
    final top = line.top - _hitPad;
    final height = line.height + _hitPad * 2;
    return Positioned(
      left: x - _hitWidth / 2,
      top: top,
      width: _hitWidth,
      height: height,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => onDragStart(e.position),
        onPointerMove: (e) => onDragUpdate(e.position),
        onPointerUp: (_) => onDragEnd(),
        onPointerCancel: (_) => onDragEnd(),
        child: CustomPaint(
          painter: _HandlePainter(
            start: start,
            color: color,
            barTop: _hitPad,
            barHeight: line.height,
          ),
        ),
      ),
    );
  }
}

class _HandlePainter extends CustomPainter {
  _HandlePainter({
    required this.start,
    required this.color,
    required this.barTop,
    required this.barHeight,
  });

  final bool start;
  final Color color;
  final double barTop;
  final double barHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final paint = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(cx - 1, barTop - 1, 2, barHeight + 2),
        const Radius.circular(1),
      ),
      paint,
    );
    final knobY = start
        ? barTop - 1 - SelectionHandle.knob + 0.5
        : barTop + barHeight + 1 + SelectionHandle.knob - 0.5;
    canvas.drawCircle(Offset(cx, knobY), SelectionHandle.knob, paint);
  }

  @override
  bool shouldRepaint(_HandlePainter old) =>
      old.start != start ||
      old.color != color ||
      old.barTop != barTop ||
      old.barHeight != barHeight;
}
