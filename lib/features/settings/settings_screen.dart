import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../l10n/app_localizations.dart';

import '../../core/constants.dart';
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

/// The tunable areas of the app — focused screens, each grouping related
/// knobs into labelled cards, so the index stays a short list and no screen
/// is an endless scroll. Ordered by how often a reader reaches for them:
/// how you read, how pages look, then the deeper tuning, the chrome, sound,
/// your goals, and finally About.
enum SettingsCategory {
  reading,
  pages,
  pacing,
  display,
  audio,
  wellbeing,
  about,
}

extension on SettingsCategory {
  String title(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      SettingsCategory.reading => l10n.uiCatReading,
      SettingsCategory.pages => l10n.uiCatPages,
      SettingsCategory.pacing => l10n.uiCatPacing,
      SettingsCategory.display => l10n.uiCatDisplay,
      SettingsCategory.audio => l10n.uiCatAudio,
      SettingsCategory.wellbeing => l10n.uiCatGoals,
      SettingsCategory.about => l10n.uiAbout,
    };
  }

  String blurb(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      SettingsCategory.reading => l10n.uiCatReadingBlurb,
      SettingsCategory.pages => l10n.uiCatPagesBlurb,
      SettingsCategory.pacing => l10n.uiCatPacingBlurb,
      SettingsCategory.display => l10n.uiCatDisplayBlurb,
      SettingsCategory.audio => l10n.uiCatAudioBlurb,
      SettingsCategory.wellbeing => l10n.settingsWellbeingBlurb,
      SettingsCategory.about => l10n.uiAboutBlurb,
    };
  }

  IconData icon(BuildContext context) {
    final icons = context.icons;
    return switch (this) {
      SettingsCategory.reading => icons.catReading,
      SettingsCategory.pages => icons.catPages,
      SettingsCategory.pacing => icons.catPacing,
      SettingsCategory.display => icons.catAppearance,
      SettingsCategory.audio => icons.catSound,
      SettingsCategory.wellbeing => icons.wellbeing,
      SettingsCategory.about => icons.info,
    };
  }
}

