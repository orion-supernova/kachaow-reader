import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';

/// The app's own marks, drawn rather than taken from an icon font, so they
/// belong to Ka-Chaow alone. No sparkles, no stars: the AI is a note in
/// the margin, Pro is a printer's seal.
///
/// * [KaMarkKind.ask] — a page with a reader's question pencilled in its
///   margin; the question's point is the red pivot dot. Ask about the book,
///   recaps, anything the assistant writes.
/// * [KaMarkKind.seal] — the Ka-Chaow seal: a ring, a "K" and the pivot
///   dot. Pro, everywhere (badges, locked fonts and themes, the paywall).
/// * [KaMarkKind.ultraSeal] — the seal with a scalloped (notarial) edge.
///   Ultra.
/// * [KaMarkKind.close] — two crossed ink strokes, tapered like a nib's.
///   The close control.
///
/// Every mark is drawn on a 24-unit grid at the weight of the app's
/// regular icons (1.6 units), takes its colour from [IconTheme] unless
/// given one, and keeps the accent for the dot. Use them through
/// [KaMark] (or the named constructors), never by copying the paths.
enum KaMarkKind { ask, seal, ultraSeal, close }

class KaMark extends StatelessWidget {
  const KaMark(
    this.kind, {
    super.key,
    this.size = 22,
    this.color,
    this.filled = false,
    this.semanticLabel,
  });

  const KaMark.ask({super.key, this.size = 22, this.color, this.semanticLabel})
    : kind = KaMarkKind.ask,
      filled = false;

  const KaMark.seal({
    super.key,
    this.size = 22,
    this.color,
    this.filled = false,
    this.semanticLabel,
  }) : kind = KaMarkKind.seal;

  const KaMark.ultra({
    super.key,
    this.size = 22,
    this.color,
    this.filled = false,
    this.semanticLabel,
  }) : kind = KaMarkKind.ultraSeal;

  const KaMark.close({
    super.key,
    this.size = 16,
    this.color,
    this.semanticLabel,
  }) : kind = KaMarkKind.close,
       filled = false;

  final KaMarkKind kind;
  final double size;

  /// The ink; [IconTheme]'s colour by default.
  final Color? color;

  /// Seals only: a solid ink disc with the monogram reversed out (an
  /// owned, unlocked Pro), instead of a ring (locked).
  final bool filled;

