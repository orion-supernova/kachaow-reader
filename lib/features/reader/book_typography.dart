import 'package:flutter/painting.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import 'paged/book_layout.dart';

/// Book-surface type, shared by the paged view, the scrolling view and the
/// guided view so every surface sets the same page.

/// Heading size relative to body text, by level: a chapter title (1) is
/// display-sized, a section (2) clearly larger, and deeper levels sit at
/// body size and lean on weight alone — like a printed book's run-in heads.
double headingScale(int level) => switch (level) {
  <= 1 => 1.45,
  2 => 1.24,
  3 => 1.08,
  _ => 1.0,
};

/// Block quotations are set a touch smaller than body text.
const double kQuoteScale = 0.93;

/// Indent of a block quotation (both sides) and of a wrapped verse line's
/// continuation, in ems of the body size.
const double kQuoteIndentEm = 1.5;
const double kVerseHangEm = 1.5;

TextStyle bookBodyStyle(AppSettings s, {required Color color}) =>
    readingTextStyle(
      s.readingFont,
      size: s.bookFontSize,
      color: color,
      height: s.bookLineHeight,
    );

/// A heading of [level] (1 = biggest). Level 3 and deeper are body-sized
/// but bold, so they never shout over the text they introduce.
TextStyle bookHeadingStyle(
  AppSettings s, {
  required Color color,
  int level = 1,
}) => readingTextStyle(
  s.readingFont,
  size: s.bookFontSize * headingScale(level),
  color: color,
  weight: FontWeight.w700,
  height: level >= 3 ? s.bookLineHeight.clamp(1.25, 1.6) : 1.25,
);

/// Body type for a block quotation.
TextStyle bookQuoteStyle(AppSettings s, {required Color color}) =>
    readingTextStyle(
      s.readingFont,
      size: s.bookFontSize * kQuoteScale,
      color: color,
      height: s.bookLineHeight,
    );

TextAlign bookTextAlign(AppSettings s) =>
    s.bookJustify ? TextAlign.justify : TextAlign.start;

/// The paged view's full typography.
BookTypography bookTypographyFor(AppSettings s, KaTheme ka, TextScaler scaler) {
  final size = s.bookFontSize;
  final em = scaler.scale(size);
  return BookTypography(
    body: bookBodyStyle(s, color: ka.readerInk),
    heading: bookHeadingStyle(s, color: ka.readerInk),
    textAlign: bookTextAlign(s),
    textScaler: scaler,
    paragraphGap: em * 0.7,
    headingGapAbove: em * 1.8,
    headingGapBelow: em * 1.1,
    quoteIndent: em * kQuoteIndentEm,
    verseHang: em * kVerseHangEm,
    sectionGap: bookLineExtent(s, scaler) * 2.2,
    ornament: ka.inkFaint,
    headingLevels: [
      for (var level = 1; level <= 6; level++)
        bookHeadingStyle(s, color: ka.readerInk, level: level),
    ],
    quote: bookQuoteStyle(s, color: ka.readerInk),
  );
}

/// One body line's height in logical pixels.
double bookLineExtent(AppSettings s, TextScaler scaler) =>
    scaler.scale(s.bookFontSize) * s.bookLineHeight;

/// Horizontal list padding on the scrolling surfaces. Their paragraph tiles
/// carry 14px of their own inner padding, so the list supplies the rest of
/// the configured margin.
double bookListInset(AppSettings s) => (s.bookMargin - 14).clamp(0.0, 64.0);
