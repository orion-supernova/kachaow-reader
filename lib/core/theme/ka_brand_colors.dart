import 'package:flutter/painting.dart';

/// Colours the app may not choose: other companies' marks drawn to their
/// own guidelines (the Google sign-in button) and print-exact inks that
/// must not follow the theme (a QR code must stay dark on white to scan).
/// Never use these for the app's own design; that comes from `KaTheme`
/// and `KaPigments`.
abstract final class KaBrandColors {
  /// Google's sign-in button, dark variant.
  static const Color googleDarkFill = Color(0xFF131314);
  static const Color googleDarkStroke = Color(0xFF8E918F);
  static const Color googleDarkText = Color(0xFFE3E3E3);

  /// Google's sign-in button, light variant.
  static const Color googleLightFill = Color(0xFFFFFFFF);
  static const Color googleLightStroke = Color(0xFF747775);
  static const Color googleLightText = Color(0xFF1F1F1F);

  /// The modules of a QR code, on white, in every theme.
  static const Color qrInk = Color(0xFF1A1714);
  static const Color qrPaper = Color(0xFFFFFFFF);

  /// The Google button's label: Roboto Medium 16, as its guidelines ask.
  static TextStyle googleLabel(Color ink) => TextStyle(
    fontFamily: 'Roboto',
    fontFamilyFallback: const ['.SF Pro Text', 'Helvetica Neue'],
    fontWeight: FontWeight.w500,
    fontSize: 16,
    height: 1.25,
    color: ink,
    decoration: TextDecoration.none,
  );
}
