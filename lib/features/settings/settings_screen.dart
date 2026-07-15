import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/widgets/ka_back_button.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../ingestion/enrichment/frequency_set.dart';
import '../../ingestion/extractors/raw_block.dart';
import '../../ingestion/tokenizer/tokenizer.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../reader/orp_word_painter.dart';
import 'settings_widgets.dart';
import 'voice_settings_screen.dart';

/// The tunable areas of the app — five focused screens, each grouping the
/// related knobs into labelled cards, so the index stays a short list and no
/// screen is an endless scroll.
enum SettingsCategory {
  reading,
  speed,
  appearance,
  sound,
  wellbeing,
}

extension on SettingsCategory {
  String title(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      SettingsCategory.reading => l10n.readingModes,
      SettingsCategory.speed => l10n.speed,
      SettingsCategory.appearance => l10n.appearance,
      SettingsCategory.sound => l10n.sound,
      SettingsCategory.wellbeing => l10n.wellbeing,
    };
  }

  String blurb(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      SettingsCategory.reading => l10n.settingsReadingBlurb,
      SettingsCategory.speed => l10n.settingsSpeedBlurb,
      SettingsCategory.appearance => l10n.settingsAppearanceBlurb,
      SettingsCategory.sound => l10n.settingsSoundBlurb,
      SettingsCategory.wellbeing => l10n.settingsWellbeingBlurb,
    };
  }

  IconData icon(BuildContext context) {
    final icons = context.icons;
    return switch (this) {
      SettingsCategory.reading => icons.catReading,
      SettingsCategory.speed => icons.catSpeed,
      SettingsCategory.appearance => icons.catAppearance,
      SettingsCategory.sound => icons.catSound,
      SettingsCategory.wellbeing => icons.wellbeing,
    };
  }
}

