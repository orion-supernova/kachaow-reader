import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher, Size;

import 'line_guide_prefs.dart';

export 'line_guide_prefs.dart';

/// The languages the app is translated into.
const kAppLanguageCodes = ['en', 'tr'];

/// The device's preferred app language: the first of [locales] (default:
/// the platform's list) that the app speaks, else English.
String systemLanguageCode([List<Locale>? locales]) {
  for (final l in locales ?? PlatformDispatcher.instance.locales) {
    final code = l.languageCode.toLowerCase();
    if (kAppLanguageCodes.contains(code)) return code;
  }
  return 'en';
}

/// Theme identities. Each is a complete visual language; the reader
/// surface stays calm in all of them.
enum KaThemeId { obsidian, atelier, velocity }

/// The app's style: shape, depth, navigation, surfaces, type pairing and
/// motion — everything about the look except colour, which is the
/// [KaThemeId]'s. Any style works in any theme. Persisted by name; the
/// styles a build does not implement yet resolve to [lamplit] (see
/// `KaStyles` in `lib/core/theme/styles/styles.dart`).
///
///  * [lamplit] — the default: soft, rounded, lit by the book's cover.
///  * [letterpress] — the printed page: rules, small capitals, the dot.
///  * [cutPaper], [aura], [kachaow], [still] — briefed in
///    `docs/app-styles.md`, built in their own style files.
enum KaStyle { lamplit, letterpress, cutPaper, aura, kachaow, still }

/// Irlen-style tint overlays for visual stress reduction.
enum IrlenTint { off, peach, mint, parchment }

/// Reading font choices for every reading surface (book pages, guided
/// view, the flashed word). Persisted by name, so new fonts are appended
/// and an unknown stored name falls back to [serif].
///
///  * [serif] — Literata; [sans] — Hanken Grotesk; [openDyslexic].
///  * The rest are named after their family.
enum ReadingFont {
  serif,
  sans,
  openDyslexic,
  sourceSerif,
  ebGaramond,
  lora,
  crimsonPro,
  ibmPlexSerif,
  atkinson,
  sourceSans,
}

/// The paper and ink of the book surfaces, independent of the app's
/// identity. [auto] follows the identity's own reading surface.
enum PageThemeId { auto, paper, ivory, sepia, calm, gray, night, black }

/// First-line indent of body paragraphs. Never after a heading, a scene
/// break or at the start of the book — as printed books do.
enum BookIndent { none, small, book }

/// Body text weight on the book surfaces.
enum BookWeight { light, regular, bold }

/// Hyphenation of body text on the book surfaces. [auto] follows
/// [AppSettings.bookJustify] — justified text is where hyphenation earns
/// its keep (no rivers, even word gaps); ragged text reads fine without.
/// [on] / [off] are the reader's explicit choice. See [bookHyphenates].
enum BookHyphenation { auto, on, off }

/// Whether [s] hyphenates the book surfaces' body text.
bool bookHyphenates(AppSettings s) => switch (s.bookHyphenation) {
  BookHyphenation.auto => s.bookJustify,
  BookHyphenation.on => true,
  BookHyphenation.off => false,
};

/// The book text size range (Read pages, scroll, guided).
const double kMinBookFontSize = 12;
const double kMaxBookFontSize = 48;

/// App-wide icon vocabulary. [phosphor] is a neutral, platform-agnostic set;
/// [material] falls back to the built-in Material icons.
enum AppIconStyle { phosphor, material }

/// Background noise loop options.
enum NoiseType { off, white, pink, brown }

/// How the reader presents text.
///
///  * [kaChaow] — the paced engine, in one of three [KaChaowStyle]s: flashed
///    word, flashed sentence, or the guided book page.
///  * [normal] — plain, self-paced book reading: no engine, no highlight,
///    just the page — with bookmarks.
///  * [audio] — text-to-speech playback with a followed highlight.
enum ReaderMode { kaChaow, normal, audio }

/// The Ka-Chaow presentation surface.
///
///  * [word] — classic RSVP: one ORP-aligned word at a time.
///  * [sentence] — a whole sentence flashed at once, held for its combined
///    pace, for readers who prefer to absorb a phrase in one look.
///  * [book] — the full book page with a moving highlight that follows the
///    pace and auto-scrolls.
enum KaChaowStyle { word, sentence, book }

/// Granularity of the moving highlight in the guided Book View.
enum HighlightGranularity { word, sentence }

/// What the reader's top-bar progress chip shows. Tapping the chip cycles
/// through these (Kindle-style).
///
///  * [percent] — position through the book as a percentage.
///  * [bookTimeLeft] — minutes left in the book at the current pace.
///  * [chapterTimeLeft] — minutes left until the next chapter heading.
enum ProgressDisplay { percent, bookTimeLeft, chapterTimeLeft }

/// How the self-paced Read mode moves through the book.
///
///  * [curl] — real pages with a finger-tracked paper curl.
///  * [slide] — real pages that slide sideways like a carousel.
///  * [fade] — real pages that cross-fade (quickest, calmest).
///  * [scroll] — one continuous, endlessly scrolling column.
enum PageTurnStyle { curl, slide, fade, scroll }

