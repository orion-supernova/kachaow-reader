import 'package:flutter/material.dart';

import '../theme/ka_pigments.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_ink.dart';

/// A person's (or a club's) mark, set like a monogram on a bookplate: the
/// initials in the display face, in ink, inside a fine ring of their own
/// pigment, on the page's paper. No filled disc. The same person gets the
/// same pigment everywhere ([seed] picks it); [color] sets it outright.
///
/// [highlight] thickens the ring and puts the pivot dot at its foot ("you").
class KaMonogram extends StatelessWidget {
  const KaMonogram({
    super.key,
    required this.text,
    this.seed,
    this.color,
    this.size = 40,
    this.highlight = false,
    this.paper,
  });

  /// The initials ("AK"), or a single emoji.
  final String text;

  /// Picks a pigment from [KaPigments.monograms], stably.
  final String? seed;
  final Color? color;
  final double size;
  final bool highlight;

  /// The disc's fill; the canvas by default, so the mark sits on any row.
  final Color? paper;

  /// The pigment for [seed].
  static Color pigmentFor(String seed) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    return KaPigments.monograms[h % KaPigments.monograms.length];
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final ring = color ?? (seed != null ? pigmentFor(seed!) : ka.inkMuted);
    final emoji = text.runes.isNotEmpty && text.runes.first > 0x2000;
    final style = emoji
        ? ka.ui(size: size * 0.46)
        : ka
              .display(size: size * 0.4, weight: FontWeight.w500)
              .copyWith(height: 1, letterSpacing: size * 0.01);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Container(
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: paper ?? ka.canvas,
                border: Border.all(
                  color: ring,
                  width: highlight ? KaRules.heavy : KaRules.rule,
                ),
              ),
              child: Padding(
                padding: EdgeInsets.only(top: emoji ? 0 : size * 0.04),
                child: Text(
                  text,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: style.copyWith(
                    color: ka.ink,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
            if (highlight)
              Positioned(
                bottom: -KaRules.dot / 2,
                child: KaPivotDot(size: KaRules.dot * (size < 30 ? 0.7 : 1)),
              ),
          ],
        ),
      ),
    );
  }
}