/// Settings index: a tidy list of categories, each opening its own screen.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    const categories = SettingsCategory.values;

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop() ? const KaBackButton() : null,
        title: Text(l10n.settings),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          // The clip + inner Material keep tile tap highlights rounded at the
          // card's corners instead of flashing square edges.
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: ka.hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: Material(
              color: ka.surface,
              child: Column(
                children: [
                  for (var i = 0; i < categories.length; i++) ...[
                    if (i > 0)
                      Padding(
                        padding: const EdgeInsets.only(left: 66),
                        child: Divider(height: 1, color: ka.hairline),
                      ),
                    _CategoryTile(category: categories[i]),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _LanguageCard(ka: ka, l10n: l10n),
        ],
      ),
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category});

  final SettingsCategory category;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return InkWell(
      onTap: () {
        Haptics.tap();
        Navigator.of(context).push(
          KaPageRoute(
            builder: (_) => SettingsCategoryScreen(category: category),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: ka.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(category.icon(context), size: 19, color: ka.accent),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    category.title(context),
                    style: ka.ui(size: 14.5, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    category.blurb(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(size: 11.5).copyWith(color: ka.inkMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(context.icons.chevronRight, size: 20, color: ka.inkFaint),
          ],
        ),
      ),
    );
  }
}

/// A single category's controls. Every committed change pushes an undo
/// entry with its own lifetime: three quick changes give three undo steps,
/// and each step silently expires on its own timer — so after a pause only
/// the recent changes remain undoable.
class SettingsCategoryScreen extends ConsumerStatefulWidget {
  const SettingsCategoryScreen({super.key, required this.category});

  final SettingsCategory category;

  @override
  ConsumerState<SettingsCategoryScreen> createState() =>
      _SettingsCategoryScreenState();
}

/// One undoable change: the settings as they were *before* it, and the
/// moment it stops being undoable.
class _UndoEntry {
  _UndoEntry(this.snapshot, this.deadline);

  final AppSettings snapshot;
  final DateTime deadline;
  Timer? timer;
}

class _SettingsCategoryScreenState
    extends ConsumerState<SettingsCategoryScreen> {
  static const _undoLife = Duration(seconds: 6);

  /// Undo history, oldest first. Undo pops the newest entry; entries also
  /// drop off individually when their own [_undoLife] elapses.
  final List<_UndoEntry> _undoStack = [];

  /// Open slider burst: snapshot from before the drag started.
  AppSettings? _burstSnapshot;
  Timer? _burstTimer;

  @override
  void dispose() {
    // The undo toast lives in the root overlay and would outlive this
    // screen; its onAction would then touch a disposed ref.
    KaToast.dismiss();
    _burstTimer?.cancel();
    for (final e in _undoStack) {
      e.timer?.cancel();
    }
    super.dispose();
  }

  /// Applies a change and records an undo step. Discrete controls commit
  /// immediately — each toggle is its own step. Slider drags ([burst]) emit
  /// a stream of values, so they commit once when movement stops, with the
  /// snapshot taken at the drag's leading edge.
  void _set(AppSettings Function(AppSettings) f, {bool burst = false}) {
    if (burst) {
      _burstSnapshot ??= ref.read(settingsProvider);
      _burstTimer?.cancel();
      _burstTimer = Timer(const Duration(milliseconds: 450), _commitBurst);
      ref.read(settingsProvider.notifier).update(f);
    } else {
      _commitBurst(); // an open drag ends before a discrete change
      final snap = ref.read(settingsProvider);
      ref.read(settingsProvider.notifier).update(f);
      _push(snap);
    }
  }

  void _commitBurst() {
    _burstTimer?.cancel();
    final snap = _burstSnapshot;
    if (snap == null) return;
    _burstSnapshot = null;
    _push(snap);
  }

  void _push(AppSettings snapshot) {
    if (!mounted) return;
    final entry = _UndoEntry(snapshot, DateTime.now().add(_undoLife));
    entry.timer = Timer(_undoLife, () => _expire(entry));
    _undoStack.add(entry);
    _showUndoToast(_undoLife);
  }

  void _expire(_UndoEntry entry) {
    _undoStack.remove(entry);
    // The visible toast times out on its own alongside the newest entry;
    // older entries just leave the stack quietly.
  }

  void _undoOne() {
    if (!mounted) return;
    if (_undoStack.isEmpty) return;
    final entry = _undoStack.removeLast();
    entry.timer?.cancel();
    Haptics.tick();
    ref.read(settingsProvider.notifier).update((_) => entry.snapshot);
    // Keep offering the remaining steps for whatever life they have left.
    if (_undoStack.isNotEmpty && mounted) {
      final remaining = _undoStack.last.deadline.difference(DateTime.now());
      if (remaining > Duration.zero) _showUndoToast(remaining);
    }
  }

  void _showUndoToast(Duration duration) {
    final l10n = AppLocalizations.of(context)!;
    final n = _undoStack.length;
    KaToast.show(
      context,
      message: n == 1 ? l10n.settingChanged : l10n.settingsChangedCount(n),
      icon: context.icons.history,
      actionLabel: l10n.undo,
      duration: duration,
      onAction: _undoOne,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final s = ref.watch(settingsProvider);
    // The live word preview belongs where its inputs live: the focus-point
    // group (Reading) and the font/size/bionic group (Appearance).
    final showPreview =
        widget.category == SettingsCategory.reading ||
        widget.category == SettingsCategory.appearance;

    return Scaffold(
      appBar: AppBar(
        leading: const KaBackButton(),
        title: Text(widget.category.title(context)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          if (showPreview) const _OrpPreview(),
          SizedBox(height: showPreview ? 20 : 4),
          for (final (label, rows) in _groups(s)) ...[
            if (label != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
                child: Text(
                  label.toUpperCase(),
                  style: ka
                      .ui(size: 11, weight: FontWeight.w600)
                      .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                ),
              ),
            Container(
              decoration: BoxDecoration(
                color: ka.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: ka.hairline),
              ),
              child: _divided(ka, rows),
            ),
          ],
        ],
      ),
    );
  }

  /// Stacks rows with a hairline between each so the card doesn't read as one
  /// squashed block.
  Widget _divided(KaTheme ka, List<Widget> rows) {
    return Column(
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Divider(height: 1, color: ka.hairline),
            ),
          rows[i],
        ],
      ],
    );
  }

  /// The category's controls, as labelled groups — each group renders as its
  /// own card, so merged areas stay scannable instead of one long pile.
  List<(String?, List<Widget>)> _groups(AppSettings s) {
    final l10n = AppLocalizations.of(context)!;
    return switch (widget.category) {
      SettingsCategory.reading => [
        (
          null,
          [
            SettingSegmented<ReaderMode>(
              label: l10n.mode,
              value: s.readingMode,
              options: [
                (ReaderMode.kaChaow, l10n.readingModeKaChaow),
                (ReaderMode.normal, l10n.readingModeNormal),
                (ReaderMode.audio, l10n.readingModeAudio),
              ],
              onChanged: (v) => _set((x) => x.copyWith(readingMode: v)),
            ),
            if (s.readingMode == ReaderMode.kaChaow)
              SettingSegmented<KaChaowStyle>(
                label: l10n.kaChaowGranularity,
                value: s.kaChaowStyle,
                options: [
                  (KaChaowStyle.word, l10n.readingModeWord),
                  (KaChaowStyle.sentence, l10n.readingModeSentence),
                  (KaChaowStyle.book, l10n.readingModeBook),
                ],
                onChanged: (v) => _set((x) => x.copyWith(kaChaowStyle: v)),
              ),
            if (s.isGuidedBook)
              SettingSegmented<HighlightGranularity>(
                label: l10n.bookHighlight,
                value: s.bookGranularity,
                options: [
                  (HighlightGranularity.word, l10n.readingModeWord),
                  (HighlightGranularity.sentence, l10n.readingModeSentence),
                ],
                onChanged: (v) => _set((x) => x.copyWith(bookGranularity: v)),
              ),
            SettingSwitch(
              label: l10n.focusModeOnPlay,
              description: l10n.focusModeOnPlayDesc,
              value: s.focusModeOnPlay,
              onChanged: (v) => _set((x) => x.copyWith(focusModeOnPlay: v)),
            ),
          ],
        ),
        (
          l10n.focusPoint,
          [
            SettingSwitch(
              label: l10n.highlightPivot,
              description: l10n.highlightPivotDesc,
              value: s.orpEnabled,
              onChanged: (v) => _set((x) => x.copyWith(orpEnabled: v)),
            ),
            if (s.orpEnabled)
              SettingSlider(
                label: l10n.pivotPosition,
                value: s.orpOffsetPct,
                min: 0.2,
                max: 0.5,
                divisions: 6,
                valueLabel: '${(s.orpOffsetPct * 100).round()}%',
                onChanged: (v) =>
                    _set((x) => x.copyWith(orpOffsetPct: v), burst: true),
              ),
            SettingSwitch(
              label: l10n.crosshairs,
              description: l10n.crosshairsDesc,
              value: s.crosshairs,
              onChanged: (v) => _set((x) => x.copyWith(crosshairs: v)),
            ),
          ],
        ),
      ],
      SettingsCategory.speed => _speedGroups(s, l10n),
      SettingsCategory.appearance => _appearanceGroups(s, l10n),
      SettingsCategory.sound => [(null, _soundRows(s, l10n))],
      SettingsCategory.wellbeing => [(null, _wellbeingRows(s, l10n))],
    };
  }

  List<(String?, List<Widget>)> _speedGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        null,
        [
        SettingSlider(
          label: l10n.targetSpeed,
          description: l10n.targetSpeedDesc,
          value: s.targetWpm.toDouble(),
          min: 100,
          max: 1000,
          divisions: 36,
          valueLabel: '${s.targetWpm} ${l10n.wpm}',
          onChanged: (v) =>
              _set((x) => x.copyWith(targetWpm: (v / 25).round() * 25), burst: true),
        ),
        SettingSegmented<int>(
          label: l10n.speedStep,
          description: l10n.speedStepDesc,
          value: s.wpmStep,
          options: const [(10, '10'), (25, '25'), (50, '50')],
          onChanged: (v) => _set((x) => x.copyWith(wpmStep: v)),
        ),
        SettingSlider(
          label: l10n.resumeRamp,
          description: l10n.resumeRampDesc,
          value: s.rampSeconds,
          min: 0,
          max: 5,
          divisions: 10,
          valueLabel: '${s.rampSeconds.toStringAsFixed(1)} ${l10n.min}',
          onChanged: (v) => _set((x) => x.copyWith(rampSeconds: v), burst: true),
        ),
        SettingSlider(
          label: l10n.rewindOnResume,
          description: l10n.rewindOnResumeDesc,
          value: s.lookbackWords.toDouble(),
          min: 0,
          max: 8,
          divisions: 8,
          valueLabel: '${s.lookbackWords}',
          onChanged: (v) => _set((x) => x.copyWith(lookbackWords: v.round()), burst: true),
        ),
        ],
      ),
      (
        l10n.pacing,
        [
          SettingSlider(
            label: l10n.sentenceEndPause,
            description: l10n.sentenceEndPauseDesc,
            value: s.punctEndMul,
            min: 1,
            max: 3,
            divisions: 20,
            valueLabel: '${s.punctEndMul.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(punctEndMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.clausePause,
            description: l10n.clausePauseDesc,
            value: s.punctClauseMul,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${s.punctClauseMul.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(punctClauseMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.longWordSlowdown,
            description: l10n.longWordSlowdownDesc,
            value: s.lengthMulLong,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${s.lengthMulLong.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(lengthMulLong: v), burst: true),
          ),
          SettingSlider(
            label: l10n.commonWordSpeedup,
            description: l10n.commonWordSpeedupDesc,
            value: s.freqMul,
            min: 0.5,
            max: 1,
            divisions: 10,
            valueLabel: '${s.freqMul.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(freqMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.nameNumberCare,
            description: l10n.nameNumberCareDesc,
            value: s.complexityMul,
            min: 1,
            max: 2,
            divisions: 10,
            valueLabel: '${s.complexityMul.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(complexityMul: v), burst: true),
          ),
        ],
      ),
    ];
  }

  List<(String?, List<Widget>)> _appearanceGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        null,
        [
          SettingSegmented<KaThemeId>(
            label: l10n.theme,
            value: s.themeId,
            options: [
              (KaThemeId.obsidian, l10n.obsidian),
              (KaThemeId.atelier, l10n.atelier),
              (KaThemeId.velocity, l10n.velocity),
            ],
            onChanged: (v) => _set((x) => x.copyWith(themeId: v)),
          ),
          SettingSegmented<IrlenTint>(
            label: l10n.colourOverlay,
            description: l10n.colourOverlayDesc,
            value: s.irlenTint,
            options: [
              (IrlenTint.off, l10n.off),
              (IrlenTint.peach, l10n.peach),
              (IrlenTint.mint, l10n.mint),
              (IrlenTint.parchment, l10n.parchment),
            ],
            onChanged: (v) => _set((x) => x.copyWith(irlenTint: v)),
          ),
          SettingSegmented<AppIconStyle>(
            label: l10n.icons,
            value: s.iconStyle,
            options: [
              (AppIconStyle.phosphor, l10n.phosphor),
              (AppIconStyle.material, l10n.material),
            ],
            onChanged: (v) => _set((x) => x.copyWith(iconStyle: v)),
          ),
        ],
      ),
      (
        l10n.readability,
        [
          SettingSegmented<ReadingFont>(
            label: l10n.readingFont,
            value: s.readingFont,
            options: [
              (ReadingFont.serif, l10n.serif),
              (ReadingFont.sans, l10n.sans),
              (ReadingFont.openDyslexic, l10n.dyslexic),
            ],
            onChanged: (v) => _set((x) => x.copyWith(readingFont: v)),
          ),
          SettingSlider(
            label: l10n.wordSize,
            value: s.readingFontSize,
            min: 28,
            max: 80,
            divisions: 26,
            valueLabel: '${s.readingFontSize.round()} pt',
            onChanged: (v) => _set((x) => x.copyWith(readingFontSize: v), burst: true),
          ),
          SettingSwitch(
            label: l10n.bionicReading,
            description: l10n.bionicReadingDesc,
            value: s.bionicEnabled,
            onChanged: (v) => _set((x) => x.copyWith(bionicEnabled: v)),
          ),
          if (s.bionicEnabled)
            SettingSlider(
              label: l10n.bionicStrength,
              value: s.bionicIntensity,
              min: 0.3,
              max: 0.7,
              divisions: 8,
              valueLabel: '${(s.bionicIntensity * 100).round()}%',
              onChanged: (v) => _set((x) => x.copyWith(bionicIntensity: v), burst: true),
            ),
        ],
      ),
    ];
  }

  List<Widget> _soundRows(AppSettings s, AppLocalizations l10n) {
    return [
        const NarrationVoiceTile(),
        SettingSwitch(
          label: l10n.transitionClicks,
          description: l10n.transitionClicksDesc,
          value: s.clicksEnabled,
          onChanged: (v) => _set((x) => x.copyWith(clicksEnabled: v)),
        ),
        if (s.clicksEnabled)
          SettingSlider(
            label: l10n.clickPitch,
            description: l10n.clickPitchDesc,
            value: s.clickPitch,
            min: 0.5,
            max: 2,
            divisions: 15,
            valueLabel: '${s.clickPitch.toStringAsFixed(2)}×',
            onChanged: (v) => _set((x) => x.copyWith(clickPitch: v), burst: true),
          ),
        SettingSegmented<NoiseType>(
          label: l10n.backgroundNoise,
          description: l10n.backgroundNoiseDesc,
          value: s.noiseType,
          options: [
            (NoiseType.off, l10n.off),
            (NoiseType.white, l10n.white),
            (NoiseType.pink, l10n.pink),
            (NoiseType.brown, l10n.brown),
          ],
          onChanged: (v) => _set((x) => x.copyWith(noiseType: v)),
        ),
        if (s.noiseType != NoiseType.off)
          SettingSlider(
            label: l10n.noiseVolume,
            description: l10n.noiseVolumeDesc,
            value: s.noiseVolume,
            min: 0,
            max: 1,
            divisions: 10,
            valueLabel: '${(s.noiseVolume * 100).round()}%',
            onChanged: (v) => _set((x) => x.copyWith(noiseVolume: v), burst: true),
          ),
    ];
  }

  List<Widget> _wellbeingRows(AppSettings s, AppLocalizations l10n) {
    return [
        SettingSlider(
          label: l10n.dailyGoal,
          description: l10n.dailyGoalDesc,
          value: s.dailyGoalMinutes.toDouble(),
          min: 5,
          max: 120,
          divisions: 23,
          valueLabel: '${s.dailyGoalMinutes} ${l10n.min}',
          onChanged: (v) =>
              _set((x) => x.copyWith(dailyGoalMinutes: v.round()), burst: true),
        ),
        SettingSwitch(
          label: l10n.restReminders,
          description: l10n.restRemindersDesc,
          value: s.restRemindersEnabled,
          onChanged: (v) => _set((x) => x.copyWith(restRemindersEnabled: v)),
        ),
        SettingSwitch(
          label: l10n.pomodoro,
          description: l10n.pomodoroDesc,
          value: s.pomodoroEnabled,
          onChanged: (v) => _set((x) => x.copyWith(pomodoroEnabled: v)),
        ),
        if (s.pomodoroEnabled) ...[
          SettingSlider(
            label: l10n.workInterval,
            description: l10n.workIntervalDesc,
            value: s.pomodoroWorkMinutes.toDouble(),
            min: 10,
            max: 60,
            divisions: 10,
            valueLabel: '${s.pomodoroWorkMinutes} ${l10n.min}',
            onChanged: (v) =>
                _set((x) => x.copyWith(pomodoroWorkMinutes: v.round()), burst: true),
          ),
          SettingSlider(
            label: l10n.breakInterval,
            description: l10n.breakIntervalDesc,
            value: s.pomodoroBreakMinutes.toDouble(),
            min: 3,
            max: 20,
            divisions: 17,
            valueLabel: '${s.pomodoroBreakMinutes} ${l10n.min}',
            onChanged: (v) =>
                _set((x) => x.copyWith(pomodoroBreakMinutes: v.round()), burst: true),
          ),
        ],
    ];
  }
}

