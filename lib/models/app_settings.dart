import 'dart:convert';

/// Theme identities. Each is a complete visual language; the reader
/// surface stays calm in all of them.
enum KaThemeId { obsidian, atelier, velocity }

/// Irlen-style tint overlays for visual stress reduction.
enum IrlenTint { off, peach, mint, parchment }

/// Reading font choices for the RSVP word display and cruise mode.
enum ReadingFont { serif, sans, openDyslexic }

/// App-wide icon vocabulary. [phosphor] is a neutral, platform-agnostic set;
/// [material] falls back to the built-in Material icons.
enum AppIconStyle { phosphor, material }

/// Background noise loop options.
enum NoiseType { off, white, pink, brown }

/// How the reader presents text.
///
///  * [flashWord] — classic RSVP: one ORP-aligned word at a time.
///  * [flashSentence] — a whole sentence flashed at once, held for its
///    combined pace, for readers who prefer to absorb a phrase in one look.
///  * [bookGuided] — the full book page with a moving highlight that follows
///    the pace and auto-scrolls.
///  * [normal] — plain, self-paced book reading: no engine, no highlight,
///    just the page — with bookmarks.
enum ReaderMode { kaChaow, bookGuided, normal, audio }

/// Granularity of the moving highlight in the guided Book View.
enum HighlightGranularity { word, sentence }

/// What the reader's top-bar progress chip shows. Tapping the chip cycles
/// through these (Kindle-style).
///
///  * [percent] — position through the book as a percentage.
///  * [bookTimeLeft] — minutes left in the book at the current pace.
///  * [chapterTimeLeft] — minutes left until the next chapter heading.
enum ProgressDisplay { percent, bookTimeLeft, chapterTimeLeft }

/// Every user-tunable knob in the app. Immutable; persisted as one JSON
/// blob in SharedPreferences. All pacing weights live here so they can be
/// re-tuned without re-ingesting any book.
class AppSettings {
  const AppSettings({
    // Pacing
    this.targetWpm = 250,
    this.wpmStep = 25,
    this.rampSeconds = 2.0,
    this.lookbackWords = 3,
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
    // Reading mode
    this.readingMode = ReaderMode.kaChaow,
    this.bookGranularity = HighlightGranularity.word,
    this.kaChaowGranularity = HighlightGranularity.word,
    this.focusModeOnPlay = true,
    this.progressDisplay = ProgressDisplay.percent,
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

  // Reading mode
  final ReaderMode readingMode;
  final HighlightGranularity bookGranularity;
  final HighlightGranularity kaChaowGranularity;
  final bool focusModeOnPlay;
  final ProgressDisplay progressDisplay;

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

  final String localeCode;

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
    ReaderMode? readingMode,
    HighlightGranularity? bookGranularity,
    HighlightGranularity? kaChaowGranularity,
    bool? focusModeOnPlay,
    ProgressDisplay? progressDisplay,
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
      readingMode: readingMode ?? this.readingMode,
      bookGranularity: bookGranularity ?? this.bookGranularity,
      kaChaowGranularity: kaChaowGranularity ?? this.kaChaowGranularity,
      focusModeOnPlay: focusModeOnPlay ?? this.focusModeOnPlay,
      progressDisplay: progressDisplay ?? this.progressDisplay,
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
    );
  }

  Map<String, Object?> toJson() => {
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
    'readingMode': readingMode.name,
    'bookGranularity': bookGranularity.name,
    'kaChaowGranularity': kaChaowGranularity.name,
    'focusModeOnPlay': focusModeOnPlay,
    'progressDisplay': progressDisplay.name,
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
  };

  factory AppSettings.fromJson(Map<String, Object?> json) {
    const defaults = AppSettings();
    T enumFrom<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.asNameMap()[name] ?? fallback;
    double d(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
    int i(Object? v, int fallback) => v is num ? v.toInt() : fallback;
    bool b(Object? v, bool fallback) => v is bool ? v : fallback;

    final legacyMode = json['readingMode'] as String?;
    String? resolvedMode = legacyMode;
    if (legacyMode == 'flashWord' || legacyMode == 'flashSentence') {
      resolvedMode = 'kaChaow';
    }

    return AppSettings(
      targetWpm: i(json['targetWpm'], defaults.targetWpm),
      wpmStep: i(json['wpmStep'], defaults.wpmStep),
      rampSeconds: d(json['rampSeconds'], defaults.rampSeconds),
      lookbackWords: i(json['lookbackWords'], defaults.lookbackWords),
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
      readingFontSize: d(json['readingFontSize'], defaults.readingFontSize),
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
      readingMode: enumFrom(
        ReaderMode.values,
        resolvedMode,
        defaults.readingMode,
      ),
      bookGranularity: enumFrom(
        HighlightGranularity.values,
        json['bookGranularity'],
        defaults.bookGranularity,
      ),
      kaChaowGranularity: enumFrom(
        HighlightGranularity.values,
        json['kaChaowGranularity'] ?? (legacyMode == 'flashSentence' ? 'sentence' : 'word'),
        defaults.kaChaowGranularity,
      ),
      focusModeOnPlay: b(json['focusModeOnPlay'], defaults.focusModeOnPlay),
      progressDisplay: enumFrom(
        ProgressDisplay.values,
        json['progressDisplay'],
        defaults.progressDisplay,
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