/// Paged layouts only (scroll is always single-column).
bool isPagedTurnStyle(PageTurnStyle s) => s != PageTurnStyle.scroll;

/// One page or a two-page spread in the paged Read mode.
///
///  * [auto] — two pages when the reading area is landscape and at least
///    [kSpreadMinWidth] wide (iPad in landscape, a Mac window), else one.
///  * [single] — always one page.
///  * [double] — always two pages side by side.
enum PageSpread { auto, single, double }

/// The narrowest landscape reading area [PageSpread.auto] sets as a spread.
const double kSpreadMinWidth = 900;

/// Whether a reading area of [size] shows a two-page spread under [spread].
bool showsSpread(PageSpread spread, Size size) => switch (spread) {
  PageSpread.single => false,
  PageSpread.double => true,
  PageSpread.auto => size.width > size.height && size.width >= kSpreadMinWidth,
};

/// How far the reader's in-app dimming can go (45% darker). It used to
/// reach 60%, which flattened ink against paper; stored values above the
/// new ceiling are clamped on load.
const double kMaxReaderDim = 0.45;

/// Version of the persisted settings blob. Bump when a stored value's
/// meaning or default changes in a way that existing installs must follow;
/// handle the upgrade in [AppSettings.fromJson].
///
///  * 1 — implicit (pre-versioning).
///  * 2 — `lookbackWords` now defaults to 0: the rewind-on-resume jump was
///    unwanted, so installs that never touched the slider are moved to 0.
///  * 3 — the book surfaces got their own text size (`bookFontSize`). It
///    used to be derived as 44% of the flash word size, so blobs without it
///    inherit that derived value rather than snapping to the new default.
///  * 4 — the reader's light: `pageSpread`, `readerDim`, `warmLight` and
///    `autoWarm`. All new keys, defaulting to "as before" (automatic
///    spread, no dimming, no warmth), so older blobs need no rewriting —
///    but the v1→v2 lookback reset must now key on `< 2`, not "older than
///    current", or every v3 install would lose its rewind setting.
const int kSettingsSchemaVersion = 4;

/// Typography ranges (ems of the body size) and the paragraph gap the book
/// surfaces always used before it became a setting.
const double kMinLetterSpacing = -0.03;
const double kMaxLetterSpacing = 0.12;
const double kMinWordSpacing = -0.1;
const double kMaxWordSpacing = 0.5;
const double kMaxParagraphSpacing = 2.0;
const double kDefaultParagraphSpacing = 0.7;

/// The book page text size used to be `readingFontSize * this`.
const double kLegacyBookFontRatio = 0.44;

/// Every user-tunable knob in the app. Immutable; persisted as one JSON
/// blob in SharedPreferences. All pacing weights live here so they can be
/// re-tuned without re-ingesting any book.
class AppSettings {
  const AppSettings({
    // Pacing
    this.targetWpm = 250,
    this.wpmStep = 25,
    this.rampSeconds = 2.0,
    this.lookbackWords = 0,
    this.lengthMulLong = 1.5,
    this.lengthMulMedium = 1.2,
    this.punctEndMul = 2.2,
    this.punctClauseMul = 1.5,
    this.freqMul = 0.75,
    this.complexityMul = 1.25,
    // ORP / visuals
    this.orpEnabled = true,
    this.orpOffsetPct = 0.35,
    this.crosshairs = true,
    this.ghostLines = 1,
    this.bionicEnabled = false,
    this.bionicIntensity = 0.45,
    this.readingFont = ReadingFont.serif,
    this.readingFontSize = 42.0,
    this.themeId = KaThemeId.obsidian,
    this.irlenTint = IrlenTint.off,
    this.iconStyle = AppIconStyle.phosphor,
    this.appStyle = KaStyle.lamplit,
    // Reading mode
    this.readingMode = ReaderMode.kaChaow,
    this.kaChaowStyle = KaChaowStyle.word,
    this.bookGranularity = HighlightGranularity.word,
    this.focusModeOnPlay = true,
    this.progressDisplay = ProgressDisplay.percent,
    // Book page (Read mode + guided book)
    this.pageTurnStyle = PageTurnStyle.curl,
    this.lastPagedTurnStyle = PageTurnStyle.curl,
    this.fullscreenHintSeen = false,
    this.fullscreenGuideHintSeen = false,
    this.bookFontSize = 19.0,
    this.bookLineHeight = 1.55,
    this.bookMargin = 24.0,
    this.bookJustify = false,
    this.lineGuideEnabled = false,
    this.lineGuideLines = 1,
    this.lineGuideAutoPace = false,
    this.lineGuideDim = 0.55,
    this.lineGuideDimming = LineGuideDimming.medium,
    this.lineGuideStyle = LineGuideStyle.dim,
    this.lineGuideTint = LineGuideTint.yellow,
    this.lineGuideSoftEdges = true,
    this.lineGuidePadding = 3.0,
    this.lineGuidePaceWpm = 0,
    this.lineGuideNewPage = LineGuideNewPage.top,
    this.lineGuideTapToMove = true,
    this.pageReadout = PageReadout.pages,
    this.pageSpread = PageSpread.auto,
    this.readerDim = 0.0,
    this.warmLight = 0.0,
    this.autoWarm = false,
    // Typography & page themes (ty3)
    this.pageTheme = PageThemeId.auto,
    this.bookLetterSpacing = 0.0,
    this.bookWordSpacing = 0.0,
    this.bookParagraphSpacing = kDefaultParagraphSpacing,
    this.bookIndent = BookIndent.none,
    this.bookHyphenation = BookHyphenation.auto,
    this.bookWeight = BookWeight.regular,
    // Audio
    this.clicksEnabled = false,
    this.clickPitch = 1.0,
    this.noiseType = NoiseType.off,
    this.noiseVolume = 0.4,
    // Focus & rest
    this.restRemindersEnabled = false,
    this.pomodoroEnabled = false,
    this.pomodoroWorkMinutes = 25,
    this.pomodoroBreakMinutes = 5,
    this.dailyGoalMinutes = 15,
    this.localeCode = 'en',
    this.followSystemLanguage = true,
    this.narrationVoice = 'auto',
  });

