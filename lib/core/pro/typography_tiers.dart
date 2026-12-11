import '../../models/app_settings.dart';
import 'pro.dart';

/// The free / Pro split of [ProFeature.premiumTypography]: which reading
/// fonts and page themes are free, and how a saved Pro choice renders when
/// Pro is no longer active.

/// The four free reading fonts: a book serif (Literata, the default), a
/// clean sans (Hanken Grotesk) and the two accessibility faces, which
/// always stay free. The other six are Pro.
const Set<ReadingFont> kFreeReadingFonts = {
  ReadingFont.serif,
  ReadingFont.sans,
  ReadingFont.atkinson,
  ReadingFont.openDyslexic,
};

/// The free page themes: Auto (the app theme's own page), Paper, Sepia,
/// Night and Black. Ivory, Calm and Gray are Pro.
const Set<PageThemeId> kFreePageThemes = {
  PageThemeId.auto,
  PageThemeId.paper,
  PageThemeId.sepia,
  PageThemeId.night,
  PageThemeId.black,
};

/// Whether [font] needs Pro.
bool readingFontIsPro(ReadingFont font) =>
    isProFeatureGated(ProFeature.premiumTypography) &&
    !kFreeReadingFonts.contains(font);

/// Whether [id] needs Pro.
bool pageThemeIsPro(PageThemeId id) =>
    isProFeatureGated(ProFeature.premiumTypography) &&
    !kFreePageThemes.contains(id);

/// [saved] as it renders for a user who has ([pro]) or lacks Pro: a Pro
/// font or page theme falls back to the default. Only the rendering falls
/// back; the saved choice is kept (see `SettingsNotifier`), so it returns
/// when Pro does.
AppSettings entitledTypography(AppSettings saved, {required bool pro}) {
  if (pro) return saved;
  const defaults = AppSettings();
  final font = readingFontIsPro(saved.readingFont)
      ? defaults.readingFont
      : saved.readingFont;
  final page = pageThemeIsPro(saved.pageTheme)
      ? defaults.pageTheme
      : saved.pageTheme;
  if (font == saved.readingFont && page == saved.pageTheme) return saved;
  return saved.copyWith(readingFont: font, pageTheme: page);
}
