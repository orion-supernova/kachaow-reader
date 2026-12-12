import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../../models/app_settings.dart';
import '../constants.dart';
import 'ka_skin.dart';
import 'ka_style.dart';
import 'styles/styles.dart';

/// Bundled font family names (see pubspec `fonts:`).
const String kDisplayFamily = 'Fraunces';
const String kUiFamily = 'Hanken Grotesk';
const String kSerifFamily = 'Literata';
const String kMonoFamily = 'Space Mono';

/// The design tokens shared by all three visual identities. Components
/// speak only this vocabulary; identities differ purely in token values
/// (plus a few chrome flags), so switching themes restyles everything.
///
/// It also carries the app [style] ([KaStyleData]): shape, depth,
/// navigation, type pairing and motion, orthogonal to the palette. The
/// type scale ([display], [ui], [serif], `label()`) follows the style's
/// type tokens and every shared component asks [skin] for its face.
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
    this.style = KaStyles.fallback,
  });

  final KaThemeId id;

  /// The app style this palette is worn in.
  final KaStyleData style;

  /// The active style's component faces.
  KaSkin get skin => style.skin;

  /// The active style's tokens.
  KaStyleTokens get tokens => style.tokens;

  /// This palette in [style].
  KaTheme withStyle(KaStyleData style) =>
      identical(style, this.style) ? this : copyWith(style: style);

  /// The palette [id] in the style [style].
  static KaTheme resolve(KaThemeId id, KaStyle style) =>
      forId(id).withStyle(KaStyles.of(style));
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

  /// Strength of the paper / ink grain ([KaPaper]) on non-reading
  /// surfaces, 0 – 1 (0 = off). The texture itself is tuned per brightness
  /// in `ka_paper.dart`; this only scales it.
  final double grainOpacity;

  /// Atelier: hairline letterpress-style rules on cards.
  final bool letterpressRules;

  /// Velocity: speedometer-styled WPM chrome, tabular numerals.
  final bool velocityChrome;

  /// Ink: deep, warm blacks (never blue), cream type, the ORP red. The
  /// grain token puts a faint pigment texture on every non-reading page.
  static const obsidian = KaTheme(
    id: KaThemeId.obsidian,
    brightness: Brightness.dark,
    canvas: Color(0xFF13110E),
    surface: Color(0xFF1B1814),
    surfaceRaised: Color(0xFF231F1A),
    ink: Color(0xFFF3ECDF),
    inkMuted: Color(0xFFB3AA9A),
    inkFaint: Color(0xFF989080),
    accent: kOrpRed,
    hairline: Color(0xFF3A332B),
    readerCanvas: Color(0xFF0D0D11),
    readerInk: Color(0xFFF2EEE6),
    ghostInk: Color(0xFF4A4842),
    grainOpacity: 0.55,
    letterpressRules: false,
    velocityChrome: false,
  );

  /// Paper: warm book stock with fibre, near-black ink, a deeper red.
  static const atelier = KaTheme(
    id: KaThemeId.atelier,
    brightness: Brightness.light,
    canvas: Color(0xFFF3EDE1),
    surface: Color(0xFFF9F5EC),
    surfaceRaised: Color(0xFFFDFAF3),
    ink: Color(0xFF1B1712),
    inkMuted: Color(0xFF574F44),
    inkFaint: Color(0xFF665D51),
    accent: Color(0xFFBE312C),
    hairline: Color(0xFFD3C7B2),
    readerCanvas: Color(0xFFF9F5EC),
    readerInk: Color(0xFF211D17),
    ghostInk: Color(0xFFC4BBA9),
    grainOpacity: 0.6,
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
    grainOpacity: 0.4,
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

  /// The accent as a solid fill under white text (primary buttons,
  /// selected chips): the accent itself where white on it already reaches
  /// WCAG AA (4.5:1), else the same red a shade deeper until it does. The
  /// ORP red on the dark identities sits just under AA with white text.
  Color get accentFill => accentFillFor(accent);

  static final Map<Color, Color> _fills = {};

  /// [accentFill] for any accent (page themes may override the accent).
  static Color accentFillFor(Color accent) => _fills.putIfAbsent(accent, () {
    double ratio(Color c) => 1.05 / (c.computeLuminance() + 0.05);
    var hsl = HSLColor.fromColor(accent);
    while (ratio(hsl.toColor()) < 4.5 && hsl.lightness > 0.05) {
      hsl = hsl.withLightness(hsl.lightness - 0.005);
    }
    return hsl.toColor();
  });

  static KaTheme of(BuildContext context) =>
      Theme.of(context).extension<KaTheme>()!;

  static KaTheme forId(KaThemeId id) => switch (id) {
    KaThemeId.obsidian => obsidian,
    KaThemeId.atelier => atelier,
    KaThemeId.velocity => velocity,
  };

  /// Display (titles) and UI text styles. Fraunces + Hanken Grotesk are
  /// the app-wide pairing; reading fonts are a separate user setting.
  ///
  /// Fraunces is a variable face with an optical-size axis: display type
  /// is cut at a larger optical size than it is set ([size] × 1.5, up to
  /// the face's 144), so titles get the fine hairlines and tight
  /// apertures of a printed headline instead of text-size sturdiness.
  /// A style with another display face sets its own optical size
  /// (`KaTypeTokens.displayOpsz`).
  ///
  /// The family and its axes come from the style's type tokens: Lamplit
  /// sets Fraunces with its SOFT axis up (rounded terminals), Letterpress
  /// keeps the sharp cut.
  TextStyle display({double size = 28, FontWeight weight = FontWeight.w600}) {
    final t = style.tokens.type;
    final w = (weight.value + t.displayWeightShift).clamp(100, 900);
    final fraunces = t.display == kDisplayFamily;
    return TextStyle(
      fontFamily: t.display,
      fontSize: size,
      fontWeight: FontWeight.values[((w / 100).round() - 1).clamp(0, 8)],
      fontVariations: [
        if (t.displayOpsz != null)
          FontVariation('opsz', t.displayOpsz!.at(size)),
        FontVariation('wght', w.toDouble()),
        if (fraunces) FontVariation('SOFT', t.displaySoft),
        if (fraunces) FontVariation('WONK', t.displayWonk),
      ],
      color: ink,
      height: 1.15,
    );
  }

  TextStyle ui({
    double size = 14,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: style.tokens.type.ui,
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
  KaTheme copyWith({
    KaThemeId? id,
    Brightness? brightness,
    Color? canvas,
    Color? surface,
    Color? surfaceRaised,
    Color? ink,
    Color? inkMuted,
    Color? inkFaint,
    Color? accent,
    Color? hairline,
    Color? readerCanvas,
    Color? readerInk,
    Color? ghostInk,
    double? grainOpacity,
    bool? letterpressRules,
    bool? velocityChrome,
    KaStyleData? style,
  }) => KaTheme(
    id: id ?? this.id,
    brightness: brightness ?? this.brightness,
    canvas: canvas ?? this.canvas,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    ink: ink ?? this.ink,
    inkMuted: inkMuted ?? this.inkMuted,
    inkFaint: inkFaint ?? this.inkFaint,
    accent: accent ?? this.accent,
    hairline: hairline ?? this.hairline,
    readerCanvas: readerCanvas ?? this.readerCanvas,
    readerInk: readerInk ?? this.readerInk,
    ghostInk: ghostInk ?? this.ghostInk,
    grainOpacity: grainOpacity ?? this.grainOpacity,
    letterpressRules: letterpressRules ?? this.letterpressRules,
    velocityChrome: velocityChrome ?? this.velocityChrome,
    style: style ?? this.style,
  );

  @override
  bool operator ==(Object other) =>
      other is KaTheme &&
      other.id == id &&
      other.brightness == brightness &&
      other.canvas == canvas &&
      other.surface == surface &&
      other.surfaceRaised == surfaceRaised &&
      other.ink == ink &&
      other.inkMuted == inkMuted &&
      other.inkFaint == inkFaint &&
      other.accent == accent &&
      other.hairline == hairline &&
      other.readerCanvas == readerCanvas &&
      other.readerInk == readerInk &&
      other.ghostInk == ghostInk &&
      other.grainOpacity == grainOpacity &&
      other.letterpressRules == letterpressRules &&
      other.velocityChrome == velocityChrome &&
      other.style == style;

  @override
  int get hashCode => Object.hash(
    id,
    brightness,
    canvas,
    surface,
    surfaceRaised,
    ink,
    inkMuted,
    inkFaint,
    accent,
    hairline,
    readerCanvas,
    readerInk,
    ghostInk,
    grainOpacity,
    letterpressRules,
    velocityChrome,
    style,
  );

  @override
  KaTheme lerp(KaTheme? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// Family name of each reading font (see pubspec `fonts:`).
String readingFontFamily(ReadingFont font) => switch (font) {
  ReadingFont.serif => kSerifFamily,
  ReadingFont.sans => kUiFamily,
  ReadingFont.openDyslexic => 'OpenDyslexic',
  ReadingFont.sourceSerif => 'Source Serif 4',
  ReadingFont.ebGaramond => 'EB Garamond',
  ReadingFont.lora => 'Lora',
  ReadingFont.crimsonPro => 'Crimson Pro',
  ReadingFont.ibmPlexSerif => 'IBM Plex Serif',
  ReadingFont.atkinson => 'Atkinson Hyperlegible Next',
  ReadingFont.sourceSans => 'Source Sans 3',
};

/// The name a reader sees for each font: the family's own (proper) name,
/// shortened where the full one would crowd a tile.
String readingFontName(ReadingFont font) => switch (font) {
  ReadingFont.serif => 'Literata',
  ReadingFont.sans => 'Hanken Grotesk',
  ReadingFont.openDyslexic => 'OpenDyslexic',
  ReadingFont.sourceSerif => 'Source Serif',
  ReadingFont.ebGaramond => 'EB Garamond',
  ReadingFont.lora => 'Lora',
  ReadingFont.crimsonPro => 'Crimson Pro',
  ReadingFont.ibmPlexSerif => 'IBM Plex Serif',
  ReadingFont.atkinson => 'Atkinson',
  ReadingFont.sourceSans => 'Source Sans',
};

/// Whether a reading font is a sans-serif (for captions).
bool readingFontIsSans(ReadingFont font) => switch (font) {
  ReadingFont.sans ||
  ReadingFont.openDyslexic ||
  ReadingFont.atkinson ||
  ReadingFont.sourceSans => true,
  _ => false,
};

/// Optical size match: families with a small x-height (EB Garamond,
/// Crimson Pro) set a touch larger and the wide OpenDyslexic a touch
/// smaller, so "19 pt" reads about the same in every font and switching
/// fonts doesn't make the page jump.
double readingFontScale(ReadingFont font) => switch (font) {
  ReadingFont.ebGaramond => 1.12,
  ReadingFont.crimsonPro => 1.1,
  _ => 1.0,
};

/// The OFL notices of the bundled reading fonts, as (family, file under
/// `assets/fonts/licenses/`), for the licence page.
const List<(String, String)> kReadingFontLicenses = [
  ('Source Serif 4', 'OFL-SourceSerif4.txt'),
  ('EB Garamond', 'OFL-EBGaramond.txt'),
  ('Lora', 'OFL-Lora.txt'),
  ('Crimson Pro', 'OFL-CrimsonPro.txt'),
  ('IBM Plex Serif', 'OFL-IBMPlexSerif.txt'),
  ('Atkinson Hyperlegible Next', 'OFL-AtkinsonHyperlegibleNext.txt'),
  ('Source Sans 3', 'OFL-SourceSans3.txt'),
  ('Literata', 'OFL-Literata.txt'),
  ('Hanken Grotesk', 'OFL-HankenGrotesk.txt'),
  ('Fraunces', 'OFL-Fraunces.txt'),
  ('Space Mono', 'OFL-SpaceMono.txt'),
];

/// Resolves the user's reading-font choice to a TextStyle for every
/// reading surface. [size] is the nominal size; the font's
/// [readingFontScale] is applied here so all surfaces agree.
TextStyle readingTextStyle(
  ReadingFont font, {
  required double size,
  required Color color,
  FontWeight weight = FontWeight.w400,
  FontStyle style = FontStyle.normal,
  double height = 1.4,
  double? letterSpacing,
  double? wordSpacing,
}) {
  return TextStyle(
    fontFamily: readingFontFamily(font),
    fontSize: size * readingFontScale(font),
    color: color,
    fontWeight: weight,
    fontStyle: style,
    height: height,
    letterSpacing: letterSpacing,
    wordSpacing: wordSpacing,
  );
}

/// Builds the Material ThemeData for an identity, with [KaTheme] attached
/// as an extension. Material widgets pick up sensible colors; custom
/// widgets read the extension directly.
///
/// The style rides on [ka] ([KaTheme.style]); its shape tokens round the
/// few stock Material surfaces that remain (tooltips, menus, dialogs).
ThemeData buildThemeData(KaTheme ka) {
  final shape = ka.style.tokens.shape;
  final uiFamily = ka.style.tokens.type.ui;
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
          .apply(fontFamily: uiFamily, bodyColor: ka.ink, displayColor: ka.ink);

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
        borderRadius: BorderRadius.circular(shape.chip),
      ),
      textStyle: TextStyle(
        fontFamily: uiFamily,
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
        borderRadius: BorderRadius.circular(shape.popover),
        side: BorderSide(color: ka.hairline, width: 0.6),
      ),
      textStyle: TextStyle(fontFamily: uiFamily, fontSize: 15, color: ka.ink),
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
      hintStyle: TextStyle(fontFamily: uiFamily, color: ka.inkFaint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(shape.control),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(shape.control),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(shape.control),
        borderSide: BorderSide(color: ka.accent.withValues(alpha: 0.6)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: ka.ink,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: ka.display(size: 22),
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(shape.popover),
      ),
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

/// Irlen tint overlay colors (composited above the whole app). Kept light
/// (about 10% instead of the former 14–15%) so the tint shifts the page's
/// colour without greying the ink.
Color? irlenOverlayColor(IrlenTint tint) => switch (tint) {
  IrlenTint.off => null,
  IrlenTint.peach => const Color(0x1AFF9E70),
  IrlenTint.mint => const Color(0x1A70E0A0),
  IrlenTint.parchment => const Color(0x1CE8C878),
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
