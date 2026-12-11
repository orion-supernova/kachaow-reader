import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/theme/ka_tokens.dart';

/// A sentence shown in as many lines as fit, scrolled so the word being
/// read ([focus], a character range of [text]) is always on screen.
///
/// When the whole sentence fits it is simply laid out. When it doesn't,
/// the window keeps a fixed height (a whole number of lines, at most
/// [maxLines]) for the whole sentence and glides from line to line as the
/// focus moves — keeping a line of what was just read above the current
/// one where it can — with soft fades on the edges that hide text,
/// instead of an ellipsis that would swallow the word being read.
class SentenceWindow extends StatelessWidget {
  const SentenceWindow({
    super.key,
    required this.text,
    required this.focus,
    this.textAlign = TextAlign.center,
    this.maxLines,
    this.textScaler,
    this.focusHighlight,
  });

  final TextSpan text;

  /// The character range (in [text]'s plain text) to keep visible.
  final TextRange focus;

  final TextAlign textAlign;

  /// A cap on the lines shown, on top of what the height allows.
  final int? maxLines;

  /// Null: the ambient [MediaQuery] text scale.
  final TextScaler? textScaler;

  /// When set, a soft rounded mark in this colour sits behind the focus
  /// (the karaoke word) and glides from word to word as it moves.
  final Color? focusHighlight;

  @override
  Widget build(BuildContext context) {
    final scaler = textScaler ?? MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final plain = RichText(
          text: text,
          textAlign: textAlign,
          textDirection: direction,
          textScaler: scaler,
        );
        if (!width.isFinite) return plain;
        final painter = TextPainter(
          text: text,
          textAlign: textAlign,
          textDirection: direction,
          textScaler: scaler,
        )..layout(maxWidth: width);
        try {
          final reduceMotion = MediaQuery.disableAnimationsOf(context);
          final mark = focusHighlight;
          Rect? markRect;
          if (mark != null && focus.isValid && !focus.isCollapsed) {
            final boxes = painter.getBoxesForSelection(
              TextSelection(baseOffset: focus.start, extentOffset: focus.end),
            );
            if (boxes.isNotEmpty) {
              markRect = boxes.first.toRect().inflate(3).translate(0, 0.5);
            }
          }
          final Widget rich = mark == null || markRect == null
              ? plain
              : TweenAnimationBuilder<Rect?>(
                  tween: RectTween(end: markRect),
                  duration: reduceMotion ? Duration.zero : KaMotion.fade,
                  curve: Curves.easeOutCubic,
                  builder: (context, r, child) => CustomPaint(
                    painter: _FocusMarkPainter(r, mark),
                    child: child,
                  ),
                  child: plain,
                );
          final lines = painter.computeLineMetrics();
          if (lines.isEmpty) return rich;
          final lineHeight = lines.first.height;
          var fit = box.maxHeight.isFinite
              ? (box.maxHeight / lineHeight).floor()
              : lines.length;
          if (maxLines != null) fit = math.min(fit, maxLines!);
          final shown = math.max(1, fit);
          if (lines.length <= shown) return rich;

          // The line holding the focus (its start, so a word broken over
          // two lines shows where it begins).
          final focusLine = _lineOf(painter, lines, focus);
          // A line of context above the focus when there's room for it,
          // never scrolling past either end of the sentence.
          final lead = shown >= 3 ? 1 : 0;
          final first = (focusLine - lead).clamp(0, lines.length - shown);
          final top = _lineTop(lines, first);
          final height = shown * lineHeight;
          final fadeTop = first > 0 && focusLine > first;
          final fadeBottom =
              first + shown < lines.length && focusLine < first + shown - 1;
          final reduce = MediaQuery.disableAnimationsOf(context);

          return SizedBox(
            width: width,
            height: height,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) {
                final edge = math.min(0.45, lineHeight * 0.7 / rect.height);
                return LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white.withValues(alpha: fadeTop ? 0 : 1),
                    Colors.white,
                    Colors.white,
                    Colors.white.withValues(alpha: fadeBottom ? 0 : 1),
                  ],
                  stops: [0, edge, 1 - edge, 1],
                ).createShader(rect);
              },
              child: ClipRect(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: top),
                  duration: reduce ? Duration.zero : KaMotion.arrive,
                  curve: Curves.easeOutCubic,
                  builder: (context, offset, child) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        top: -offset,
                        left: 0,
                        right: 0,
                        child: child!,
                      ),
                    ],
                  ),
                  child: rich,
                ),
              ),
            ),
          );
        } finally {
          painter.dispose();
        }
      },
    );
  }

  static double _lineTop(List<LineMetrics> lines, int i) =>
      lines[i].baseline - lines[i].ascent;

  static int _lineOf(
    TextPainter painter,
    List<LineMetrics> lines,
    TextRange focus,
  ) {
    if (!focus.isValid || focus.isCollapsed) return 0;
    final boxes = painter.getBoxesForSelection(
      TextSelection(baseOffset: focus.start, extentOffset: focus.end),
    );
    if (boxes.isEmpty) return 0;
    final y = (boxes.first.top + boxes.first.bottom) / 2;
    for (var i = 0; i < lines.length; i++) {
      if (y < _lineTop(lines, i) + lines[i].height) return i;
    }
    return lines.length - 1;
  }
}

/// The karaoke mark behind the spoken word.
class _FocusMarkPainter extends CustomPainter {
  _FocusMarkPainter(this.rect, this.color);

  final Rect? rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect;
    if (r == null) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(r.height * 0.28)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_FocusMarkPainter old) =>
      old.rect != rect || old.color != color;
}