  // Pacing
  final int targetWpm;
  final int wpmStep;
  final double rampSeconds;
  final int lookbackWords;
  final double lengthMulLong; // words >= 12 letters
  final double lengthMulMedium; // words 8–11 letters
  final double punctEndMul; // . ! ? …
  final double punctClauseMul; // , ; :
  final double freqMul; // top-2000 words
  final double complexityMul; // numbers, proper nouns

  // ORP / visuals
  final bool orpEnabled;
  final double orpOffsetPct;
  final bool crosshairs;
  final int ghostLines; // 0–2 dimmed context lines
  final bool bionicEnabled;
  final double bionicIntensity;
  final ReadingFont readingFont;
  final double readingFontSize;
  final KaThemeId themeId;
  final IrlenTint irlenTint;
  final AppIconStyle iconStyle;

  /// The app's style (shape, depth, navigation, motion); see [KaStyle].
  final KaStyle appStyle;

  // Reading mode
  final ReaderMode readingMode;
  final KaChaowStyle kaChaowStyle;
  final HighlightGranularity bookGranularity;
  final bool focusModeOnPlay;
  final ProgressDisplay progressDisplay;

  // Book page
  final PageTurnStyle pageTurnStyle;

  /// The paged turn (curl / slide / fade) to restore when the reader flips
  /// back from scrolling to pages. Never [PageTurnStyle.scroll].
  final PageTurnStyle lastPagedTurnStyle;

  /// The one-time "tap the middle of the page to show controls" hint has
  /// been shown on entering full screen.
  final bool fullscreenHintSeen;

  /// The one-time "tap the highlighted line to show controls" hint (full
  /// screen with the Line Guide's tap zones on) has been shown.
  final bool fullscreenGuideHintSeen;

  /// Body text size on every book surface (Read pages, scroll, guided).
  final double bookFontSize;

  /// Line height multiplier for book body text.
  final double bookLineHeight;

  /// Horizontal page margin, in logical pixels.
  final double bookMargin;

  /// Justify body text on the book surfaces.
  final bool bookJustify;

  /// Line Guide: a reading ruler that keeps one band of lines lit and dims
  /// the rest of the page.
  final bool lineGuideEnabled;

  /// How many lines the Line Guide band spans (1–5).
  final int lineGuideLines;

  /// How strongly a tinted band, an underline or the window's frost shows
  /// (0.2–0.85). Before [lineGuideDimming] existed this was also how dark
  /// the dim style's veil was.
  final double lineGuideDim;

  /// How far the page outside the band fades back: High / Medium / Low /
  /// None, as in Apple Books.
  final LineGuideDimming lineGuideDimming;

  /// Line Guide advances on its own at the target WPM.
  final bool lineGuideAutoPace;

  /// How the Line Guide marks its band: dim the rest, a tint, an
  /// underline, or a frosted window.
  final LineGuideStyle lineGuideStyle;

  /// The band's tint (tint and underline styles).
  final LineGuideTint lineGuideTint;

  /// Feathered band edges (true) or a crisp cut (false).
  final bool lineGuideSoftEdges;

  /// Room above and below the band's lines, in logical pixels (0–14).
  final double lineGuidePadding;

  /// The guide's own auto-advance speed; 0 follows the reading pace
  /// ([targetWpm]).
  final int lineGuidePaceWpm;

  /// Where the band lands after a page turn.
  final LineGuideNewPage lineGuideNewPage;

  /// Taps above / below the band move it a line (else taps turn pages as
  /// usual and the band moves with the keys, a drag or auto-advance).
  final bool lineGuideTapToMove;

  /// The Read-mode bottom bar's readout: pages, time left or percentage.
  final PageReadout pageReadout;

  /// The Line Guide's auto-advance speed in effect.
  int get lineGuideWpm => lineGuidePaceWpm > 0 ? lineGuidePaceWpm : targetWpm;

  /// One page or a two-page spread in paged Read mode.
  final PageSpread pageSpread;

  /// In-app dimming over the reading surface, 0 (none) to [kMaxReaderDim].
  final double readerDim;

  /// Amber "warm light" over the reading surface, 0–1.
  final double warmLight;

  /// Apply [warmLight] only after sunset by the device clock (19:00–07:00,
  /// fading in and out over ten minutes).
  final bool autoWarm;