  /// Spoken label; without one the mark is decorative.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final ink = color ?? IconTheme.of(context).color ?? ka.ink;
    final mark = SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _MarkPainter(
          kind: kind,
          ink: ink,
          dot: ka.accent,
          paper: ka.canvas,
          filled: filled,
        ),
      ),
    );
    final label = semanticLabel;
    if (label == null) return ExcludeSemantics(child: mark);
    return Semantics(
      label: label,
      image: true,
      child: ExcludeSemantics(child: mark),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter({
    required this.kind,
    required this.ink,
    required this.dot,
    required this.paper,
    required this.filled,
  });

  final KaMarkKind kind;
  final Color ink;
  final Color dot;
  final Color paper;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 24;
    canvas.save();
    canvas.scale(u);
    switch (kind) {
      case KaMarkKind.ask:
        _ask(canvas);
      case KaMarkKind.seal:
        _seal(canvas, ultra: false, unit: u);
      case KaMarkKind.ultraSeal:
        _seal(canvas, ultra: true, unit: u);
      case KaMarkKind.close:
        _close(canvas);
    }
    canvas.restore();
  }

  Paint get _stroke => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.6
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = ink;

  /// A page (its corner turned) with three lines of text, and in the
  /// margin beside it a pencilled question whose point is the pivot dot.
  void _ask(Canvas c) {
    final s = _stroke;
    // The page, its top-right corner folded down.
    c.drawPath(
      Path()
        ..moveTo(3.2, 3.6)
        ..lineTo(11.6, 3.6)
        ..lineTo(15.2, 7.2)
        ..lineTo(15.2, 20.4)
        ..lineTo(3.2, 20.4)
        ..close(),
      s,
    );
    c.drawPath(
      Path()
        ..moveTo(11.6, 3.6)
        ..lineTo(11.6, 7.2)
        ..lineTo(15.2, 7.2),
      s..strokeWidth = 1.2,
    );
    // Text lines.
    final lines = _stroke..strokeWidth = 1.4;
    c.drawLine(const Offset(6.2, 10.4), const Offset(12.2, 10.4), lines);
    c.drawLine(const Offset(6.2, 13.6), const Offset(12.2, 13.6), lines);
    c.drawLine(const Offset(6.2, 16.8), const Offset(10.0, 16.8), lines);
    // The pencilled question in the margin: a hook drawn in one stroke,
    // a little uneven, like handwriting.
    c.drawPath(
      Path()
        ..moveTo(17.4, 8.6)
        ..cubicTo(17.5, 6.6, 21.4, 6.2, 21.3, 8.9)
        ..cubicTo(21.2, 10.6, 19.3, 10.9, 19.4, 13.4),
      _stroke..strokeWidth = 1.5,
    );
    c.drawCircle(const Offset(19.4, 16.9), 1.45, Paint()..color = dot);
  }

  /// The seal: a ring (or a solid disc when [filled]), a "K" in the
  /// display face and the pivot dot after it. Ultra adds a scalloped edge.
  void _seal(Canvas c, {required bool ultra, required double unit}) {
    const center = Offset(12, 12);
    final outer = ultra ? 9.6 : 10.4;
    if (ultra) {
      // A notarial edge: twenty small scallops round the ring.
      final edge = Path();
      const n = 20;
      for (var i = 0; i <= n * 2; i++) {
        final a = -math.pi / 2 + i * math.pi / n;
        final r = i.isEven ? 11.6 : 10.5;
        final p = center + Offset(math.cos(a) * r, math.sin(a) * r);
        if (i == 0) {
          edge.moveTo(p.dx, p.dy);
        } else {
          edge.lineTo(p.dx, p.dy);
        }
      }
      edge.close();
      if (filled) {
        c.drawPath(edge, Paint()..color = ink);
      } else {
        c.drawPath(edge, _stroke..strokeWidth = 1.1);
      }
    }
    if (filled) {
      c.drawCircle(center, outer, Paint()..color = ink);
    } else {
      c.drawCircle(center, outer, _stroke..strokeWidth = 1.5);
    }
    // An inner keyline, like a stamp's double ring (only where it can
    // show: from about 16pt up).
    final face = filled ? paper : ink;
    if (unit * 24 >= 16) {
      c.drawCircle(
        center,
        outer - 2.2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = face.withValues(alpha: 0.7),
      );
    }
    // The monogram: a K cut from strokes (a glyph from the display face
    // would shift with font loading; strokes stay crisp at 12pt).
    final k = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.butt
      ..strokeJoin = StrokeJoin.miter
      ..color = face;
    c.drawLine(const Offset(9.2, 7.4), const Offset(9.2, 16.6), k);
    c.drawPath(
      Path()
        ..moveTo(14.4, 7.4)
        ..lineTo(9.4, 12.4)
        ..lineTo(14.6, 16.6),
      k..strokeWidth = 1.6,
    );
    // Serifs: short bars at the stem's feet, a printer's K.
    final serif = Paint()
      ..strokeWidth = 0.9
      ..color = face;
    c.drawLine(const Offset(7.9, 7.4), const Offset(10.5, 7.4), serif);
    c.drawLine(const Offset(7.9, 16.6), const Offset(10.5, 16.6), serif);
    // The pivot dot after the K.
    c.drawCircle(const Offset(16.6, 15.6), 1.5, Paint()..color = dot);
  }

  /// Two crossed nib strokes, each thick in the middle and fine at the
  /// ends.
  void _close(Canvas c) {
    final p = Paint()..color = ink;
    void stroke(Offset a, Offset b) {
      final d = b - a;
      final len = d.distance;
      final n = Offset(-d.dy / len, d.dx / len);
      final mid = Offset.lerp(a, b, 0.5)!;
      final w = 1.25;
      c.drawPath(
        Path()
          ..moveTo(a.dx, a.dy)
          ..quadraticBezierTo(
            mid.dx + n.dx * w * 2,
            mid.dy + n.dy * w * 2,
            b.dx,
            b.dy,
          )
          ..quadraticBezierTo(
            mid.dx - n.dx * w * 2,
            mid.dy - n.dy * w * 2,
            a.dx,
            a.dy,
          )
          ..close(),
        p,
      );
      // Round the ends a hair so they don't look cut.
      c.drawCircle(a, 0.55, p);
      c.drawCircle(b, 0.55, p);
    }

    stroke(const Offset(5, 5.4), const Offset(19, 18.6));
    stroke(const Offset(18.8, 5), const Offset(5.2, 19));
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.kind != kind ||
      old.ink != ink ||
      old.dot != dot ||
      old.paper != paper ||
      old.filled != filled;
}
