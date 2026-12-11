import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';

/// The Speed stage's light: a soft pool of brightness centred on the
/// reticle, a faint warmth of the accent at its core, and (on dark
/// canvases) the corners settling into shadow — a spotlight that draws the eye to the one place
/// words appear, so the rest of the screen falls away.
///
/// It is static (painted once, behind the word, in its own layer), never
/// changes the word's own contrast (the word sits on the brightest part),
/// and takes no touch. It spans the whole screen (edge to edge, under the
/// system bars) and centres the pool on the safe area, where the word is.
class SpeedStageLight extends StatelessWidget {
  const SpeedStageLight({super.key, required this.axisFraction});

  /// Where the reticle sits across the stage (0 – 1).
  final double axisFraction;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _StageLightPainter(
            insets: MediaQuery.paddingOf(context),
            dark: ka.isDark,
            ink: ka.readerInk,
            accent: ka.accent,
            axisFraction: axisFraction,
          ),
        ),
      ),
    );
  }
}

class _StageLightPainter extends CustomPainter {
  _StageLightPainter({
    required this.insets,
    required this.dark,
    required this.ink,
    required this.accent,
    required this.axisFraction,
  });

  final EdgeInsets insets;
  final bool dark;
  final Color ink;
  final Color accent;
  final double axisFraction;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final safe = insets.deflateRect(rect);
    final center = Offset(
      safe.left + safe.width * axisFraction,
      safe.center.dy,
    );

    // Corners into shadow (dark canvases only: on paper a darkened edge
    // reads as grime, and the title line's paper scrim would band
    // against it).
    if (dark)
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment(
              center.dx / size.width * 2 - 1,
              center.dy / size.height * 2 - 1,
            ),
            radius: 1.05,
            colors: [
              Colors.black.withValues(alpha: 0),
              Colors.black.withValues(alpha: 0),
              Colors.black.withValues(alpha: 0.22),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(rect),
      );

    // The pool of light around the reticle: a wide ellipse, the shape of
    // a line of text.
    final w = size.width * 0.95;
    final h = (size.height * 0.34).clamp(120.0, 300.0);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(1, h / w);
    canvas.translate(-center.dx, -center.dy);
    final round = Rect.fromCircle(center: center, radius: w / 2);
    final lift = dark ? ink : Colors.white;
    canvas.drawCircle(
      center,
      w / 2,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Color.alphaBlend(
              accent.withValues(alpha: dark ? 0.05 : 0.025),
              lift.withValues(alpha: dark ? 0.05 : 0.6),
            ),
            lift.withValues(alpha: dark ? 0.025 : 0.3),
            lift.withValues(alpha: 0),
          ],
          stops: const [0, 0.4, 1],
        ).createShader(round),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StageLightPainter old) =>
      old.insets != insets ||
      old.dark != dark ||
      old.ink != ink ||
      old.accent != accent ||
      old.axisFraction != axisFraction;
}

/// While Speed plays with its chrome away, the book's progress as one
/// hairline along the bottom edge: enough to feel the distance travelled
/// without reading a number. Fades in only while [visible].
class StageProgressLine extends StatelessWidget {
  const StageProgressLine({
    super.key,
    required this.position,
    required this.length,
    required this.visible,
  });

  final ValueListenable<int> position;
  final int length;
  final bool visible;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: KaMotion.duration(
            context,
            visible ? KaMotion.page : KaMotion.quick,
          ),
          curve: KaMotion.standard,
          child: ValueListenableBuilder<int>(
            valueListenable: position,
            builder: (context, i, _) {
              final f = length < 2 ? 0.0 : (i / (length - 1)).clamp(0.0, 1.0);
              return SizedBox(
                height: 2,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: ka.readerInk.withValues(alpha: 0.08),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: f,
                      heightFactor: 1,
                      child: ColoredBox(
                        color: ka.accent.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
