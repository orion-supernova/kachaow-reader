import 'package:flutter/painting.dart';

import 'ka_theme.dart';

/// The type set on generated book jackets: the title in the display face,
/// the author in spaced interface capitals. Sizes come from the jacket's
/// own fitting (a title shrinks until its longest word fits), so these take
/// the size; everything else about the face is decided here.
abstract final class KaCoverType {
  /// A jacket's title at [size].
  static TextStyle title(double size, Color color) => TextStyle(
    fontFamily: kDisplayFamily,
    fontSize: size,
    fontWeight: FontWeight.w600,
    height: 1.08,
    letterSpacing: -size * 0.01,
    color: color,
  );

  /// A jacket's author line at [size] (pass it already in capitals).
  static TextStyle author(double size, Color color) => TextStyle(
    fontFamily: kUiFamily,
    fontSize: size,
    fontWeight: FontWeight.w700,
    letterSpacing: size * 0.14,
    height: 1.1,
    color: color.withValues(alpha: 0.82),
  );
}
