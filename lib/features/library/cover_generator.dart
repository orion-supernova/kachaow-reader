import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import 'format_label.dart';

/// A generated cover for books without an embedded image: a deterministic
/// two-tone gradient (seeded per book) with the title set in the display
/// face. Deliberately restrained so the library reads as one shelf.
class GeneratedCover extends StatelessWidget {
  const GeneratedCover({
    super.key,
    required this.title,
    required this.author,
    required this.seed,
    required this.format,
  });

  final String title;
  final String author;
  final int seed;
  final String format;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rng = math.Random(seed);
    final hue = rng.nextDouble() * 360;
    final base = HSLColor.fromAHSL(
      1,
      hue,
      ka.brightness == Brightness.dark ? 0.32 : 0.42,
      ka.brightness == Brightness.dark ? 0.24 : 0.68,
    ).toColor();
    final base2 = HSLColor.fromAHSL(
      1,
      (hue + 28) % 360,
      0.30,
      ka.brightness == Brightness.dark ? 0.16 : 0.58,
    ).toColor();

    final onCover = ka.brightness == Brightness.dark
        ? Colors.white
        : const Color(0xFF20201C);

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, base2],
        ),
      ),
      child: Stack(
        children: [
          // Hairline rule near the top, like a printed spine label.
          Positioned(
            left: 14,
            right: 14,
            top: 16,
            child: Container(height: 1, color: onCover.withValues(alpha: 0.35)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 26, 14, 14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final labelStyle = ka
                    .ui(size: 9, weight: FontWeight.w700)
                    .copyWith(
                      color: onCover.withValues(alpha: 0.6),
                      letterSpacing: 2,
                    );
                final titleStyle = ka
                    .display(size: 17, weight: FontWeight.w600)
                    .copyWith(color: onCover, height: 1.12);
                final authorStyle = ka
                    .ui(size: 11)
                    .copyWith(color: onCover.withValues(alpha: 0.75));

                // The same cover is drawn at grid-thumbnail and detail-screen
                // sizes, so the title's line budget has to come from the box
                // rather than a constant: four lines of display type plus the
                // label and byline are taller than a thumbnail.
                final base = DefaultTextStyle.of(context).style;
                final scaler = MediaQuery.textScalerOf(context);
                double lineHeight(TextStyle style) {
                  final merged = base.merge(style);
                  return scaler.scale(merged.fontSize ?? 14) *
                      (merged.height ?? 1.2);
                }

                final titleLine = lineHeight(titleStyle);
                final spent =
                    lineHeight(labelStyle) +
                    (author.isEmpty ? 0 : 6 + lineHeight(authorStyle));
                final titleLines = constraints.maxHeight.isFinite
                    ? ((constraints.maxHeight - spent) / titleLine)
                          .floor()
                          .clamp(1, 4)
                    : 4;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(formatLabel(format), style: labelStyle),
                    const Spacer(),
                    // Flexible as well as the line budget: rounding in the
                    // measurement above should never be able to assert.
                    Flexible(
                      child: Text(
                        title,
                        maxLines: titleLines,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    ),
                    if (author.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: authorStyle,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
