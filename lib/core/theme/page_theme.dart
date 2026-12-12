import 'package:flutter/material.dart';

import '../../models/app_settings.dart';
import 'ka_theme.dart';
import 'styles/styles.dart';

/// A page theme: the paper and ink of the book surfaces, plus the calm
/// chrome tones that sit over that paper (bars, sheets, captions), so the
/// whole reader reads as one object — like a printed page under a lamp,
/// not a page pasted into a different app.
///
/// The app identity (Obsidian, Atelier, Velocity) keeps its character —
/// the accent, Velocity's gauge, Atelier's letterpress rules — while the
/// page theme decides the paper. [PageThemeId.auto] means "the identity's
/// own paper", which is the default.
///
/// Every tier holds WCAG AA (≥ 4.5:1) on both the page and the surface,
/// and stays readable under each highlighter wash —
/// `test/theme_contrast_test.dart` guards it.
@immutable
class PageTheme {
  const PageTheme({
    required this.id,
    required this.brightness,
    required this.paper,
    required this.ink,
    required this.ghost,
    required this.surface,
    required this.surfaceRaised,
    required this.uiInk,
    required this.inkMuted,
    required this.inkFaint,
    required this.hairline,
    this.accent,
  });

  final PageThemeId id;
  final Brightness brightness;

  /// The page itself.
  final Color paper;

  /// Body text on the page.
  final Color ink;

  /// Dimmed context text (RSVP ghost lines).
  final Color ghost;

  /// Cards and raised sheets over this paper.
  final Color surface;
  final Color surfaceRaised;

  /// Interface text tiers over this paper.
  final Color uiInk;
  final Color inkMuted;
  final Color inkFaint;
  final Color hairline;

  /// A tuned accent when the identity's red would sit poorly on this paper
  /// (mid grey, deep blue); null keeps the identity's accent.
  final Color? accent;

  bool get isDark => brightness == Brightness.dark;

  /// Bright white paper, near-black ink.
  static const paperWhite = PageTheme(
    id: PageThemeId.paper,
    brightness: Brightness.light,
    paper: Color(0xFFFFFFFF),
    ink: Color(0xFF1B1B1D),
    ghost: Color(0xFFC9C9CD),
    surface: Color(0xFFF4F4F5),
    surfaceRaised: Color(0xFFFFFFFF),
    uiInk: Color(0xFF1B1B1D),
    inkMuted: Color(0xFF55555B),
    inkFaint: Color(0xFF6A6A70),
    hairline: Color(0xFFE0E0E3),
  );

  /// Soft off-white, the colour of a good paperback.
  static const ivory = PageTheme(
    id: PageThemeId.ivory,
    brightness: Brightness.light,
    paper: Color(0xFFFBF7EE),
    ink: Color(0xFF26221C),
    ghost: Color(0xFFCCC4B3),
    surface: Color(0xFFF3EDE0),
    surfaceRaised: Color(0xFFFFFCF6),
    uiInk: Color(0xFF26221C),
    inkMuted: Color(0xFF5B5449),
    inkFaint: Color(0xFF6B6457),
    hairline: Color(0xFFE4DCCB),
  );

  /// Warm sepia with brown ink — easy on the eyes for long sessions.
  static const sepia = PageTheme(
    id: PageThemeId.sepia,
    brightness: Brightness.light,
    paper: Color(0xFFF3E9D2),
    ink: Color(0xFF3A2D1E),
    ghost: Color(0xFFC9B892),
    surface: Color(0xFFEADDC0),
    surfaceRaised: Color(0xFFF9F1DF),
    uiInk: Color(0xFF3A2D1E),
    inkMuted: Color(0xFF5A4934),
    inkFaint: Color(0xFF64533D),
    hairline: Color(0xFFDCCCA8),
    accent: Color(0xFFB3361F),
  );

  /// A quiet warm grey-beige: less glare than white, more light than dark.
  static const calm = PageTheme(
    id: PageThemeId.calm,
    brightness: Brightness.light,
    paper: Color(0xFFE2DACB),
    ink: Color(0xFF2B2721),
    ghost: Color(0xFFB4AA97),
    surface: Color(0xFFD8CFBE),
    surfaceRaised: Color(0xFFEAE3D6),
    uiInk: Color(0xFF2B2721),
    inkMuted: Color(0xFF4A443B),
    inkFaint: Color(0xFF524B41),
    hairline: Color(0xFFC9BFAC),
    accent: Color(0xFFA4301F),
  );

  /// Mid grey with light ink: low glare, but not night-dark.
  static const gray = PageTheme(
    id: PageThemeId.gray,
    brightness: Brightness.dark,
    paper: Color(0xFF393A3E),
    ink: Color(0xFFF2F2F0),
    ghost: Color(0xFF6C6D72),
    surface: Color(0xFF424347),
    surfaceRaised: Color(0xFF46474B),
    uiInk: Color(0xFFF2F2F0),
    inkMuted: Color(0xFFD6D6D4),
    inkFaint: Color(0xFFCACAC8),
    hairline: Color(0xFF56575C),
    accent: Color(0xFFFF8F84),
  );