  // ---- Typography & page themes (ty3) ----

  /// Paper and ink of the book surfaces ([PageThemeId.auto] = identity).
  final PageThemeId pageTheme;

  /// Extra space between letters, in ems of the body size
  /// ([kMinLetterSpacing]–[kMaxLetterSpacing]).
  final double bookLetterSpacing;

  /// Extra space between words, in ems ([kMinWordSpacing]–[kMaxWordSpacing]).
  final double bookWordSpacing;

  /// Space between paragraphs, in ems (0–[kMaxParagraphSpacing]).
  final double bookParagraphSpacing;

  /// First-line indent of body paragraphs.
  final BookIndent bookIndent;

  /// Hyphenation of body text (auto = on while justified); read through
  /// [bookHyphenates].
  final BookHyphenation bookHyphenation;

  /// Body text weight.
  final BookWeight bookWeight;

  bool get isPagedRead =>
      readingMode == ReaderMode.normal && isPagedTurnStyle(pageTurnStyle);

  /// True when the reader shows the guided book page (Ka-Chaow · Book).
  bool get isGuidedBook =>
      readingMode == ReaderMode.kaChaow && kaChaowStyle == KaChaowStyle.book;

  // Audio
  final bool clicksEnabled;
  final double clickPitch;
  final NoiseType noiseType;
  final double noiseVolume;

  // Focus & rest
  final bool restRemindersEnabled;
  final bool pomodoroEnabled;
  final int pomodoroWorkMinutes;
  final int pomodoroBreakMinutes;

  /// Reading-minutes goal per day, shown as the stats progress ring.
  final int dailyGoalMinutes;

  /// The app and content language: 'en' or 'tr'. While
  /// [followSystemLanguage] is on it mirrors the device language
  /// ([systemLanguageCode]); readers of it never see 'system'.
  final String localeCode;

  /// "App language: System default": the UI follows the device language
  /// and [localeCode] is kept in step with it. Turned off by picking a
  /// language explicitly (Settings or onboarding).
  final bool followSystemLanguage;

  /// The audio-mode narration voice: 'auto' (best installed system voice),
  /// 'system:voiceId' (explicit system voice), or 'neural:voiceId'
  /// (downloaded on-device neural voice).
  final String narrationVoice;

  bool get isNeuralNarrationVoice => narrationVoice.startsWith('neural:');

