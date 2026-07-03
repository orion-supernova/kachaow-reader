import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';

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
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  format.toUpperCase(),
                  style: ka
                      .ui(size: 9, weight: FontWeight.w700)
                      .copyWith(
                        color: onCover.withValues(alpha: 0.6),
                        letterSpacing: 2,
                      ),
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: ka
                      .display(size: 17, weight: FontWeight.w600)
                      .copyWith(color: onCover, height: 1.12),
                ),
                if (author.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka
                        .ui(size: 11)
                        .copyWith(color: onCover.withValues(alpha: 0.75)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
