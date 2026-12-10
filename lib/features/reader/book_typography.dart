import 'package:flutter/painting.dart';

import '../../core/theme/ka_theme.dart';
import '../../models/app_settings.dart';
import 'paged/book_layout.dart';

/// Book-surface type, shared by the paged view, the scrolling view and the
/// guided view so every surface sets the same page.

TextStyle bookBodyStyle(AppSettings s, {required Color color}) =>
    readingTextStyle(
      s.readingFont,
      size: s.bookFontSize,
      color: color,
      height: s.bookLineHeight,
    );

TextStyle bookHeadingStyle(AppSettings s, {required Color color}) =>
    readingTextStyle(
      s.readingFont,
      size: s.bookFontSize * 1.4,
      color: color,
      weight: FontWeight.w700,
      height: 1.25,
    );

TextAlign bookTextAlign(AppSettings s) =>
    s.bookJustify ? TextAlign.justify : TextAlign.start;

/// The paged view's full typography.
BookTypography bookTypographyFor(AppSettings s, KaTheme ka, TextScaler scaler) {
  final size = s.bookFontSize;
  return BookTypography(
    body: bookBodyStyle(s, color: ka.readerInk),
    heading: bookHeadingStyle(s, color: ka.readerInk),
    textAlign: bookTextAlign(s),
    textScaler: scaler,
    paragraphGap: scaler.scale(size) * 0.7,
    headingGapAbove: scaler.scale(size) * 1.8,
    headingGapBelow: scaler.scale(size) * 1.1,
  );
}

/// One body line's height in logical pixels.
double bookLineExtent(AppSettings s, TextScaler scaler) =>
    scaler.scale(s.bookFontSize) * s.bookLineHeight;

/// Horizontal list padding on the scrolling surfaces. Their paragraph tiles
/// carry 14px of their own inner padding, so the list supplies the rest of
/// the configured margin.
double bookListInset(AppSettings s) => (s.bookMargin - 14).clamp(0.0, 64.0);