  AppSettings copyWith({
    int? targetWpm,
    int? wpmStep,
    double? rampSeconds,
    int? lookbackWords,
    double? lengthMulLong,
    double? lengthMulMedium,
    double? punctEndMul,
    double? punctClauseMul,
    double? freqMul,
    double? complexityMul,
    bool? orpEnabled,
    double? orpOffsetPct,
    bool? crosshairs,
    int? ghostLines,
    bool? bionicEnabled,
    double? bionicIntensity,
    ReadingFont? readingFont,
    double? readingFontSize,
    KaThemeId? themeId,
    IrlenTint? irlenTint,
    AppIconStyle? iconStyle,
    KaStyle? appStyle,
    ReaderMode? readingMode,
    KaChaowStyle? kaChaowStyle,
    HighlightGranularity? bookGranularity,
    bool? focusModeOnPlay,
    ProgressDisplay? progressDisplay,
    PageTurnStyle? pageTurnStyle,
    PageTurnStyle? lastPagedTurnStyle,
    bool? fullscreenHintSeen,
    bool? fullscreenGuideHintSeen,
    double? bookFontSize,
    double? bookLineHeight,
    double? bookMargin,
    bool? bookJustify,
    bool? lineGuideEnabled,
    int? lineGuideLines,
    bool? lineGuideAutoPace,
    double? lineGuideDim,
    LineGuideDimming? lineGuideDimming,
    LineGuideStyle? lineGuideStyle,
    LineGuideTint? lineGuideTint,
    bool? lineGuideSoftEdges,
    double? lineGuidePadding,
    int? lineGuidePaceWpm,
    LineGuideNewPage? lineGuideNewPage,
    bool? lineGuideTapToMove,
    PageReadout? pageReadout,
    PageSpread? pageSpread,
    double? readerDim,
    double? warmLight,
    bool? autoWarm,
    PageThemeId? pageTheme,
    double? bookLetterSpacing,
    double? bookWordSpacing,
    double? bookParagraphSpacing,
    BookIndent? bookIndent,
    BookHyphenation? bookHyphenation,
    BookWeight? bookWeight,
    bool? clicksEnabled,
    double? clickPitch,
    NoiseType? noiseType,
    double? noiseVolume,
    bool? restRemindersEnabled,
    bool? pomodoroEnabled,
    int? pomodoroWorkMinutes,
    int? pomodoroBreakMinutes,
    int? dailyGoalMinutes,
    String? localeCode,
    bool? followSystemLanguage,
    String? narrationVoice,
  }) {
    return AppSettings(
      targetWpm: targetWpm ?? this.targetWpm,
      wpmStep: wpmStep ?? this.wpmStep,
      rampSeconds: rampSeconds ?? this.rampSeconds,
      lookbackWords: lookbackWords ?? this.lookbackWords,
      lengthMulLong: lengthMulLong ?? this.lengthMulLong,
      lengthMulMedium: lengthMulMedium ?? this.lengthMulMedium,
      punctEndMul: punctEndMul ?? this.punctEndMul,
      punctClauseMul: punctClauseMul ?? this.punctClauseMul,
      freqMul: freqMul ?? this.freqMul,
      complexityMul: complexityMul ?? this.complexityMul,
      orpEnabled: orpEnabled ?? this.orpEnabled,
      orpOffsetPct: orpOffsetPct ?? this.orpOffsetPct,
      crosshairs: crosshairs ?? this.crosshairs,
      ghostLines: ghostLines ?? this.ghostLines,
      bionicEnabled: bionicEnabled ?? this.bionicEnabled,
      bionicIntensity: bionicIntensity ?? this.bionicIntensity,
      readingFont: readingFont ?? this.readingFont,
      readingFontSize: readingFontSize ?? this.readingFontSize,
      themeId: themeId ?? this.themeId,
      irlenTint: irlenTint ?? this.irlenTint,
      iconStyle: iconStyle ?? this.iconStyle,
      appStyle: appStyle ?? this.appStyle,
      readingMode: readingMode ?? this.readingMode,
      kaChaowStyle: kaChaowStyle ?? this.kaChaowStyle,
      bookGranularity: bookGranularity ?? this.bookGranularity,
      focusModeOnPlay: focusModeOnPlay ?? this.focusModeOnPlay,
      progressDisplay: progressDisplay ?? this.progressDisplay,
      pageTurnStyle: pageTurnStyle ?? this.pageTurnStyle,
      lastPagedTurnStyle: lastPagedTurnStyle ?? this.lastPagedTurnStyle,
      fullscreenHintSeen: fullscreenHintSeen ?? this.fullscreenHintSeen,
      fullscreenGuideHintSeen:
          fullscreenGuideHintSeen ?? this.fullscreenGuideHintSeen,
      bookFontSize: bookFontSize ?? this.bookFontSize,
      bookLineHeight: bookLineHeight ?? this.bookLineHeight,
      bookMargin: bookMargin ?? this.bookMargin,
      bookJustify: bookJustify ?? this.bookJustify,
      lineGuideEnabled: lineGuideEnabled ?? this.lineGuideEnabled,
      lineGuideLines: lineGuideLines ?? this.lineGuideLines,
      lineGuideAutoPace: lineGuideAutoPace ?? this.lineGuideAutoPace,
      lineGuideDim: lineGuideDim ?? this.lineGuideDim,
      lineGuideDimming: lineGuideDimming ?? this.lineGuideDimming,
      lineGuideStyle: lineGuideStyle ?? this.lineGuideStyle,
      lineGuideTint: lineGuideTint ?? this.lineGuideTint,
      lineGuideSoftEdges: lineGuideSoftEdges ?? this.lineGuideSoftEdges,
      lineGuidePadding: lineGuidePadding ?? this.lineGuidePadding,
      lineGuidePaceWpm: lineGuidePaceWpm ?? this.lineGuidePaceWpm,
      lineGuideNewPage: lineGuideNewPage ?? this.lineGuideNewPage,
      lineGuideTapToMove: lineGuideTapToMove ?? this.lineGuideTapToMove,
      pageReadout: pageReadout ?? this.pageReadout,
      pageSpread: pageSpread ?? this.pageSpread,
      readerDim: readerDim ?? this.readerDim,
      warmLight: warmLight ?? this.warmLight,
      autoWarm: autoWarm ?? this.autoWarm,
      pageTheme: pageTheme ?? this.pageTheme,
      bookLetterSpacing: bookLetterSpacing ?? this.bookLetterSpacing,
      bookWordSpacing: bookWordSpacing ?? this.bookWordSpacing,
      bookParagraphSpacing: bookParagraphSpacing ?? this.bookParagraphSpacing,
      bookIndent: bookIndent ?? this.bookIndent,
      bookHyphenation: bookHyphenation ?? this.bookHyphenation,
      bookWeight: bookWeight ?? this.bookWeight,
      clicksEnabled: clicksEnabled ?? this.clicksEnabled,
      clickPitch: clickPitch ?? this.clickPitch,
      noiseType: noiseType ?? this.noiseType,
      noiseVolume: noiseVolume ?? this.noiseVolume,
      restRemindersEnabled: restRemindersEnabled ?? this.restRemindersEnabled,
      pomodoroEnabled: pomodoroEnabled ?? this.pomodoroEnabled,
      pomodoroWorkMinutes: pomodoroWorkMinutes ?? this.pomodoroWorkMinutes,
      pomodoroBreakMinutes: pomodoroBreakMinutes ?? this.pomodoroBreakMinutes,
      dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
      localeCode: localeCode ?? this.localeCode,
      followSystemLanguage: followSystemLanguage ?? this.followSystemLanguage,
      narrationVoice: narrationVoice ?? this.narrationVoice,
    );
  }

