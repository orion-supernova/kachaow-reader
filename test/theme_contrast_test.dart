import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/page_theme.dart';
import 'package:kachaow_reader/models/highlight_color.dart';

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

  pageThemeContrast();
}

/// Page themes (paper and ink of the book surfaces, plus the chrome over
/// them): body ink well past AA, every interface tier AA on paper and
/// surface, the accent legible, and ink still readable under each
/// highlighter wash.
void pageThemeContrast() {
  for (final t in PageTheme.all) {
    group('page theme ${t.id.name}', () {
      test('body ink on paper reads comfortably (≥ 7:1)', () {
        final r = contrastRatio(t.ink, t.paper);
        expect(r, greaterThanOrEqualTo(7), reason: r.toStringAsFixed(2));
      });

      for (final (name, ink) in [
        ('uiInk', t.uiInk),
        ('inkMuted', t.inkMuted),
        ('inkFaint', t.inkFaint),
      ]) {
        for (final (bgName, bg) in [
          ('paper', t.paper),
          ('surface', t.surface),
          ('surfaceRaised', t.surfaceRaised),
        ]) {
          test('$name on $bgName meets AA (4.5:1)', () {
            final r = contrastRatio(ink, bg);
            expect(
              r,
              greaterThanOrEqualTo(4.5),
              reason: '$name on $bgName is ${r.toStringAsFixed(2)}:1',
            );
          });
        }
      }

      test('the tiers stay ordered on the surface', () {
        expect(
          contrastRatio(t.uiInk, t.surface),
          greaterThan(contrastRatio(t.inkMuted, t.surface)),
        );
        expect(
          contrastRatio(t.inkMuted, t.surface),
          greaterThan(contrastRatio(t.inkFaint, t.surface)),
        );
      });

      test('the accent stands out from the paper (≥ 3:1)', () {
        for (final base in [KaTheme.obsidian, KaTheme.atelier]) {
          final accent = t.applyTo(base).accent;
          final r = contrastRatio(accent, t.paper);
          expect(r, greaterThanOrEqualTo(3), reason: r.toStringAsFixed(2));
        }
      });

      for (final color in HighlightColor.values) {
        test('ink stays readable on a ${color.name} highlight', () {
          final wash = Color.alphaBlend(
            highlightFill(color, t.brightness),
            t.paper,
          );
          final r = contrastRatio(t.ink, wash);
          expect(
            r,
            greaterThanOrEqualTo(4.5),
            reason: '${color.name}: ${r.toStringAsFixed(2)}:1',
          );
        });
      }

      test('the ghost context ink is quieter than the body ink', () {
        expect(
          contrastRatio(t.ghost, t.paper),
          lessThan(contrastRatio(t.ink, t.paper)),
        );
        expect(contrastRatio(t.ghost, t.paper), greaterThan(1.3));
      });
    });
  }
}