/// Settings index: a tidy list of categories, each opening its own screen.
/// Lives as a top-level tab in the home shell (no back button there), but
/// still works pushed on its own.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // About sits apart from the tuning categories, in its own small card.
    final tuning = SettingsCategory.values
        .where((c) => c != SettingsCategory.about)
        .toList();

    return Scaffold(
      appBar: AppBar(
        leading: Navigator.of(context).canPop() ? const KaBackButton() : null,
        automaticallyImplyLeading: false,
        title: Text(l10n.settings),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 40),
        children: [
          _CategoryCard(categories: tuning),
          const SizedBox(height: 20),
          const _CategoryCard(categories: [SettingsCategory.about]),
        ],
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.categories});

  final List<SettingsCategory> categories;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    // The clip + inner Material keep tile tap highlights rounded at the
    // card's corners instead of flashing square edges.
    return Container(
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

  /// The undo toast this screen raised, if it's still up.
  KaToastHandle? _toast;

  @override
  void dispose() {
    // The undo toast lives in the root overlay and would outlive this
    // screen; its onAction would then touch a disposed ref. Only *our*
    // toast goes — one raised elsewhere since then is left alone.
    _toast?.dismiss();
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
    _toast = KaToast.show(
      context,
      message: n == 1 ? l10n.settingChanged : l10n.settingsChangedCount(n),
      icon: context.icons.history,
      actionLabel: l10n.undo,
      duration: duration,
      onAction: _undoOne,
    );
  }

  /// Locale-aware decimal, e.g. 1.50 in English and 1,50 in Turkish.
  String _dec(double v, int digits) {
    final locale = Localizations.localeOf(context).toString();
    final pattern = digits == 0 ? '0' : '0.${'0' * digits}';
    return NumberFormat(pattern, locale).format(v);
  }

  String _pct(double fraction) {
    final locale = Localizations.localeOf(context).toString();
    return NumberFormat.percentPattern(locale).format(fraction);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    // Live previews sit where their inputs live: the flashed word for the
    // focus-point (Reading) and font/size/bionic (Display) groups, a page
    // sample for the book typography (Pages).
    final Widget? preview = switch (widget.category) {
      SettingsCategory.reading ||
      SettingsCategory.display => const _OrpPreview(),
      SettingsCategory.pages => const _PagePreview(),
      _ => null,
    };

    return Scaffold(
      appBar: AppBar(
        leading: const KaBackButton(),
        title: Text(widget.category.title(context)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          ?preview,
          if (widget.category == SettingsCategory.pacing)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 0),
              child: Text(
                l10n.uiPacingIntro,
                style: ka
                    .ui(size: 13)
                    .copyWith(color: ka.inkMuted, height: 1.45),
              ),
            ),
          SizedBox(height: preview != null ? 20 : 4),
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
              clipBehavior: Clip.antiAlias,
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
      SettingsCategory.reading => _readingGroups(s, l10n),
      SettingsCategory.pages => _pagesGroups(s, l10n),
      SettingsCategory.pacing => _pacingGroups(s, l10n),
      SettingsCategory.display => _displayGroups(s, l10n),
      SettingsCategory.audio => [(null, _audioRows(s, l10n))],
      SettingsCategory.wellbeing => [(null, _wellbeingRows(s, l10n))],
      SettingsCategory.about => [(null, _aboutRows(l10n))],
    };
  }

  List<(String?, List<Widget>)> _readingGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        l10n.uiGroupModeDefaults,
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
              description: l10n.pivotPositionDesc,
              value: s.orpOffsetPct,
              min: 0.2,
              max: 0.5,
              divisions: 6,
              valueLabel: _pct(s.orpOffsetPct),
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
      (
        l10n.uiGroupSpeedResume,
        [
          SettingSlider(
            label: l10n.targetSpeed,
            description: l10n.targetSpeedDesc,
            value: s.targetWpm.toDouble(),
            min: 100,
            max: 1000,
            divisions: 36,
            valueLabel: '${s.targetWpm} ${l10n.wpm}',
            onChanged: (v) => _set(
              (x) => x.copyWith(targetWpm: (v / 25).round() * 25),
              burst: true,
            ),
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
            // rampSeconds is seconds — this used to read "2.0 min".
            valueLabel: '${_dec(s.rampSeconds, 1)} ${l10n.uiUnitSecondsShort}',
            onChanged: (v) =>
                _set((x) => x.copyWith(rampSeconds: v), burst: true),
          ),
          SettingSlider(
            label: l10n.rewindOnResume,
            description: l10n.rewindOnResumeDesc,
            value: s.lookbackWords.toDouble(),
            min: 0,
            max: 8,
            divisions: 8,
            valueLabel: '${s.lookbackWords}',
            onChanged: (v) =>
                _set((x) => x.copyWith(lookbackWords: v.round()), burst: true),
          ),
        ],
      ),
    ];
  }

  /// Book-page typography and the Line Guide — shared by Read mode and the
  /// guided Ka-Chaow book view.
  List<(String?, List<Widget>)> _pagesGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    final pt = l10n.uiUnitPt;
    return [
      (
        null,
        [
          SettingSegmented<PageTurnStyle>(
            label: l10n.uiPageTurn,
            description: l10n.uiPageTurnDesc,
            value: s.pageTurnStyle,
            options: [
              (PageTurnStyle.curl, l10n.uiPageTurnCurl),
              (PageTurnStyle.slide, l10n.uiPageTurnSlide),
              (PageTurnStyle.fade, l10n.uiPageTurnFade),
              (PageTurnStyle.scroll, l10n.uiPageTurnScroll),
            ],
            onChanged: (v) => _set((x) => x.copyWith(pageTurnStyle: v)),
          ),
          SettingSegmented<PageSpread>(
            label: l10n.rdSpread,
            description: l10n.rdSpreadDesc,
            value: s.pageSpread,
            options: [
              (PageSpread.auto, l10n.rdSpreadAuto),
              (PageSpread.single, l10n.rdSpreadSingle),
              (PageSpread.double, l10n.rdSpreadDouble),
            ],
            onChanged: (v) => _set((x) => x.copyWith(pageSpread: v)),
          ),
        ],
      ),
      (
        l10n.rdLight,
        [
          SettingSlider(
            label: l10n.rdBrightness,
            description: l10n.rdBrightnessDesc,
            value: 1 - s.readerDim,
            min: 1 - kMaxReaderDim,
            max: 1,
            divisions: 12,
            valueLabel: _pct(1 - s.readerDim),
            onChanged: (v) => _set(
              (x) => x.copyWith(readerDim: ((1 - v) * 20).round() / 20),
              burst: true,
            ),
          ),
          SettingSlider(
            label: l10n.rdWarmLight,
            description: l10n.rdWarmLightDesc,
            value: s.warmLight,
            min: 0,
            max: 1,
            divisions: 20,
            valueLabel: _pct(s.warmLight),
            onChanged: (v) => _set(
              (x) => x.copyWith(warmLight: (v * 20).round() / 20),
              burst: true,
            ),
          ),
          SettingSwitch(
            label: l10n.rdAutoWarm,
            description: l10n.rdAutoWarmDesc,
            value: s.autoWarm,
            onChanged: (v) => _set((x) => x.copyWith(autoWarm: v)),
          ),
        ],
      ),
      (
        l10n.uiGroupText,
        [
          SettingSlider(
            label: l10n.uiBookTextSize,
            description: l10n.uiBookTextSizeDesc,
            value: s.bookFontSize,
            min: 12,
            max: 40,
            divisions: 28,
            valueLabel: '${s.bookFontSize.round()} $pt',
            onChanged: (v) => _set(
              (x) => x.copyWith(bookFontSize: v.roundToDouble()),
              burst: true,
            ),
          ),
          SettingSlider(
            label: l10n.uiBookLineSpacing,
            value: s.bookLineHeight,
            min: 1.1,
            max: 2.2,
            divisions: 22,
            valueLabel: '${_dec(s.bookLineHeight, 2)}×',
            onChanged: (v) => _set(
              (x) => x.copyWith(bookLineHeight: (v * 20).round() / 20),
              burst: true,
            ),
          ),
          SettingSlider(
            label: l10n.uiBookMargins,
            value: s.bookMargin,
            min: 8,
            max: 64,
            divisions: 14,
            valueLabel: '${s.bookMargin.round()} $pt',
            onChanged: (v) => _set(
              (x) => x.copyWith(bookMargin: v.roundToDouble()),
              burst: true,
            ),
          ),
          SettingSwitch(
            label: l10n.uiBookJustify,
            description: l10n.uiBookJustifyDesc,
            value: s.bookJustify,
            onChanged: (v) => _set((x) => x.copyWith(bookJustify: v)),
          ),
        ],
      ),
      (
        l10n.uiLineGuide,
        [
          SettingSwitch(
            label: l10n.uiLineGuide,
            description: l10n.uiLineGuideDesc,
            value: s.lineGuideEnabled,
            onChanged: (v) => _set((x) => x.copyWith(lineGuideEnabled: v)),
          ),
          if (s.lineGuideEnabled) ...[
            SettingSlider(
              label: l10n.uiLineGuideLines,
              value: s.lineGuideLines.toDouble(),
              min: 1,
              max: 5,
              divisions: 4,
              valueLabel: '${s.lineGuideLines}',
              onChanged: (v) => _set(
                (x) => x.copyWith(lineGuideLines: v.round()),
                burst: true,
              ),
            ),
            SettingSlider(
              label: l10n.uiLineGuideDim,
              value: s.lineGuideDim,
              min: 0.2,
              max: 0.85,
              divisions: 13,
              valueLabel: _pct(s.lineGuideDim),
              onChanged: (v) => _set(
                (x) => x.copyWith(lineGuideDim: (v * 20).round() / 20),
                burst: true,
              ),
            ),
            SettingSwitch(
              label: l10n.uiLineGuideAutoPace,
              description: l10n.uiLineGuideAutoPaceDesc,
              value: s.lineGuideAutoPace,
              onChanged: (v) => _set((x) => x.copyWith(lineGuideAutoPace: v)),
            ),
          ],
        ],
      ),
    ];
  }

  List<(String?, List<Widget>)> _pacingGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        l10n.uiGroupAdvancedPacing,
        [
          SettingSlider(
            label: l10n.sentenceEndPause,
            description: l10n.sentenceEndPauseDesc,
            value: s.punctEndMul,
            min: 1,
            max: 3,
            divisions: 20,
            valueLabel: '${_dec(s.punctEndMul, 2)}×',
            onChanged: (v) =>
                _set((x) => x.copyWith(punctEndMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.clausePause,
            description: l10n.clausePauseDesc,
            value: s.punctClauseMul,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${_dec(s.punctClauseMul, 2)}×',
            onChanged: (v) =>
                _set((x) => x.copyWith(punctClauseMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.longWordSlowdown,
            description: l10n.longWordSlowdownDesc,
            value: s.lengthMulLong,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${_dec(s.lengthMulLong, 2)}×',
            onChanged: (v) =>
                _set((x) => x.copyWith(lengthMulLong: v), burst: true),
          ),
          SettingSlider(
            label: l10n.commonWordSpeedup,
            description: l10n.commonWordSpeedupDesc,
            value: s.freqMul,
            min: 0.5,
            max: 1,
            divisions: 10,
            valueLabel: '${_dec(s.freqMul, 2)}×',
            onChanged: (v) => _set((x) => x.copyWith(freqMul: v), burst: true),
          ),
          SettingSlider(
            label: l10n.nameNumberCare,
            description: l10n.nameNumberCareDesc,
            value: s.complexityMul,
            min: 1,
            max: 2,
            divisions: 10,
            valueLabel: '${_dec(s.complexityMul, 2)}×',
            onChanged: (v) =>
                _set((x) => x.copyWith(complexityMul: v), burst: true),
          ),
        ],
      ),
    ];
  }

  List<(String?, List<Widget>)> _displayGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        null,
        [
          SettingSegmented<KaThemeId>(
            label: l10n.theme,
            description: l10n.uiThemeHint,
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
        l10n.uiGroupFlashWord,
        [
          SettingSegmented<ReadingFont>(
            label: l10n.readingFont,
            description: l10n.uiReadingFontDesc,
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
            description: l10n.uiWordSizeDesc,
            value: s.readingFontSize,
            min: 28,
            max: 80,
            divisions: 26,
            valueLabel: '${s.readingFontSize.round()} ${l10n.uiUnitPt}',
            onChanged: (v) =>
                _set((x) => x.copyWith(readingFontSize: v), burst: true),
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
              description: l10n.uiBionicStrengthDesc,
              value: s.bionicIntensity,
              min: 0.3,
              max: 0.7,
              divisions: 8,
              valueLabel: _pct(s.bionicIntensity),
              onChanged: (v) =>
                  _set((x) => x.copyWith(bionicIntensity: v), burst: true),
            ),
        ],
      ),
      (
        l10n.language,
        [
          // Switching language re-labels this very screen; an undo toast
          // in the old language would be odd, so it commits directly.
          SettingSegmented<String>(
            label: l10n.language,
            value: s.localeCode,
            options: [('en', l10n.english), ('tr', l10n.turkish)],
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .update((x) => x.copyWith(localeCode: v)),
          ),
        ],
      ),
    ];
  }

  List<Widget> _audioRows(AppSettings s, AppLocalizations l10n) {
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
          valueLabel: '${_dec(s.clickPitch, 2)}×',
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
          valueLabel: _pct(s.noiseVolume),
          onChanged: (v) =>
              _set((x) => x.copyWith(noiseVolume: v), burst: true),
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
          onChanged: (v) => _set(
            (x) => x.copyWith(pomodoroWorkMinutes: v.round()),
            burst: true,
          ),
        ),
        SettingSlider(
          label: l10n.breakInterval,
          description: l10n.breakIntervalDesc,
          value: s.pomodoroBreakMinutes.toDouble(),
          min: 3,
          max: 20,
          divisions: 17,
          valueLabel: '${s.pomodoroBreakMinutes} ${l10n.min}',
          onChanged: (v) => _set(
            (x) => x.copyWith(pomodoroBreakMinutes: v.round()),
            burst: true,
          ),
        ),
      ],
    ];
  }

  List<Widget> _aboutRows(AppLocalizations l10n) {
    final ka = KaTheme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        child: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: ka.accent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(kAppName, style: ka.display(size: 19)),
                  const SizedBox(height: 3),
                  Text(
                    l10n.uiAboutTagline,
                    style: ka
                        .ui(size: 12)
                        .copyWith(color: ka.inkMuted, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      SettingValueRow(label: l10n.uiVersion, value: kAppVersion),
      SettingNavRow(
        label: l10n.uiLicenses,
        description: l10n.uiLicensesDesc,
        onTap: () => showLicensePage(
          context: context,
          applicationName: kAppName,
          applicationVersion: kAppVersion,
        ),
      ),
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

    return ExcludeSemantics(
      child: Container(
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
      ),
    );
  }
}

/// A slice of a book page — text size, line spacing, margins, justification
/// and the Line Guide band — rendered with the reader's own tokens, so the
/// Pages knobs show their effect immediately.
class _PagePreview extends ConsumerWidget {
  const _PagePreview();

  /// The band sits on the second line, so there's dimmed text above it too.
  static const _bandStartLine = 1;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    const height = 172.0;
    const top = 16.0;
    final style = readingTextStyle(
      s.readingFont,
      size: s.bookFontSize,
      color: ka.readerInk,
      height: s.bookLineHeight,
    );
    final lineExtent = s.bookFontSize * s.bookLineHeight;
    final bandTop = top + lineExtent * _bandStartLine;
    final bandHeight = lineExtent * s.lineGuideLines;
    final dim = ka.readerCanvas.withValues(alpha: s.lineGuideDim);

    return ExcludeSemantics(
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: ka.readerCanvas,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: ka.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(s.bookMargin, top, s.bookMargin, 0),
              child: Text(
                l10n.uiPagePreviewText,
                textAlign: s.bookJustify ? TextAlign.justify : TextAlign.start,
                overflow: TextOverflow.clip,
                // The preview shows the exact size; system text scaling is
                // already applied to the real page by the reader.
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
            if (s.lineGuideEnabled) ...[
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: bandTop,
                child: ColoredBox(color: dim),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: bandTop + bandHeight,
                bottom: 0,
                child: ColoredBox(color: dim),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