  Map<String, Object?> toJson() => {
    'schemaVersion': kSettingsSchemaVersion,
    'targetWpm': targetWpm,
    'wpmStep': wpmStep,
    'rampSeconds': rampSeconds,
    'lookbackWords': lookbackWords,
    'lengthMulLong': lengthMulLong,
    'lengthMulMedium': lengthMulMedium,
    'punctEndMul': punctEndMul,
    'punctClauseMul': punctClauseMul,
    'freqMul': freqMul,
    'complexityMul': complexityMul,
    'orpEnabled': orpEnabled,
    'orpOffsetPct': orpOffsetPct,
    'crosshairs': crosshairs,
    'ghostLines': ghostLines,
    'bionicEnabled': bionicEnabled,
    'bionicIntensity': bionicIntensity,
    'readingFont': readingFont.name,
    'readingFontSize': readingFontSize,
    'themeId': themeId.name,
    'irlenTint': irlenTint.name,
    'iconStyle': iconStyle.name,
    'appStyle': appStyle.name,
    'readingMode': readingMode.name,
    'kaChaowStyle': kaChaowStyle.name,
    'bookGranularity': bookGranularity.name,
    'focusModeOnPlay': focusModeOnPlay,
    'progressDisplay': progressDisplay.name,
    'pageTurnStyle': pageTurnStyle.name,
    'lastPagedTurnStyle': lastPagedTurnStyle.name,
    'fullscreenHintSeen': fullscreenHintSeen,
    'fullscreenGuideHintSeen': fullscreenGuideHintSeen,
    'bookFontSize': bookFontSize,
    'bookLineHeight': bookLineHeight,
    'bookMargin': bookMargin,
    'bookJustify': bookJustify,
    'lineGuideEnabled': lineGuideEnabled,
    'lineGuideLines': lineGuideLines,
    'lineGuideAutoPace': lineGuideAutoPace,
    'lineGuideDim': lineGuideDim,
    'lineGuideDimming': lineGuideDimming.name,
    'lineGuideStyle': lineGuideStyle.name,
    'lineGuideTint': lineGuideTint.name,
    'lineGuideSoftEdges': lineGuideSoftEdges,
    'lineGuidePadding': lineGuidePadding,
    'lineGuidePaceWpm': lineGuidePaceWpm,
    'lineGuideNewPage': lineGuideNewPage.name,
    'lineGuideTapToMove': lineGuideTapToMove,
    'pageReadout': pageReadout.name,
    'pageSpread': pageSpread.name,
    'readerDim': readerDim,
    'warmLight': warmLight,
    'autoWarm': autoWarm,
    'pageTheme': pageTheme.name,
    'bookLetterSpacing': bookLetterSpacing,
    'bookWordSpacing': bookWordSpacing,
    'bookParagraphSpacing': bookParagraphSpacing,
    'bookIndent': bookIndent.name,
    'bookHyphenation': bookHyphenation.name,
    'bookWeight': bookWeight.name,
    'clicksEnabled': clicksEnabled,
    'clickPitch': clickPitch,
    'noiseType': noiseType.name,
    'noiseVolume': noiseVolume,
    'restRemindersEnabled': restRemindersEnabled,
    'pomodoroEnabled': pomodoroEnabled,
    'pomodoroWorkMinutes': pomodoroWorkMinutes,
    'pomodoroBreakMinutes': pomodoroBreakMinutes,
    'dailyGoalMinutes': dailyGoalMinutes,
    'localeCode': localeCode,
    'followSystemLanguage': followSystemLanguage,
    'narrationVoice': narrationVoice,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T enumFrom<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.asNameMap()[name] ?? fallback;
    double d(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    int i(Object? v, int fallback) => v is num ? v.toInt() : fallback;
    bool b(Object? v, bool fallback) => v is bool ? v : fallback;

    // Legacy migrations: flashWord/flashSentence were collapsed into kaChaow
    // with a style; bookGuided later became kaChaow · book. Old blobs may
    // also carry the style under the former kaChaowGranularity key (its
    // names — word/sentence — are a subset of KaChaowStyle's).
    final legacyMode = json['readingMode'] as String?;
    String? resolvedMode = legacyMode;
    Object? resolvedStyle = json['kaChaowStyle'] ?? json['kaChaowGranularity'];
    if (legacyMode == 'flashWord') {
      resolvedMode = 'kaChaow';
      resolvedStyle ??= 'word';
    } else if (legacyMode == 'flashSentence') {
      resolvedMode = 'kaChaow';
      resolvedStyle ??= 'sentence';
    } else if (legacyMode == 'bookGuided') {
      resolvedMode = 'kaChaow';
      resolvedStyle = 'book';
    }

    // v1 → v2: rewind-on-resume shipped at 3 words and jumped the reader
    // backwards on every play. Blobs written before versioning carry that 3
    // whether the user chose it or not, so drop them to the new default; a
    // deliberate choice re-stamps the version on the next save and sticks.
    final version = i(json['schemaVersion'], 1);
    final lookback = version < 2
        ? defaults.lookbackWords
        : i(json['lookbackWords'], defaults.lookbackWords);

    // v2 → v3: book text was 44% of the flash word size. Keep whatever the
    // reader was actually looking at instead of resetting it.
    final readingSize = d(json['readingFontSize'], defaults.readingFontSize);
    final bookSize = json['bookFontSize'] is num
        ? d(json['bookFontSize'], defaults.bookFontSize)
        : version < 3 && json.containsKey('readingFontSize')
        ? (readingSize * kLegacyBookFontRatio).roundToDouble()
        : defaults.bookFontSize;

    return AppSettings(
      targetWpm: i(json['targetWpm'], defaults.targetWpm),
      wpmStep: i(json['wpmStep'], defaults.wpmStep),
      rampSeconds: d(json['rampSeconds'], defaults.rampSeconds),
      lookbackWords: lookback,
      lengthMulLong: d(json['lengthMulLong'], defaults.lengthMulLong),
      lengthMulMedium: d(json['lengthMulMedium'], defaults.lengthMulMedium),
      punctEndMul: d(json['punctEndMul'], defaults.punctEndMul),
      punctClauseMul: d(json['punctClauseMul'], defaults.punctClauseMul),
      freqMul: d(json['freqMul'], defaults.freqMul),
      complexityMul: d(json['complexityMul'], defaults.complexityMul),
      orpEnabled: b(json['orpEnabled'], defaults.orpEnabled),
      orpOffsetPct: d(json['orpOffsetPct'], defaults.orpOffsetPct),
      crosshairs: b(json['crosshairs'], defaults.crosshairs),
      ghostLines: i(json['ghostLines'], defaults.ghostLines),
      bionicEnabled: b(json['bionicEnabled'], defaults.bionicEnabled),
      bionicIntensity: d(json['bionicIntensity'], defaults.bionicIntensity),
      readingFont: enumFrom(
        ReadingFont.values,
        json['readingFont'],
        defaults.readingFont,
      ),
      readingFontSize: readingSize,
      themeId: enumFrom(KaThemeId.values, json['themeId'], defaults.themeId),
      irlenTint: enumFrom(
        IrlenTint.values,
        json['irlenTint'],
        defaults.irlenTint,
      ),
      iconStyle: enumFrom(
        AppIconStyle.values,
        json['iconStyle'],
        defaults.iconStyle,
      ),
      appStyle: enumFrom(KaStyle.values, json['appStyle'], defaults.appStyle),
      readingMode: enumFrom(
        ReaderMode.values,
        resolvedMode,
        defaults.readingMode,
      ),
      kaChaowStyle: enumFrom(
        KaChaowStyle.values,
        resolvedStyle,
        defaults.kaChaowStyle,
      ),
      bookGranularity: enumFrom(
        HighlightGranularity.values,
        json['bookGranularity'],
        defaults.bookGranularity,
      ),
      focusModeOnPlay: b(json['focusModeOnPlay'], defaults.focusModeOnPlay),
      progressDisplay: enumFrom(
        ProgressDisplay.values,
        json['progressDisplay'],
        defaults.progressDisplay,
      ),
      pageTurnStyle: enumFrom(
        PageTurnStyle.values,
        json['pageTurnStyle'],
        defaults.pageTurnStyle,
      ),
      // New keys only; absent means "never toggled" / "never shown". A
      // stored scroll value is meaningless here, so it falls back too.
      lastPagedTurnStyle: () {
        final v = enumFrom(
          PageTurnStyle.values,
          json['lastPagedTurnStyle'],
          defaults.lastPagedTurnStyle,
        );
        return isPagedTurnStyle(v) ? v : defaults.lastPagedTurnStyle;
      }(),
      fullscreenHintSeen: b(
        json['fullscreenHintSeen'],
        defaults.fullscreenHintSeen,
      ),
      fullscreenGuideHintSeen: b(
        json['fullscreenGuideHintSeen'],
        defaults.fullscreenGuideHintSeen,
      ),
      bookFontSize: bookSize.clamp(kMinBookFontSize, kMaxBookFontSize),
      bookLineHeight: d(
        json['bookLineHeight'],
        defaults.bookLineHeight,
      ).clamp(1.1, 2.2),
      bookMargin: d(json['bookMargin'], defaults.bookMargin).clamp(8.0, 64.0),
      bookJustify: b(json['bookJustify'], defaults.bookJustify),
      lineGuideEnabled: b(json['lineGuideEnabled'], defaults.lineGuideEnabled),
      lineGuideLines: i(
        json['lineGuideLines'],
        defaults.lineGuideLines,
      ).clamp(1, 5),
      lineGuideAutoPace: b(
        json['lineGuideAutoPace'],
        defaults.lineGuideAutoPace,
      ),
      lineGuideDim: d(
        json['lineGuideDim'],
        defaults.lineGuideDim,
      ).clamp(0.2, 0.85),
      // New key; without it, keep the look the install had: the dim and
      // window styles' veil came from the strength slider, the tint and
      // underline styles never dimmed.
      lineGuideDimming: () {
        final stored = LineGuideDimming.values
            .asNameMap()[json['lineGuideDimming']];
        if (stored != null) return stored;
        if (!json.containsKey('lineGuideDim') &&
            !json.containsKey('lineGuideStyle')) {
          return defaults.lineGuideDimming;
        }
        final style = enumFrom(
          LineGuideStyle.values,
          json['lineGuideStyle'],
          defaults.lineGuideStyle,
        );
        if (style == LineGuideStyle.tint || style == LineGuideStyle.underline) {
          return LineGuideDimming.none;
        }
        return lineGuideDimmingNearest(
          d(json['lineGuideDim'], defaults.lineGuideDim).clamp(0.2, 0.85),
        );
      }(),
      // New keys only; absent means the guide as it always was.
      lineGuideStyle: enumFrom(
        LineGuideStyle.values,
        json['lineGuideStyle'],
        defaults.lineGuideStyle,
      ),
      lineGuideTint: enumFrom(
        LineGuideTint.values,
        json['lineGuideTint'],
        defaults.lineGuideTint,
      ),
      lineGuideSoftEdges: b(
        json['lineGuideSoftEdges'],
        defaults.lineGuideSoftEdges,
      ),
      lineGuidePadding: d(
        json['lineGuidePadding'],
        defaults.lineGuidePadding,
      ).clamp(0.0, kLineGuideMaxPadding),
      lineGuidePaceWpm: () {
        final v = i(json['lineGuidePaceWpm'], defaults.lineGuidePaceWpm);
        return v <= 0 ? 0 : v.clamp(kLineGuideMinWpm, kLineGuideMaxWpm);
      }(),
      lineGuideNewPage: enumFrom(
        LineGuideNewPage.values,
        json['lineGuideNewPage'],
        defaults.lineGuideNewPage,
      ),
      lineGuideTapToMove: b(
        json['lineGuideTapToMove'],
        defaults.lineGuideTapToMove,
      ),
      pageReadout: enumFrom(
        PageReadout.values,
        json['pageReadout'],
        defaults.pageReadout,
      ),
      // v3 → v4: new keys only; absent means "as before".
      pageSpread: enumFrom(
        PageSpread.values,
        json['pageSpread'],
        defaults.pageSpread,
      ),
      readerDim: d(
        json['readerDim'],
        defaults.readerDim,
      ).clamp(0.0, kMaxReaderDim),
      warmLight: d(json['warmLight'], defaults.warmLight).clamp(0.0, 1.0),
      autoWarm: b(json['autoWarm'], defaults.autoWarm),
      // Typography & page themes: new keys only; absent means "as before"
      // (identity paper, no extra spacing, the old paragraph gap, no
      // indent, regular weight), so no version bump is needed.
      pageTheme: enumFrom(
        PageThemeId.values,
        json['pageTheme'],
        defaults.pageTheme,
      ),
      bookLetterSpacing: d(
        json['bookLetterSpacing'],
        defaults.bookLetterSpacing,
      ).clamp(kMinLetterSpacing, kMaxLetterSpacing),
      bookWordSpacing: d(
        json['bookWordSpacing'],
        defaults.bookWordSpacing,
      ).clamp(kMinWordSpacing, kMaxWordSpacing),
      bookParagraphSpacing: d(
        json['bookParagraphSpacing'],
        defaults.bookParagraphSpacing,
      ).clamp(0.0, kMaxParagraphSpacing),
      bookIndent: enumFrom(
        BookIndent.values,
        json['bookIndent'],
        defaults.bookIndent,
      ),
      // New key: absent (every settings file before it) means auto, i.e.
      // on exactly when justified. A bare bool is accepted as on/off.
      bookHyphenation: switch (json['bookHyphenation']) {
        true => BookHyphenation.on,
        false => BookHyphenation.off,
        final v => enumFrom(
          BookHyphenation.values,
          v,
          defaults.bookHyphenation,
        ),
      },
      bookWeight: enumFrom(
        BookWeight.values,
        json['bookWeight'],
        defaults.bookWeight,
      ),
      clicksEnabled: b(json['clicksEnabled'], defaults.clicksEnabled),
      clickPitch: d(json['clickPitch'], defaults.clickPitch),
      noiseType: enumFrom(
        NoiseType.values,
        json['noiseType'],
        defaults.noiseType,
      ),
      noiseVolume: d(json['noiseVolume'], defaults.noiseVolume),
      restRemindersEnabled: b(
        json['restRemindersEnabled'],
        defaults.restRemindersEnabled,
      ),
      pomodoroEnabled: b(json['pomodoroEnabled'], defaults.pomodoroEnabled),
      pomodoroWorkMinutes: i(
        json['pomodoroWorkMinutes'],
        defaults.pomodoroWorkMinutes,
      ),
      pomodoroBreakMinutes: i(
        json['pomodoroBreakMinutes'],
        defaults.pomodoroBreakMinutes,
      ),
      dailyGoalMinutes: i(json['dailyGoalMinutes'], defaults.dailyGoalMinutes),
      localeCode: json['localeCode'] as String? ?? defaults.localeCode,
      // Saved before this setting existed: the stored language was the
      // reader's choice, so keep it rather than switching to the device.
      followSystemLanguage: b(
        json['followSystemLanguage'],
        !json.containsKey('localeCode'),
      ),
      narrationVoice:
          json['narrationVoice'] as String? ?? defaults.narrationVoice,
    );
  }

  String encode() => jsonEncode(toJson());

  factory AppSettings.decode(String source) {
    try {
      return AppSettings.fromJson(jsonDecode(source) as Map<String, Object?>);
    } catch (_) {
      return const AppSettings();
    }
  }
}
