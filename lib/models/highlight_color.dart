import 'dart:ui';

/// The five highlighter inks a passage can be marked with.
///
/// Stored by index in the `highlights` table (drift `intEnum`), so the order
/// here is part of the schema: append new colours, never reorder.
enum HighlightColor {
  yellow,
  green,
  blue,
  pink,
  purple;

  /// The ink itself — a soft, slightly warm tone that reads as a real
  /// highlighter on paper. Painted under the text at [highlightFillAlpha].
  Color get ink => switch (this) {
    HighlightColor.yellow => const Color(0xFFFFCF40),
    HighlightColor.green => const Color(0xFF7CCB7E),
    HighlightColor.blue => const Color(0xFF5FB0F0),
    HighlightColor.pink => const Color(0xFFF2849E),
    HighlightColor.purple => const Color(0xFFAD8CE6),
  };

  static HighlightColor fromName(String? name) => HighlightColor.values
      .firstWhere((c) => c.name == name, orElse: () => HighlightColor.yellow);
}

/// How strongly a highlight washes the page. Dark paper needs a lighter
/// touch or the wash swallows the (light) text; light paper takes more so
/// the colour still reads as ink rather than a tint.
double highlightFillAlpha(Brightness paper) =>
    paper == Brightness.dark ? 0.34 : 0.42;

/// The wash colour for [color] on paper of [paper] brightness.
Color highlightFill(HighlightColor color, Brightness paper) =>
    color.ink.withValues(alpha: highlightFillAlpha(paper));

/// The solid stroke for underline-style highlights and colour chips:
/// slightly deepened on light paper so a 2px line still holds contrast.
Color highlightStroke(HighlightColor color, Brightness paper) =>
    paper == Brightness.dark
    ? color.ink
    : Color.lerp(color.ink, const Color(0xFF000000), 0.26)!;
