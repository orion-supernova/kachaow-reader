import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';

/// WCAG 2.x contrast ratio between two opaque colors.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  const themes = [KaTheme.obsidian, KaTheme.atelier, KaTheme.velocity];

  for (final ka in themes) {
    group('${ka.id.name} text contrast', () {
      final backgrounds = {'canvas': ka.canvas, 'surface': ka.surface};
      final inks = {'inkMuted': ka.inkMuted, 'inkFaint': ka.inkFaint};

      for (final ink in inks.entries) {
        for (final bg in backgrounds.entries) {
          test('${ink.key} on ${bg.key} meets AA (4.5:1)', () {
            final ratio = contrastRatio(ink.value, bg.value);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  '${ink.key} on ${bg.key} is ${ratio.toStringAsFixed(2)}:1',
            );
          });
        }
      }

      test('the tiers stay ordered: ink > inkMuted > inkFaint', () {
        final ink = contrastRatio(ka.ink, ka.surface);
        final muted = contrastRatio(ka.inkMuted, ka.surface);
        final faint = contrastRatio(ka.inkFaint, ka.surface);
        expect(ink, greaterThan(muted));
        expect(muted, greaterThan(faint));
      });
    });
  }
}