/// A live sample word so pivot/bionic/font/size changes are visible while
/// tuning, without leaving the settings screen.
class _OrpPreview extends ConsumerWidget {
  const _OrpPreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final ka = KaTheme.of(context);
    final token = Tokenizer(
      FrequencySet.empty(),
    ).tokenize([RawBlock('recognition')]).first;

    return Container(
      height: 128,
      decoration: BoxDecoration(
        color: ka.readerCanvas,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ka.hairline),
      ),
      child: CustomPaint(
        painter: OrpWordPainter(
          token: token,
          settings: s,
          ka: ka,
          axisFraction: 0.5,
        ),
      ),
    );
  }
}

class _LanguageCard extends ConsumerWidget {
  const _LanguageCard({required this.ka, required this.l10n});
  final KaTheme ka;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    return Container(
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ka.hairline),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(context.icons.globe, size: 20, color: ka.inkMuted),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l10n.language,
                  style: ka.ui(size: 14, weight: FontWeight.w500),
                ),
              ],
            ),
          ),
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 'en', label: Text(l10n.english)),
              ButtonSegment(value: 'tr', label: Text(l10n.turkish)),
            ],
            selected: {settings.localeCode},
            onSelectionChanged: (s) {
              Haptics.tick();
              ref.read(settingsProvider.notifier).update(
                    (settings) => settings.copyWith(localeCode: s.first),
                  );
            },
          ),
        ],
      ),
    );
  }
}
