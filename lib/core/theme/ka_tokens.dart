import 'package:flutter/material.dart';

import 'ka_theme.dart';

/// Ka-Chaow's design tokens beyond colour: spacing, radii, elevation,
/// motion and the type scale. Colour lives on [KaTheme] (it changes with
/// the identity); everything here is shared by all identities, so a screen
/// built from tokens restyles itself and never drifts from its neighbours.
///
/// Rules of thumb:
///  * Space on the 4pt grid, mostly multiples of 8. Phone gutters are
///    [KaSpace.gutter]; sections breathe [KaSpace.section] apart.
///  * Radii grow with the size of the thing: chips [KaRadius.sm], rows and
///    small cards [KaRadius.md], hero cards [KaRadius.lg], sheets
///    [KaRadius.sheet].
///  * Motion is calm: 150–420 ms, decelerating ([KaMotion.standard]); a
///    small spring ([KaMotion.pop]) only for things that appear under the
///    finger. Always go through [KaMotion.duration] so reduce-motion turns
///    movement off.
abstract final class KaSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double s = 8;
  static const double m = 12;
  static const double l = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 40;

  /// Phone page gutter (narrow phones step down to [l]).
  static const double gutter = 20;

  /// Vertical gap between home sections (a shelf and the next title).
  static const double section = 32;

  /// The gutter for a width: 16 on narrow phones, 20 on phones, 28 on
  /// tablets and desktop.
  static double gutterFor(double width) => width < 360
      ? l
      : width >= 700
      ? 28
      : gutter;
}

abstract final class KaRadius {
  static const double xs = 6;
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 22;
  static const double xl = 28;
  static const double sheet = KaTheme.radiusSheet;
  static const double pill = 999;

  /// Book covers: printed jackets have barely-rounded corners.
  static const double cover = 6;
}

/// Shadow recipes. Dark identities need deeper, wider shadows to read at
/// all; light ones stay barely there.
abstract final class KaShadows {
  /// A resting card (shelf tiles, the continue-reading hero).
  static List<BoxShadow> card(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: ka.isDark ? 0.34 : 0.07),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
  ];

  /// Chrome that floats over content (tab bar, mini-player, glass buttons).
  static List<BoxShadow> float(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: ka.isDark ? 0.42 : 0.12),
      blurRadius: 28,
      offset: const Offset(0, 8),
    ),
  ];

  /// A coloured glow under an accent element (the primary action).
  static List<BoxShadow> glow(Color color, {double strength = 1}) => [
    BoxShadow(
      color: color.withValues(alpha: 0.32 * strength),
      blurRadius: 22,
      offset: const Offset(0, 8),
    ),
  ];
}

/// Durations and curves. [duration] returns zero under reduce motion.
abstract final class KaMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration quick = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 240);
  static const Duration slow = Duration(milliseconds: 340);
  static const Duration page = Duration(milliseconds: 420);

  /// Things settling into place.
  static const Curve standard = Curves.easeOutCubic;

  /// Bigger moves (sheets, the player expanding): quick start, long glide.
  static const Curve emphasized = Cubic(0.2, 0, 0, 1);

  /// Leaving.
  static const Curve exit = Curves.easeInCubic;

  /// A small spring for things popping in under the finger.
  static const Curve pop = Curves.easeOutBack;

  /// Whether the user asked the system to reduce motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [d], or zero under reduce motion.
  static Duration duration(BuildContext context, Duration d) =>
      reduced(context) ? Duration.zero : d;
}

/// The type scale, on top of the two app faces: Fraunces ([KaTheme.display])
/// for editorial titles, Hanken Grotesk ([KaTheme.ui]) for everything else.
/// Sizes follow the iOS text styles so Dynamic Type feels native.
extension KaTypeScale on KaTheme {
  bool get isDark => brightness == Brightness.dark;

  /// Screen titles ("Library", "Good evening").
  TextStyle get largeTitle =>
      display(size: 34).copyWith(height: 1.08, letterSpacing: -0.4);

  /// Hero titles (a book on the continue-reading card, the paywall).
  TextStyle get title1 =>
      display(size: 26).copyWith(height: 1.12, letterSpacing: -0.2);

  /// Section titles ("Continue listening", "Recently added").
  TextStyle get title2 =>
      ui(size: 20, weight: FontWeight.w700).copyWith(letterSpacing: -0.2);

  /// Card titles, sheet titles.
  TextStyle get headline => ui(size: 17, weight: FontWeight.w600);

  TextStyle get body => ui(size: 16).copyWith(height: 1.4);

  TextStyle get callout => ui(size: 15, color: inkMuted).copyWith(height: 1.35);

  TextStyle get subhead => ui(size: 14, weight: FontWeight.w500);

  TextStyle get footnote => ui(size: 13, color: inkMuted);

  TextStyle get caption =>
      ui(size: 12, weight: FontWeight.w500, color: inkMuted);

  /// Small all-caps label over a title ("CONTINUE READING").
  TextStyle eyebrow([Color? color]) => ui(
    size: 11.5,
    weight: FontWeight.w700,
    color: color ?? accent,
  ).copyWith(letterSpacing: 1.2);

  /// Numbers that tick (times, percentages) without jittering.
  TextStyle tabular(TextStyle s) =>
      s.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// The wash behind a pressed / selected row.
  Color get pressWash => ink.withValues(alpha: isDark ? 0.08 : 0.05);

  /// A translucent accent for selected backgrounds.
  Color get accentSoft => accent.withValues(alpha: isDark ? 0.2 : 0.11);

  /// The dim behind sheets and dialogs.
  Color get scrim => Colors.black.withValues(alpha: isDark ? 0.5 : 0.22);
}
