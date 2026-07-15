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

/// Version of the persisted settings blob. Bump when a stored value's
/// meaning or default changes in a way that existing installs must follow;
/// handle the upgrade in [AppSettings.fromJson].
///
///  * 1 — implicit (pre-versioning).
///  * 2 — `lookbackWords` now defaults to 0: the rewind-on-resume jump was
///    unwanted, so installs that never touched the slider are moved to 0.
const int kSettingsSchemaVersion = 2;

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
    // Reading mode
    this.readingMode = ReaderMode.kaChaow,
    this.kaChaowStyle = KaChaowStyle.word,
    this.bookGranularity = HighlightGranularity.word,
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

  // Reading mode
  final ReaderMode readingMode;
  final KaChaowStyle kaChaowStyle;
  final HighlightGranularity bookGranularity;
  final bool focusModeOnPlay;
  final ProgressDisplay progressDisplay;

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

  final String localeCode;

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
    ReaderMode? readingMode,
    KaChaowStyle? kaChaowStyle,
    HighlightGranularity? bookGranularity,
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
      readingMode: readingMode ?? this.readingMode,
      kaChaowStyle: kaChaowStyle ?? this.kaChaowStyle,
      bookGranularity: bookGranularity ?? this.bookGranularity,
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
    'readingMode': readingMode.name,
    'kaChaowStyle': kaChaowStyle.name,
    'bookGranularity': bookGranularity.name,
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
    final lookback = version < kSettingsSchemaVersion
        ? defaults.lookbackWords
        : i(json['lookbackWords'], defaults.lookbackWords);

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
