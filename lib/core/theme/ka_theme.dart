import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../../models/app_settings.dart';
import '../constants.dart';

/// Bundled font family names (see pubspec `fonts:`).
const String kDisplayFamily = 'Fraunces';
const String kUiFamily = 'Hanken Grotesk';
const String kSerifFamily = 'Literata';
const String kMonoFamily = 'Space Mono';

/// The design tokens shared by all three visual identities. Components
/// speak only this vocabulary; identities differ purely in token values
/// (plus a few chrome flags), so switching themes restyles everything.
class KaTheme extends ThemeExtension<KaTheme> {
  const KaTheme({
    required this.id,
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.accent,
    required this.hairline,
    required this.readerCanvas,
    required this.readerInk,
    required this.ghostInk,
    required this.grainOpacity,
    required this.letterpressRules,
    required this.velocityChrome,
  });

  final KaThemeId id;
  final Brightness brightness;

  /// App background.
  final Color canvas;

  /// Card / tile background.
  final Color surface;

  /// Elevated surface (sheets, dialogs).
  final Color surfaceRaised;

  /// Primary, secondary, tertiary text. Even the faintest tier carries
  /// real information (captions, units, section labels), so [inkMuted] and
  /// [inkFaint] both hold WCAG AA (≥ 4.5:1) on [canvas] and [surface] in
  /// every identity — `test/theme_contrast_test.dart` guards it. Hierarchy
  /// comes from the step between tiers, not from dropping below legibility.
  final Color ink;
  final Color inkMuted;
  final Color inkFaint;

  /// The one saturated color (ORP red family).
  final Color accent;

  /// Rules, borders, dividers.
  final Color hairline;

  /// The reading surface — deliberately calm in every identity.
  final Color readerCanvas;
  final Color readerInk;

  /// Dimmed context text on the reading surface.
  final Color ghostInk;

  /// Film-grain overlay strength on non-reading surfaces (0 = off).
  final double grainOpacity;

  /// Atelier: hairline letterpress-style rules on cards.
  final bool letterpressRules;

  /// Velocity: speedometer-styled WPM chrome, tabular numerals.
  final bool velocityChrome;

  static const obsidian = KaTheme(
    id: KaThemeId.obsidian,
    brightness: Brightness.dark,
    canvas: Color(0xFF101014),
    surface: Color(0xFF17171D),
    surfaceRaised: Color(0xFF1E1E26),
    ink: Color(0xFFF2EEE6),
    inkMuted: Color(0xFFA8A399),
    inkFaint: Color(0xFF8B877E),
    accent: kOrpRed,
    hairline: Color(0xFF2A2A33),
    readerCanvas: Color(0xFF0D0D11),
    readerInk: Color(0xFFF2EEE6),
    ghostInk: Color(0xFF4A4842),
    grainOpacity: 0.05,
    letterpressRules: false,
    velocityChrome: false,
  );

  static const atelier = KaTheme(
    id: KaThemeId.atelier,
    brightness: Brightness.light,
    canvas: Color(0xFFF7F2E9),
    surface: Color(0xFFFDFAF3),
    surfaceRaised: Color(0xFFFFFDF8),
    ink: Color(0xFF1F1B16),
    inkMuted: Color(0xFF5F584E),
    inkFaint: Color(0xFF736B5E),
    accent: Color(0xFFC93030),
    hairline: Color(0xFFDDD4C3),
    readerCanvas: Color(0xFFF9F5EC),
    readerInk: Color(0xFF211D17),
    ghostInk: Color(0xFFC4BBA9),
    grainOpacity: 0.0,
    letterpressRules: true,
    velocityChrome: false,
  );

  static const velocity = KaTheme(
    id: KaThemeId.velocity,
    brightness: Brightness.dark,
    canvas: Color(0xFF0C0E11),
    surface: Color(0xFF13161B),
    surfaceRaised: Color(0xFF1A1E25),
    ink: Color(0xFFE8ECF1),
    inkMuted: Color(0xFF9CA5B2),
    inkFaint: Color(0xFF7F8896),
    accent: kOrpRed,
    hairline: Color(0xFF232933),
    readerCanvas: Color(0xFF0A0C0F),
    readerInk: Color(0xFFE8ECF1),
    ghostInk: Color(0xFF3B424D),
    grainOpacity: 0.0,
    letterpressRules: false,
    velocityChrome: true,
  );

  /// Corner-radius scale. Consts (not extension fields) — they never lerp.
  static const double radiusCard = 14;
  static const double radiusGroup = 14;
  static const double radiusSheet = 26;
  static const double radiusPill = 30;

  /// A faint ink wash for recessed controls (search fields, tracks).
  Color get fill => brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.black.withValues(alpha: 0.055);

  static KaTheme of(BuildContext context) =>
      Theme.of(context).extension<KaTheme>()!;

  static KaTheme forId(KaThemeId id) => switch (id) {
    KaThemeId.obsidian => obsidian,
    KaThemeId.atelier => atelier,
    KaThemeId.velocity => velocity,
  };

