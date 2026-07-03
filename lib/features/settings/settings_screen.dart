import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/ka_theme.dart';
import '../../ingestion/enrichment/frequency_set.dart';
import '../../ingestion/extractors/raw_block.dart';
import '../../ingestion/tokenizer/tokenizer.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../reader/orp_word_painter.dart';
import 'settings_widgets.dart';

/// Full configuration surface. Every control writes straight to the
/// settings notifier; an open reader listens and re-tunes live.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    void set(AppSettings Function(AppSettings) f) => notifier.update(f);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 48),
        children: [
          const _OrpPreview(),

          SettingsSection(
            title: 'Reading mode',
            children: [
              SettingSegmented<ReaderMode>(
                label: 'Mode',
                description:
                    'Word flashes one word at a time; Sentence flashes a '
                    'whole sentence; Book shows the page with a guided '
                    'highlight.',
                value: s.readingMode,
                options: const [
                  (ReaderMode.flashWord, 'Word'),
                  (ReaderMode.flashSentence, 'Sentence'),
                  (ReaderMode.bookGuided, 'Book'),
                ],
                onChanged: (v) => set((x) => x.copyWith(readingMode: v)),
              ),
              SettingSegmented<HighlightGranularity>(
                label: 'Book highlight',
                description: 'What the guide lights up in Book view.',
                value: s.bookGranularity,
                options: const [
                  (HighlightGranularity.word, 'Word'),
                  (HighlightGranularity.sentence, 'Sentence'),
                ],
                onChanged: (v) => set((x) => x.copyWith(bookGranularity: v)),
              ),
              SettingSwitch(
                label: 'Focus mode on play',
                description:
                    'Hide everything but the word while reading; tap to '
                    'pause and bring the controls back.',
                value: s.focusModeOnPlay,
                onChanged: (v) => set((x) => x.copyWith(focusModeOnPlay: v)),
              ),
            ],
          ),

          SettingsSection(
            title: 'Reading speed',
            children: [
              SettingSlider(
                label: 'Target speed',
                description: 'Words per minute at full pace.',
                value: s.targetWpm.toDouble(),
                min: 100,
                max: 1000,
                divisions: 36,
                valueLabel: '${s.targetWpm} wpm',
                onChanged: (v) =>
                    set((x) => x.copyWith(targetWpm: (v / 25).round() * 25)),
              ),
              SettingSegmented<int>(
                label: 'Speed step',
                description: 'How much a swipe changes the pace.',
                value: s.wpmStep,
                options: const [(10, '10'), (25, '25'), (50, '50')],
                onChanged: (v) => set((x) => x.copyWith(wpmStep: v)),
              ),
              SettingSlider(
                label: 'Resume ramp',
                description: 'Ease back up to speed after a pause.',
                value: s.rampSeconds,
                min: 0,
                max: 5,
                divisions: 10,
                valueLabel: '${s.rampSeconds.toStringAsFixed(1)} s',
                onChanged: (v) => set((x) => x.copyWith(rampSeconds: v)),
              ),
              SettingSlider(
                label: 'Rewind on resume',
                description: 'Words to replay when you continue.',
                value: s.lookbackWords.toDouble(),
                min: 0,
                max: 8,
                divisions: 8,
                valueLabel: '${s.lookbackWords}',
                onChanged: (v) =>
                    set((x) => x.copyWith(lookbackWords: v.round())),
              ),
            ],
          ),

          SettingsSection(
            title: 'Focus point',
            children: [
              SettingSwitch(
                label: 'Highlight pivot letter',
                description:
                    'Anchor each word on its optimal recognition point.',
                value: s.orpEnabled,
                onChanged: (v) => set((x) => x.copyWith(orpEnabled: v)),
              ),
              SettingSlider(
                label: 'Pivot position',
                description: 'How far into each word the anchor sits.',
                value: s.orpOffsetPct,
                min: 0.2,
                max: 0.5,
                divisions: 6,
                valueLabel: '${(s.orpOffsetPct * 100).round()}%',
                onChanged: (v) => set((x) => x.copyWith(orpOffsetPct: v)),
              ),
              SettingSwitch(
                label: 'Crosshairs',
                description: 'Vertical guides on the focus axis.',
                value: s.crosshairs,
                onChanged: (v) => set((x) => x.copyWith(crosshairs: v)),
              ),
            ],
          ),

          SettingsSection(
            title: 'Readability',
            children: [
              SettingSegmented<ReadingFont>(
                label: 'Reading font',
                value: s.readingFont,
                options: const [
                  (ReadingFont.serif, 'Serif'),
                  (ReadingFont.sans, 'Sans'),
                  (ReadingFont.openDyslexic, 'Dyslexic'),
                ],
                onChanged: (v) => set((x) => x.copyWith(readingFont: v)),
              ),
              SettingSlider(
                label: 'Word size',
                value: s.readingFontSize,
                min: 28,
                max: 80,
                divisions: 26,
                valueLabel: '${s.readingFontSize.round()} pt',
                onChanged: (v) => set((x) => x.copyWith(readingFontSize: v)),
              ),
              SettingSwitch(
                label: 'Bionic reading',
                description: 'Bold the leading part of each word.',
                value: s.bionicEnabled,
                onChanged: (v) => set((x) => x.copyWith(bionicEnabled: v)),
              ),
              if (s.bionicEnabled)
                SettingSlider(
                  label: 'Bionic strength',
                  value: s.bionicIntensity,
                  min: 0.3,
                  max: 0.7,
                  divisions: 8,
                  valueLabel: '${(s.bionicIntensity * 100).round()}%',
                  onChanged: (v) => set((x) => x.copyWith(bionicIntensity: v)),
                ),
            ],
          ),

          SettingsSection(
            title: 'Appearance',
            children: [
              SettingSegmented<KaThemeId>(
                label: 'Theme',
                value: s.themeId,
                options: const [
                  (KaThemeId.obsidian, 'Obsidian'),
                  (KaThemeId.atelier, 'Atelier'),
                  (KaThemeId.velocity, 'Velocity'),
                ],
                onChanged: (v) => set((x) => x.copyWith(themeId: v)),
              ),
              SettingSegmented<IrlenTint>(
                label: 'Colour overlay',
                description: 'A tint over the whole app to ease visual stress.',
                value: s.irlenTint,
                options: const [
                  (IrlenTint.off, 'Off'),
                  (IrlenTint.peach, 'Peach'),
                  (IrlenTint.mint, 'Mint'),
                  (IrlenTint.parchment, 'Sepia'),
                ],
                onChanged: (v) => set((x) => x.copyWith(irlenTint: v)),
              ),
              SettingSegmented<AppIconStyle>(
                label: 'Icons',
                description:
                    'Phosphor is a neutral, platform-agnostic set; Material '
                    'uses the built-in system glyphs.',
                value: s.iconStyle,
                options: const [
                  (AppIconStyle.phosphor, 'Phosphor'),
                  (AppIconStyle.material, 'Material'),
                ],
                onChanged: (v) => set((x) => x.copyWith(iconStyle: v)),
              ),
            ],
          ),

          SettingsSection(
            title: 'Pacing weights',
            children: [
              SettingSlider(
                label: 'Sentence-end pause',
                description: 'Extra dwell on . ! ?',
                value: s.punctEndMul,
                min: 1,
                max: 3,
                divisions: 20,
                valueLabel: '${s.punctEndMul.toStringAsFixed(2)}×',
                onChanged: (v) => set((x) => x.copyWith(punctEndMul: v)),
              ),
              SettingSlider(
                label: 'Clause pause',
                description: 'Extra dwell on , ; :',
                value: s.punctClauseMul,
                min: 1,
                max: 2.5,
                divisions: 15,
                valueLabel: '${s.punctClauseMul.toStringAsFixed(2)}×',
                onChanged: (v) => set((x) => x.copyWith(punctClauseMul: v)),
              ),
              SettingSlider(
                label: 'Long-word slowdown',
                description: 'Dwell for words of 12+ letters.',
                value: s.lengthMulLong,
                min: 1,
                max: 2.5,
                divisions: 15,
                valueLabel: '${s.lengthMulLong.toStringAsFixed(2)}×',
                onChanged: (v) => set((x) => x.copyWith(lengthMulLong: v)),
              ),
              SettingSlider(
                label: 'Common-word speedup',
                description: 'Race through the 2000 most frequent words.',
                value: s.freqMul,
                min: 0.5,
                max: 1,
                divisions: 10,
                valueLabel: '${s.freqMul.toStringAsFixed(2)}×',
                onChanged: (v) => set((x) => x.copyWith(freqMul: v)),
              ),
              SettingSlider(
                label: 'Name & number care',
                description: 'Slow for proper nouns and figures.',
                value: s.complexityMul,
                min: 1,
                max: 2,
                divisions: 10,
                valueLabel: '${s.complexityMul.toStringAsFixed(2)}×',
                onChanged: (v) => set((x) => x.copyWith(complexityMul: v)),
              ),
            ],
          ),

          SettingsSection(
            title: 'Sound',
            children: [
              SettingSwitch(
                label: 'Transition clicks',
                description: 'A soft tick as each word advances.',
                value: s.clicksEnabled,
                onChanged: (v) => set((x) => x.copyWith(clicksEnabled: v)),
              ),
              if (s.clicksEnabled)
                SettingSlider(
                  label: 'Click pitch',
                  value: s.clickPitch,
                  min: 0.5,
                  max: 2,
                  divisions: 15,
                  valueLabel: '${s.clickPitch.toStringAsFixed(2)}×',
                  onChanged: (v) => set((x) => x.copyWith(clickPitch: v)),
                ),
              SettingSegmented<NoiseType>(
                label: 'Background noise',
                value: s.noiseType,
                options: const [
                  (NoiseType.off, 'Off'),
                  (NoiseType.white, 'White'),
                  (NoiseType.pink, 'Pink'),
                  (NoiseType.brown, 'Brown'),
                ],
                onChanged: (v) => set((x) => x.copyWith(noiseType: v)),
              ),
              if (s.noiseType != NoiseType.off)
                SettingSlider(
                  label: 'Noise volume',
                  value: s.noiseVolume,
                  min: 0,
                  max: 1,
                  divisions: 10,
                  valueLabel: '${(s.noiseVolume * 100).round()}%',
                  onChanged: (v) => set((x) => x.copyWith(noiseVolume: v)),
                ),
            ],
          ),

          SettingsSection(
            title: 'Wellbeing',
            children: [
              SettingSwitch(
                label: '20-20-20 rest reminders',
                description:
                    'Every 20 min, a nudge to look 20 ft away for 20 s.',
                value: s.restRemindersEnabled,
                onChanged: (v) =>
                    set((x) => x.copyWith(restRemindersEnabled: v)),
              ),
              SettingSwitch(
                label: 'Pomodoro cycles',
                description: 'Structured work and break intervals.',
                value: s.pomodoroEnabled,
                onChanged: (v) => set((x) => x.copyWith(pomodoroEnabled: v)),
              ),
              if (s.pomodoroEnabled) ...[
                SettingSlider(
                  label: 'Work interval',
                  value: s.pomodoroWorkMinutes.toDouble(),
                  min: 10,
                  max: 60,
                  divisions: 10,
                  valueLabel: '${s.pomodoroWorkMinutes} min',
                  onChanged: (v) =>
                      set((x) => x.copyWith(pomodoroWorkMinutes: v.round())),
                ),
                SettingSlider(
                  label: 'Break interval',
                  value: s.pomodoroBreakMinutes.toDouble(),
                  min: 3,
                  max: 20,
                  divisions: 17,
                  valueLabel: '${s.pomodoroBreakMinutes} min',
                  onChanged: (v) =>
                      set((x) => x.copyWith(pomodoroBreakMinutes: v.round())),
                ),
              ],
            ],
          ),
        ],
      ),
    );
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
      margin: const EdgeInsets.only(top: 12),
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