  /// Deep blue-black with soft ink, for reading in the dark.
  static const night = PageTheme(
    id: PageThemeId.night,
    brightness: Brightness.dark,
    paper: Color(0xFF111924),
    ink: Color(0xFFCAD2DD),
    ghost: Color(0xFF39465A),
    surface: Color(0xFF17212E),
    surfaceRaised: Color(0xFF1D2836),
    uiInk: Color(0xFFDCE2EA),
    inkMuted: Color(0xFF9CA7B7),
    inkFaint: Color(0xFF8A95A6),
    hairline: Color(0xFF263345),
    accent: Color(0xFFF26B5E),
  );

  /// True black for OLED screens, with ink a step down from white.
  static const black = PageTheme(
    id: PageThemeId.black,
    brightness: Brightness.dark,
    paper: Color(0xFF000000),
    ink: Color(0xFFD8D8D6),
    ghost: Color(0xFF3B3B3B),
    surface: Color(0xFF0F0F10),
    surfaceRaised: Color(0xFF161617),
    uiInk: Color(0xFFE8E8E6),
    inkMuted: Color(0xFF9E9E9C),
    inkFaint: Color(0xFF8C8C8A),
    hairline: Color(0xFF242425),
  );

  /// Every fixed theme, in picker order (after Auto).
  static const all = [paperWhite, ivory, sepia, calm, gray, night, black];

  /// The fixed theme for [id]; null for [PageThemeId.auto].
  static PageTheme? of(PageThemeId id) => switch (id) {
    PageThemeId.auto => null,
    PageThemeId.paper => paperWhite,
    PageThemeId.ivory => ivory,
    PageThemeId.sepia => sepia,
    PageThemeId.calm => calm,
    PageThemeId.gray => gray,
    PageThemeId.night => night,
    PageThemeId.black => black,
  };

  /// [base] with this paper: the reader tokens and the chrome tones change;
  /// the identity's personality (id, accent unless tuned, Velocity chrome,
  /// Atelier rules) stays.
  KaTheme applyTo(KaTheme base) => base.copyWith(
    brightness: brightness,
    canvas: paper,
    surface: surface,
    surfaceRaised: surfaceRaised,
    ink: uiInk,
    inkMuted: inkMuted,
    inkFaint: inkFaint,
    accent: accent,
    hairline: hairline,
    readerCanvas: paper,
    readerInk: ink,
    ghostInk: ghost,
    grainOpacity: 0,
  );
}

/// The reader's tokens for page theme [id] over the identity [base].
KaTheme pageKaTheme(KaTheme base, PageThemeId id) =>
    PageTheme.of(id)?.applyTo(base) ?? base;

/// Paper and ink of [id] as the picker previews it ([base] for Auto).
(Color paper, Color ink) pageThemeSwatch(KaTheme base, PageThemeId id) {
  final t = PageTheme.of(id);
  return t == null ? (base.readerCanvas, base.readerInk) : (t.paper, t.ink);
}

final Map<(KaThemeId, PageThemeId, KaStyle), ThemeData> _themeCache = {};

/// The full [ThemeData] of identity [identity] under page theme [id], in
/// app style [style].
ThemeData pageThemeData(
  KaThemeId identity,
  PageThemeId id, [
  KaStyle style = KaStyle.lamplit,
]) => _themeCache[(identity, id, style)] ??= buildThemeData(
  pageKaTheme(KaTheme.resolve(identity, style), id),
);

/// Wraps a reader route so every book surface, the chrome over it and the
/// sheets it opens use page theme [id] over the app identity [identity].
///
/// It always derives from the identity itself, never from the ambient
/// theme, so a sheet that captured an earlier page theme re-themes live
/// when the reader picks another one.
class PageThemeScope extends StatelessWidget {
  const PageThemeScope({
    super.key,
    required this.identity,
    required this.id,
    required this.child,
  });

  final KaThemeId identity;
  final PageThemeId id;
  final Widget child;

  static const _identities = [
    KaTheme.obsidian,
    KaTheme.atelier,
    KaTheme.velocity,
  ];

  @override
  Widget build(BuildContext context) {
    // Auto under a plain identity theme: nothing to do. (Under a captured
    // page theme it resets to the identity below.)
    final ambient = Theme.of(context).extension<KaTheme>();
    // The page theme changes colours only: the app style carries through.
    final style = ambient?.style ?? KaStyles.fallback;
    if (id == PageThemeId.auto &&
        _identities.any((t) => t.withStyle(style) == ambient)) {
      return child;
    }
    final data = pageThemeData(identity, id, style.id);
    if (identical(Theme.of(context), data)) return child;
    return Theme(data: data, child: child);
  }
}