  /// Display (titles) and UI text styles. Fraunces + Hanken Grotesk are
  /// the app-wide pairing; reading fonts are a separate user setting.
  TextStyle display({double size = 28, FontWeight weight = FontWeight.w600}) =>
      TextStyle(
        fontFamily: kDisplayFamily,
        fontSize: size,
        fontWeight: weight,
        color: ink,
        height: 1.15,
      );

  TextStyle ui({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: kUiFamily,
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
  );

  TextStyle mono({double size = 13, Color? color}) => TextStyle(
    fontFamily: kMonoFamily,
    fontSize: size,
    color: color ?? inkMuted,
    fontWeight: FontWeight.w400,
  );

  @override
  KaTheme copyWith() => this;

  @override
  KaTheme lerp(KaTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// Resolves the user's reading-font choice to a TextStyle for the RSVP
/// word display and cruise mode.
TextStyle readingTextStyle(
  ReadingFont font, {
  required double size,
  required Color color,
  FontWeight weight = FontWeight.w400,
  FontStyle style = FontStyle.normal,
  double height = 1.4,
}) {
  final family = switch (font) {
    ReadingFont.serif => kSerifFamily,
    ReadingFont.sans => kUiFamily,
    ReadingFont.openDyslexic => 'OpenDyslexic',
  };
  return TextStyle(
    fontFamily: family,
    fontSize: size,
    color: color,
    fontWeight: weight,
    fontStyle: style,
    height: height,
  );
}

/// Builds the Material ThemeData for an identity, with [KaTheme] attached
/// as an extension. Material widgets pick up sensible colors; custom
/// widgets read the extension directly.
ThemeData buildThemeData(KaTheme ka) {
  final colorScheme = ColorScheme(
    brightness: ka.brightness,
    primary: ka.accent,
    onPrimary: Colors.white,
    secondary: ka.inkMuted,
    onSecondary: ka.canvas,
    error: ka.accent,
    onError: Colors.white,
    surface: ka.surface,
    onSurface: ka.ink,
    surfaceContainerHighest: ka.surfaceRaised,
    outline: ka.hairline,
  );

  final baseText =
      (ka.brightness == Brightness.dark
              ? Typography.material2021().white
              : Typography.material2021().black)
          .apply(
            fontFamily: kUiFamily,
            bodyColor: ka.ink,
            displayColor: ka.ink,
          );

  return ThemeData(
    useMaterial3: true,
    brightness: ka.brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: ka.canvas,
    canvasColor: ka.canvas,
    dividerColor: ka.hairline,
    textTheme: baseText,
    // No ink ripples anywhere: the kit's controls answer a touch by easing
    // down instead (KaPressable), and stock widgets that remain stay calm.
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    highlightColor: Colors.transparent,
    hoverColor: ka.ink.withValues(alpha: 0.05),
    focusColor: ka.accent.withValues(alpha: 0.14),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
      },
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ka.accent,
      selectionColor: ka.accent.withValues(alpha: 0.25),
      selectionHandleColor: ka.accent,
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      decoration: BoxDecoration(
        color: ka.ink.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: TextStyle(
        fontFamily: kUiFamily,
        fontSize: 12,
        color: ka.canvas,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ka.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ka.hairline, width: 0.6),
      ),
      textStyle: TextStyle(fontFamily: kUiFamily, fontSize: 15, color: ka.ink),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(5),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(ka.inkFaint.withValues(alpha: 0.4)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: ka.accent,
      linearTrackColor: ka.fill,
      circularTrackColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ka.fill,
      hintStyle: TextStyle(fontFamily: kUiFamily, color: ka.inkFaint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: ka.accent.withValues(alpha: 0.6)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: ka.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: kDisplayFamily,
        fontSize: 22,
        fontWeight: FontWeight.w600,
        color: ka.ink,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: ka.accent,
      inactiveTrackColor: ka.hairline,
      thumbColor: ka.accent,
      overlayColor: ka.accent.withValues(alpha: 0.12),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? Colors.white : ka.inkMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? ka.accent : ka.hairline,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ka.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: ka.surfaceRaised,
      surfaceTintColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ka.surfaceRaised,
      contentTextStyle: TextStyle(color: ka.ink),
      behavior: SnackBarBehavior.floating,
    ),
    extensions: [ka],
  );
}

/// Irlen tint overlay colors (composited above the whole app).
Color? irlenOverlayColor(IrlenTint tint) => switch (tint) {
  IrlenTint.off => null,
  IrlenTint.peach => const Color(0x24FF9E70),
  IrlenTint.mint => const Color(0x2470E0A0),
  IrlenTint.parchment => const Color(0x26E8C878),
};

/// Scrolling that feels native everywhere: rubber-band bounce instead of
/// Android's glow, mouse and trackpad drags allowed, slim scrollbars on
/// desktop only.
class KaScrollBehavior extends MaterialScrollBehavior {
  const KaScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;
}
