import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';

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

/// First-line indent, in ems of the body size.
double bookIndentEm(BookIndent indent) => switch (indent) {
  BookIndent.none => 0,
  BookIndent.small => 1.0,
  BookIndent.book => 1.6,
};

/// Body weight for each setting.
FontWeight bookBodyWeight(BookWeight w) => switch (w) {
  BookWeight.light => FontWeight.w300,
  BookWeight.regular => FontWeight.w400,
  BookWeight.bold => FontWeight.w500,
};

/// Heading weight: bold, a notch heavier when the body is.
FontWeight bookHeadingWeight(BookWeight w) =>
    w == BookWeight.bold ? FontWeight.w800 : FontWeight.w700;

/// [AppSettings.bookFontSize] within the supported range.
double bookFontSizeOf(AppSettings s) =>
    s.bookFontSize.clamp(kMinBookFontSize, kMaxBookFontSize);

TextStyle _bookStyle(
  AppSettings s, {
  required Color color,
  required double size,
  required FontWeight weight,
  required double height,
}) => readingTextStyle(
  s.readingFont,
  size: size,
  color: color,
  weight: weight,
  height: height,
  // Spacing is in ems of the body size, so it scales with the text. Zero
  // is spelled out: a null would let a scrolling surface's ambient text
  // style (the theme's body tracking) leak in, and its lines would wrap
  // differently from the same page's.
  letterSpacing: s.bookLetterSpacing * bookFontSizeOf(s),
  wordSpacing: s.bookWordSpacing * bookFontSizeOf(s),
);

TextStyle bookBodyStyle(AppSettings s, {required Color color}) => _bookStyle(
  s,
  color: color,
  size: bookFontSizeOf(s),
  weight: bookBodyWeight(s.bookWeight),
  height: s.bookLineHeight,
);

/// A heading of [level] (1 = biggest). Level 3 and deeper are body-sized
/// but bold, so they never shout over the text they introduce.
TextStyle bookHeadingStyle(
  AppSettings s, {
  required Color color,
  int level = 1,
}) => _bookStyle(
  s,
  color: color,
  size: bookFontSizeOf(s) * headingScale(level),
  weight: bookHeadingWeight(s.bookWeight),
  height: level >= 3 ? s.bookLineHeight.clamp(1.25, 1.6) : 1.25,
);

/// Body type for a block quotation.
TextStyle bookQuoteStyle(AppSettings s, {required Color color}) => _bookStyle(
  s,
  color: color,
  size: bookFontSizeOf(s) * kQuoteScale,
  weight: bookBodyWeight(s.bookWeight),
  height: s.bookLineHeight,
);

TextAlign bookTextAlign(AppSettings s) =>
    s.bookJustify ? TextAlign.justify : TextAlign.start;

/// Whether [slice] takes the first-line indent, as a printed book sets it:
/// plain body paragraphs only — never the book's first paragraph, never
/// right after a heading or a scene break, never a heading, quotation,
/// centred line or verse.
bool bookParagraphIndents(ParagraphSlice slice, List<Token> tokens) {
  if (slice.isHeading ||
      slice.isBlockquote ||
      slice.isCentered ||
      slice.hasLineBreaks ||
      slice.sectionBreakBefore) {
    return false;
  }
  final prev = slice.startToken - 1;
  if (prev < 0 || prev >= tokens.length) return false;
  return !tokens[prev].isHeading;
}

/// The first-line indent of [slice] in logical pixels (0 when none).
double bookFirstLineIndent(
  ParagraphSlice slice,
  List<Token> tokens,
  AppSettings s,
  TextScaler scaler,
) {
  final em = bookIndentEm(s.bookIndent);
  if (em == 0 || !bookParagraphIndents(slice, tokens)) return 0;
  return scaler.scale(bookFontSizeOf(s)) * em;
}

/// The paged view's full typography.
BookTypography bookTypographyFor(AppSettings s, KaTheme ka, TextScaler scaler) {
  final size = bookFontSizeOf(s);
  final em = scaler.scale(size);
  return BookTypography(
    body: bookBodyStyle(s, color: ka.readerInk),
    heading: bookHeadingStyle(s, color: ka.readerInk),
    textAlign: bookTextAlign(s),
    textScaler: scaler,
    paragraphGap: em * s.bookParagraphSpacing,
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
    firstLineIndent: em * bookIndentEm(s.bookIndent),
    hyphenate: bookHyphenates(s),
  );
}

/// One body line's height in logical pixels.
double bookLineExtent(AppSettings s, TextScaler scaler) =>
    scaler.scale(bookFontSizeOf(s) * readingFontScale(s.readingFont)) *
    s.bookLineHeight;

/// Horizontal list padding on the scrolling surfaces. Their paragraph tiles
/// carry 14px of their own inner padding, so the list supplies the rest of
/// the configured margin.
double bookListInset(AppSettings s) => (s.bookMargin - 14).clamp(0.0, 64.0);

/// The scrolling surfaces' paragraph-tile margin (top and bottom each),
/// following the paragraph-spacing setting: the default spacing keeps the
/// tiles' original 6px, none closes them up, the widest opens them out.
double bookTileBase(AppSettings s) =>
    6.0 * (s.bookParagraphSpacing / kDefaultParagraphSpacing);

/// The header and footer bands of a book page: the running head and the
/// folio live in them, and the text block sits between. The scrolling
/// surfaces keep the same bands (the head fading the text away under it),
/// so a line read at the top of a page sits at the same height in a scroll.
const double kBookHeaderBand = 44.0;
const double kBookFooterBand = 40.0;

/// The side margin of a page [width] wide: the configured margin, opened
/// out to keep a comfortable measure (~70 characters) on wide screens,
/// and never under a notch or rounded corner ([insets] are the surface's
/// safe-area insets). A spread's pages keep a little more at the gutter.
/// Every book surface sets its text with this margin, so switching
/// between them never re-wraps a line.
double bookPageMargin(
  AppSettings s,
  double width, {
  bool spread = false,
  EdgeInsets insets = EdgeInsets.zero,
}) {
  final maxText = s.bookFontSize * 36;
  final minMargin = spread ? math.max(s.bookMargin, 36.0) : s.bookMargin;
  final safe = math.max(insets.left, insets.right);
  return math.max(
    math.max(minMargin, (width - maxText) / 2),
    safe > 0 ? safe + 8 : 0,
  );
}
