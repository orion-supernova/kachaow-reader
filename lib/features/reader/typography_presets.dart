import '../../models/app_settings.dart';

/// One-tap typography presets: each sets every book-type knob at once
/// (font, size, spacing, indent, weight, margins, justification). The page
/// theme is left alone — paper is a separate, independent choice.
enum TypographyPreset { classic, comfort, compact, largePrint, dyslexia }

/// The book-type knobs a preset (or a reset) writes.
class TypographyValues {
  const TypographyValues({
    required this.font,
    required this.size,
    required this.lineHeight,
    required this.margin,
    required this.letterSpacing,
    required this.wordSpacing,
    required this.paragraphSpacing,
    required this.indent,
    required this.weight,
    required this.justify,
  });

  final ReadingFont font;
  final double size;
  final double lineHeight;
  final double margin;
  final double letterSpacing;
  final double wordSpacing;
  final double paragraphSpacing;
  final BookIndent indent;
  final BookWeight weight;
  final bool justify;

  /// The app's defaults (what "Reset to defaults" restores).
  static final defaults = TypographyValues.of(const AppSettings());

  factory TypographyValues.of(AppSettings s) => TypographyValues(
    font: s.readingFont,
    size: s.bookFontSize,
    lineHeight: s.bookLineHeight,
    margin: s.bookMargin,
    letterSpacing: s.bookLetterSpacing,
    wordSpacing: s.bookWordSpacing,
    paragraphSpacing: s.bookParagraphSpacing,
    indent: s.bookIndent,
    weight: s.bookWeight,
    justify: s.bookJustify,
  );

  AppSettings applyTo(AppSettings s) => s.copyWith(
    readingFont: font,
    bookFontSize: size,
    bookLineHeight: lineHeight,
    bookMargin: margin,
    bookLetterSpacing: letterSpacing,
    bookWordSpacing: wordSpacing,
    bookParagraphSpacing: paragraphSpacing,
    bookIndent: indent,
    bookWeight: weight,
    bookJustify: justify,
  );

  /// Whether [s] carries exactly these values.
  bool matches(AppSettings s) => this == TypographyValues.of(s);

  static bool _near(double a, double b) => (a - b).abs() < 1e-6;

  @override
  bool operator ==(Object other) =>
      other is TypographyValues &&
      other.font == font &&
      _near(other.size, size) &&
      _near(other.lineHeight, lineHeight) &&
      _near(other.margin, margin) &&
      _near(other.letterSpacing, letterSpacing) &&
      _near(other.wordSpacing, wordSpacing) &&
      _near(other.paragraphSpacing, paragraphSpacing) &&
      other.indent == indent &&
      other.weight == weight &&
      other.justify == justify;

  @override
  int get hashCode => Object.hash(font, indent, weight, justify);
}

/// The values of [p].
TypographyValues presetValues(TypographyPreset p) => switch (p) {
  // A printed novel: Literata, justified, book indents and no gap between
  // paragraphs.
  TypographyPreset.classic => const TypographyValues(
    font: ReadingFont.serif,
    size: 19,
    lineHeight: 1.5,
    margin: 28,
    letterSpacing: 0,
    wordSpacing: 0,
    paragraphSpacing: 0,
    indent: BookIndent.book,
    weight: BookWeight.regular,
    justify: true,
  ),
  // Airy and relaxed for long sessions: open leading, a little air
  // between words, ragged right.
  TypographyPreset.comfort => const TypographyValues(
    font: ReadingFont.sourceSerif,
    size: 20,
    lineHeight: 1.75,
    margin: 28,
    letterSpacing: 0.01,
    wordSpacing: 0.05,
    paragraphSpacing: 0.9,
    indent: BookIndent.none,
    weight: BookWeight.regular,
    justify: false,
  ),
  // More words per page: a compact serif, tighter leading, slim margins.
  TypographyPreset.compact => const TypographyValues(
    font: ReadingFont.crimsonPro,
    size: 17,
    lineHeight: 1.35,
    margin: 16,
    letterSpacing: 0,
    wordSpacing: 0,
    paragraphSpacing: 0.3,
    indent: BookIndent.small,
    weight: BookWeight.regular,
    justify: true,
  ),
  // Large, sturdy, highly legible type for low vision.
  TypographyPreset.largePrint => const TypographyValues(
    font: ReadingFont.atkinson,
    size: 28,
    lineHeight: 1.6,
    margin: 20,
    letterSpacing: 0.01,
    wordSpacing: 0.03,
    paragraphSpacing: 0.9,
    indent: BookIndent.none,
    weight: BookWeight.bold,
    justify: false,
  ),
  // The British Dyslexia Association's advice: a clear sans, generous
  // letter, word and line spacing, ragged right (never justified).
  TypographyPreset.dyslexia => const TypographyValues(
    font: ReadingFont.openDyslexic,
    size: 20,
    lineHeight: 1.8,
    margin: 24,
    letterSpacing: 0.05,
    wordSpacing: 0.2,
    paragraphSpacing: 1.2,
    indent: BookIndent.none,
    weight: BookWeight.regular,
    justify: false,
  ),
};

/// [s] with preset [p] applied.
AppSettings applyTypographyPreset(AppSettings s, TypographyPreset p) =>
    presetValues(p).applyTo(s);

/// [s] with every book-type knob back to the app's defaults (the page
/// theme and everything else untouched).
AppSettings resetTypography(AppSettings s) =>
    TypographyValues.defaults.applyTo(s);

/// The preset [s] currently matches exactly, if any.
TypographyPreset? activeTypographyPreset(AppSettings s) {
  for (final p in TypographyPreset.values) {
    if (presetValues(p).matches(s)) return p;
  }
  return null;
}
