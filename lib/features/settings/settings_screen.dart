import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../social/social_settings_group.dart';
import '../../l10n/app_localizations.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_gallery.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_app_mark.dart';
import '../../core/widgets/ka_page.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../goals/goal_wheel_picker.dart';
import '../onboarding/goal_reminders.dart';
import '../onboarding/onboarding_settings.dart';
import '../highlights_export/export_settings_screen.dart';
import '../pro/pro_actions.dart';
import '../pro/pro_config.dart';
import '../pro/pro_glyphs.dart';
import '../pro/pro_settings.dart';
import '../reader/line_guide_controls.dart';
import '../reader/reader_chrome.dart' show ReaderSurface, readerSurfaceOf;
import '../reader/typography_controls.dart';
import '../reader/typography_presets.dart';
import '../support/report_issue_screen.dart';
import 'contact_us.dart';
import 'licenses_screen.dart';
import 'previews/mode_previews.dart';
import 'previews/pacing_previews.dart';
import 'previews/page_turn_previews.dart';
import 'previews/preview_clock.dart';
import 'previews/preview_demos.dart';
import 'previews/preview_widgets.dart';
import 'previews/wellbeing_previews.dart';
import 'settings_search.dart';
import 'settings_widgets.dart';
import 'style_picker.dart';
import 'theme_picker.dart';
import 'voice_settings_screen.dart';
import '../../core/theme/ka_pigments.dart';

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

  /// The category's badge glyph (filled, white on its hue).
  IconData icon(BuildContext context) {
    final g = context.glyphs;
    return switch (this) {
      SettingsCategory.reading => g.reading,
      SettingsCategory.pages => g.pages,
      SettingsCategory.pacing => g.pacing,
      SettingsCategory.display => g.display,
      SettingsCategory.audio => g.audio,
      SettingsCategory.wellbeing => g.wellbeing,
      SettingsCategory.about => g.about,
    };
  }

  /// One calm, distinct hue per category, tuned to sit well on both the
  /// warm Atelier paper and the dark identities.
  Color get hue => switch (this) {
    SettingsCategory.reading => KaPigments.persimmon,
    SettingsCategory.pages => KaPigments.ochre,
    SettingsCategory.pacing => KaPigments.sea,
    SettingsCategory.display => KaPigments.blue,
    SettingsCategory.audio => KaPigments.violet,
    SettingsCategory.wellbeing => KaPigments.rose,
    SettingsCategory.about => KaPigments.slate,
  };
}

/// Settings index: a search well, the Ka-Chaow Pro card, then titled
/// sections in the order a reader reaches for them — Reading, Listening,
/// Goals & reminders, App, Getting started, Support and About last. Each
/// category row shows its current value and opens its own page. Typing in the search well swaps the index for matching
/// settings; picking one opens its page scrolled to the row. Lives as a
/// top-level tab in the home shell (no back button there), but still works
/// pushed on its own.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _search = SettingsSearchController();

  @override
  void initState() {
    super.initState();
    // Rebuild only when the query changes (focus changes repaint the field
    // on their own).
    _search.text.addListener(_onQuery);
  }

  String _lastQuery = '';
  void _onQuery() {
    final q = _search.query;
    if (q == _lastQuery) return;
    _lastQuery = q;
    setState(() {});
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final q = _search.query;
    // A drag on the page (results or index) drops the keyboard, as in the
    // system Settings apps.
    return NotificationListener<ScrollStartNotification>(
      onNotification: (n) {
        if (n.dragDetails != null) _search.dismissKeyboard();
        return false;
      },
      child: KaPage(
        title: l10n.settings,
        children: [
          const SizedBox(height: 10),
          SettingsSearchField(controller: _search),
          if (q.isEmpty) ...[
            const ProSettingsCard(),
            const _SettingsIndex(),
          ] else
            ..._results(context, l10n, q),
        ],
      ),
    );
  }

  List<Widget> _results(BuildContext context, AppLocalizations l10n, String q) {
    final hits = searchSettings<SettingsCategory>(
      settingsSearchIndex(l10n),
      q,
      (c) => c.title(context),
    );
    if (hits.isEmpty) {
      final ka = KaTheme.of(context);
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 40, 8, 0),
          child: Text(
            l10n.pv3SearchEmpty(q),
            textAlign: TextAlign.center,
            style: ka.ui(size: 15, color: ka.inkMuted),
          ),
        ),
      ];
    }
    return [
      KaGroup(
        header: l10n.pv3SearchResults,
        dividerIndent: 60,
        children: [
          for (final e in hits.take(40))
            KaListRow(
              leading: KaIconBadge(
                icon: e.category.icon(context),
                color: e.category.hue,
              ),
              title: e.label,
              subtitle: e.category.title(context),
              onTap: () {
                _search.dismissKeyboard();
                Navigator.of(context).push(
                  KaPageRoute(
                    builder: (_) => SettingsCategoryScreen(
                      category: e.category,
                      focus: e.target,
                      openAdvanced: e.advanced,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    ];
  }
}

/// Every setting a reader might search for, by the name and one-liner
/// shown on its row.
List<SettingsSearchEntry<SettingsCategory>> settingsSearchIndex(
  AppLocalizations l10n,
) {
  SettingsSearchEntry<SettingsCategory> e(
    SettingsCategory c,
    String label, [
    String? desc,
    String? jumpTo,
    bool advanced = false,
  ]) => SettingsSearchEntry(
    category: c,
    label: label,
    description: desc,
    jumpTo: jumpTo,
    advanced: advanced,
  );
  const r = SettingsCategory.reading;
  const pg = SettingsCategory.pages;
  const pc = SettingsCategory.pacing;
  const d = SettingsCategory.display;
  const a = SettingsCategory.audio;
  const w = SettingsCategory.wellbeing;
  const ab = SettingsCategory.about;
  return [
    e(r, l10n.pv3HowYouRead, l10n.pv3HowYouReadKeywords),
    e(r, l10n.readingModeNormal, l10n.pv3ModeReadBlurb, l10n.pv3HowYouRead),
    e(r, l10n.readingModeAudio, l10n.pv3ModeListenBlurb, l10n.pv3HowYouRead),
    e(r, l10n.readingModeBook, l10n.pv3ModeGuidedBlurb, l10n.pv3HowYouRead),
    e(r, l10n.readingModeKaChaow, l10n.pv3ModeKaChaowBlurb, l10n.pv3HowYouRead),
    e(r, l10n.targetSpeed, l10n.targetSpeedDesc),
    e(r, l10n.highlightPivot, l10n.highlightPivotDesc),
    e(r, l10n.pivotPosition, l10n.pivotPositionDesc, l10n.highlightPivot),
    e(r, l10n.crosshairs, l10n.crosshairsDesc),
    e(r, l10n.speedStep, l10n.speedStepDesc, null, true),
    e(r, l10n.resumeRamp, l10n.resumeRampDesc, null, true),
    e(r, l10n.rewindOnResume, l10n.rewindOnResumeDesc, null, true),
    e(pg, l10n.uiPageTurn, l10n.pv3TurnKeywords),
    e(pg, l10n.rdSpread, l10n.rdSpreadDesc),
    e(pg, l10n.rdBrightness, l10n.rdBrightnessDesc),
    e(pg, l10n.rdWarmLight, l10n.rdWarmLightDesc),
    e(pg, l10n.rdAutoWarm, l10n.rdAutoWarmDesc),
    e(pg, l10n.ty3Page, l10n.ty3PageThemeDesc),
    e(pg, l10n.uiBookTextSize, l10n.uiBookTextSizeDesc),
    e(pg, l10n.ty3Font, l10n.ty3FontDesc),
    e(pg, l10n.ty3Presets),
    e(pg, l10n.ty3TypeGroup, l10n.ty3CustomizeDesc),
    e(pg, l10n.uiLineGuide, l10n.uiLineGuideDesc),
    e(pc, l10n.pv3GroupPauses, l10n.uiCatPacingBlurb),
    e(pc, l10n.pv3GroupTricky, l10n.uiCatPacingBlurb),
    e(pc, l10n.sentenceEndPause, l10n.sentenceEndPauseDesc),
    e(pc, l10n.clausePause, l10n.clausePauseDesc),
    e(pc, l10n.longWordSlowdown, l10n.longWordSlowdownDesc),
    e(pc, l10n.nameNumberCare, l10n.nameNumberCareDesc),
    e(pc, l10n.commonWordSpeedup, l10n.commonWordSpeedupDesc),
    e(d, l10n.theme, l10n.uiThemeHint),
    e(d, l10n.colourOverlay, l10n.colourOverlayDesc),
    e(d, l10n.readingFont, l10n.uiReadingFontDesc),
    e(d, l10n.wordSize, l10n.uiWordSizeDesc),
    e(d, l10n.bionicReading, l10n.bionicReadingDesc),
    e(d, l10n.bionicStrength, l10n.uiBionicStrengthDesc, l10n.bionicReading),
    e(d, l10n.appLanguage, l10n.language),
    e(d, l10n.icons, null, null, true),
    e(a, l10n.transitionClicks, l10n.transitionClicksDesc),
    e(a, l10n.backgroundNoise, l10n.backgroundNoiseDesc),
    e(a, l10n.pv3NarrationVoice, l10n.pv3NarrationKeywords),
    e(w, l10n.dailyGoal, l10n.pv3GoalKeywords),
    e(w, l10n.restReminders, l10n.restRemindersDesc),
    e(w, l10n.pomodoro, l10n.pomodoroDesc),
    e(w, l10n.workInterval, null, l10n.pomodoro),
    e(w, l10n.breakInterval, null, l10n.pomodoro),
    e(ab, l10n.contactUs, l10n.contactUsKeywords),
    e(ab, l10n.rptTitle, l10n.rptKeywords),
  ];
}

/// The index's sections. Category rows carry a short current value
/// (pace, goal, theme, version) so the list reads as a summary too.
class _SettingsIndex extends ConsumerWidget {
  const _SettingsIndex();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    final reminders = ref.watch(goalReminderSchedulerProvider).isSupported;
    final themeName = switch (s.themeId) {
      KaThemeId.obsidian => l10n.obsidian,
      KaThemeId.atelier => l10n.atelier,
      KaThemeId.velocity => l10n.velocity,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // How you read and listen: the heart of the app, first and
        // unheaded (each row names itself).
        KaGroup(
          dividerIndent: 60,
          children: [
            _CategoryRow(
              category: SettingsCategory.reading,
              value: l10n.sh2FactPace(s.targetWpm),
            ),
            const _CategoryRow(category: SettingsCategory.pages),
            const _CategoryRow(category: SettingsCategory.pacing),
            const _CategoryRow(category: SettingsCategory.audio),
          ],
        ),
        KaGroup(
          header: l10n.setSecGoals,
          dividerIndent: 60,
          children: [
            _CategoryRow(
              category: SettingsCategory.wellbeing,
              value: '${s.dailyGoalMinutes} ${l10n.min}',
            ),
            if (reminders) const GoalReminderRow(),
          ],
        ),
        KaGroup(
          header: l10n.setSecApp,
          dividerIndent: 60,
          children: [
            _CategoryRow(category: SettingsCategory.display, value: themeName),
            appLanguageSetting(context, ref, s),
          ],
        ),
        const SocialSettingsGroup(),
        TourSettingsGroup(
          header: l10n.setSecGettingStarted,
          includeReminder: false,
        ),
        KaGroup(
          header: l10n.setSecSupport,
          dividerIndent: 60,
          children: [
            KaListRow(
              key: const ValueKey('settings-support-contact'),
              leading: KaIconBadge(
                icon: KaGlyphs.envelopeSimpleFill,
                color: KaPigments.blue,
              ),
              title: l10n.contactUs,
              subtitle: l10n.contactUsDesc,
              onTap: () => contactSupport(context),
            ),
            KaListRow(
              key: const ValueKey('settings-support-report'),
              leading: KaIconBadge(
                icon: KaGlyphs.wrenchFill,
                color: SettingsCategory.reading.hue,
              ),
              title: l10n.rptTitle,
              subtitle: l10n.rptRowDesc,
              onTap: () => openReportIssue(context),
            ),
            KaListRow(
              leading: KaIconBadge(
                icon: KaGlyphs.shieldCheckFill,
                color: KaPigments.sea,
              ),
              title: l10n.ob4Privacy,
              onTap: () => openProLink(context, ProLinks.privacy),
            ),
            KaListRow(
              leading: KaIconBadge(
                icon: KaGlyphs.fileTextFill,
                color: KaPigments.ochre,
              ),
              title: l10n.ob4Terms,
              onTap: () => openProLink(context, ProLinks.terms),
            ),
          ],
        ),
        const KaGroup(
          dividerIndent: 60,
          children: [
            _CategoryRow(category: SettingsCategory.about, value: kAppVersion),
          ],
        ),
      ],
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, this.value});

  final SettingsCategory category;

  /// A short current value shown before the chevron.
  final String? value;

  @override
  Widget build(BuildContext context) {
    return KaListRow(
      key: ValueKey('settings-category-${category.name}'),
      leading: KaIconBadge(icon: category.icon(context), color: category.hue),
      title: category.title(context),
      subtitle: category.blurb(context),
      value: value,
      chevron: true,
      onTap: () => Navigator.of(context).push(
        KaPageRoute(builder: (_) => SettingsCategoryScreen(category: category)),
      ),
    );
  }
}

/// "App language": System default (follow the device) / English / Türkçe.
/// Switches instantly; System re-reads the device's language.
SettingSegmented<String> appLanguageSetting(
  BuildContext context,
  WidgetRef ref,
  AppSettings s,
) {
  final l10n = AppLocalizations.of(context)!;
  return SettingSegmented<String>(
    key: const ValueKey('settings-app-language'),
    label: l10n.appLanguage,
    value: s.followSystemLanguage ? 'system' : s.localeCode,
    options: [
      ('system', l10n.appLanguageSystem),
      ('en', l10n.english),
      ('tr', l10n.turkish),
    ],
    onChanged: (v) {
      Haptics.tap();
      ref
          .read(settingsProvider.notifier)
          .update(
            (x) => v == 'system'
                ? x.copyWith(
                    followSystemLanguage: true,
                    localeCode: systemLanguageCode(
                      View.of(context).platformDispatcher.locales,
                    ),
                  )
                : x.copyWith(followSystemLanguage: false, localeCode: v),
          );
    },
  );
}

/// A single category's controls. Every committed change pushes an undo
/// entry with its own lifetime: three quick changes give three undo steps,
/// and each step silently expires on its own timer — so after a pause only
/// the recent changes remain undoable.
class SettingsCategoryScreen extends ConsumerStatefulWidget {
  const SettingsCategoryScreen({
    super.key,
    required this.category,
    this.focus,
    this.openAdvanced = false,
  });

  final SettingsCategory category;

  /// A row label to scroll to and light up (from Settings search).
  final String? focus;

  /// Open the page's Advanced section on arrival.
  final bool openAdvanced;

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

  /// Whether the page's rarely used options are showing.
  late bool _advancedOpen = widget.openAdvanced;

  /// Which pacing reason the Pacing preview points at: the last group
  /// touched.
  PacingFocus _pacingFocus = PacingFocus.all;

  /// The preview a setting the reader is tuning brought to life (speed,
  /// focus point, word size…), or null. While one plays, the page's other
  /// moving previews rest, so there is only ever one thing moving — never
  /// two word-flashers at once.
  Object? _spotlight;

  /// [PlayAfterChange.onPlayingChanged] for the preview keyed [key].
  ValueChanged<bool> _spot(Object key) => (playing) {
    if (!mounted) return;
    final next = playing ? key : (_spotlight == key ? null : _spotlight);
    if (next != _spotlight) setState(() => _spotlight = next);
  };

  /// Whether the preview keyed [key] may play now: [changed] says its
  /// setting was just adjusted.
  bool _lit(Object key, bool changed) =>
      changed && (_spotlight == null || _spotlight == key);

  /// The row a search jumped to, and a handle on the page's scroll view.
  final GlobalKey _focusKey = GlobalKey(debugLabel: 'settings-focus');
  final GlobalKey _probeKey = GlobalKey(debugLabel: 'settings-probe');

  @override
  void initState() {
    super.initState();
    if (widget.focus != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToFocus());
    }
  }

  /// Scrolls the focused row into view. The page builds lazily, so a row
  /// far down may not exist yet: step down until it does.
  Future<void> _jumpToFocus() async {
    final probe = _probeKey.currentContext;
    if (probe == null || !mounted) return;
    final position = Scrollable.of(probe).position;
    final reduce = MediaQuery.disableAnimationsOf(context);
    for (var i = 0; i < 40 && mounted; i++) {
      final target = _focusKey.currentContext;
      if (target != null && target.mounted) {
        await Scrollable.ensureVisible(
          target,
          alignment: 0.3,
          duration: reduce ? Duration.zero : KaMotion.slow,
          curve: Curves.easeOutCubic,
        );
        return;
      }
      if (position.pixels >= position.maxScrollExtent) return;
      position.jumpTo(
        math.min(
          position.maxScrollExtent,
          position.pixels + position.viewportDimension * 0.7,
        ),
      );
      await WidgetsBinding.instance.endOfFrame;
    }
  }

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
      _burstTimer = Timer(KaMotion.dwell, _commitBurst);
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
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    // A page-wide preview sits on top where one picture explains the whole
    // page: a page sample for Pages, the pacing tape for Pacing. Elsewhere
    // the previews live in the groups they explain.
    final Widget? preview = switch (widget.category) {
      SettingsCategory.pages => const _PagePreview(),
      SettingsCategory.pacing => PreviewCard(
        height: 172,
        tryAtTop: true,
        semanticLabel: l10n.pv3DemoPacingTitle,
        onTry: () => showPacingDemo(context, settings: s),
        child: PacingTapePreview(settings: s, focus: _pacingFocus),
      ),
      SettingsCategory.about => const _AboutHero(),
      _ => null,
    };
    final advanced = _advancedRows(s, l10n);

    return KaPage(
      title: widget.category.title(context),
      // Every page opens with its own line, set as the page's intro.
      intro: widget.category == SettingsCategory.pacing
          ? l10n.uiPacingIntro
          : widget.category.blurb(context),
      children: [
        SizedBox(key: _probeKey, height: preview != null ? 14 : 0),
        ?preview,
        for (final (label, rows) in _groups(s))
          KaGroup(header: label, children: _spotlit(label, rows)),
        if (advanced.isNotEmpty)
          KaGroup(
            children: [
              _AdvancedToggle(
                open: _advancedOpen,
                onTap: () => setState(() => _advancedOpen = !_advancedOpen),
              ),
              if (_advancedOpen) ..._spotlit(null, advanced),
            ],
          ),
      ],
    );
  }

  /// Wraps the row a search jumped to (or the first row of the group it
  /// named) so it can be scrolled to and lit up.
  List<Widget> _spotlit(String? header, List<Widget> rows) {
    final focus = widget.focus;
    if (focus == null) return rows;
    var hit = header == focus ? 0 : -1;
    if (hit < 0) {
      hit = rows.indexWhere((r) => _rowLabel(r) == focus);
    }
    if (hit < 0) return rows;
    return [
      for (final (i, r) in rows.indexed)
        i == hit
            ? KeyedSubtree(
                key: _focusKey,
                child: SettingsSpotlight(child: r),
              )
            : r,
    ];
  }

  static String? _rowLabel(Widget w) => switch (w) {
    SettingSwitch(:final label) => label,
    SettingSlider(:final label) => label,
    SettingRow(:final label) => label,
    SettingNavRow(:final label) => label,
    SettingSegmented(:final label) => label,
    _ => null,
  };

  /// Rarely needed knobs, folded under "Advanced" at the page's foot.
  List<Widget> _advancedRows(AppSettings s, AppLocalizations l10n) {
    return switch (widget.category) {
      SettingsCategory.reading => [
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
      SettingsCategory.display => [
        SettingSegmented<AppIconStyle>(
          label: l10n.icons,
          description: l10n.pv3IconsDesc,
          value: s.iconStyle,
          options: [
            (AppIconStyle.phosphor, l10n.phosphor),
            (AppIconStyle.material, l10n.material),
          ],
          onChanged: (v) => _set((x) => x.copyWith(iconStyle: v)),
        ),
      ],
      _ => const [],
    };
  }

  /// Switches the default reading surface, as the reader's mode switcher
  /// does (Guided is Ka-Chaow's book style under the hood).
  void _setSurface(ReaderSurface m) => _set(
    (x) => switch (m) {
      ReaderSurface.read => x.copyWith(readingMode: ReaderMode.normal),
      ReaderSurface.listen => x.copyWith(readingMode: ReaderMode.audio),
      ReaderSurface.guided => x.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: KaChaowStyle.book,
      ),
      ReaderSurface.kaChaow => x.copyWith(
        readingMode: ReaderMode.kaChaow,
        kaChaowStyle: x.kaChaowStyle == KaChaowStyle.book
            ? KaChaowStyle.word
            : x.kaChaowStyle,
      ),
    },
  );

  /// A page-turn choice, remembering the paged style for the reader's
  /// Pages / Scroll switch.
  static AppSettings _withTurn(AppSettings x, PageTurnStyle t) {
    if (isPagedTurnStyle(t)) {
      return x.copyWith(pageTurnStyle: t, lastPagedTurnStyle: t);
    }
    return x.copyWith(
      pageTurnStyle: t,
      lastPagedTurnStyle: isPagedTurnStyle(x.pageTurnStyle)
          ? x.pageTurnStyle
          : x.lastPagedTurnStyle,
    );
  }

  /// A slider in a pacing group: points the preview at that group's
  /// reason as it moves.
  void _pace(PacingFocus f, AppSettings Function(AppSettings) change) {
    if (_pacingFocus != f) setState(() => _pacingFocus = f);
    _set(change, burst: true);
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
      SettingsCategory.wellbeing => _wellbeingGroups(s, l10n),
      SettingsCategory.about => [(null, _aboutRows(l10n))],
    };
  }

  /// How you read: the four surfaces as animated tiles, the chosen one's
  /// own options, then speed and the focus point — each with a preview.
  List<(String?, List<Widget>)> _readingGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    final surface = readerSurfaceOf(s.readingMode, s.kaChaowStyle);
    final flash = s.kaChaowStyle == KaChaowStyle.sentence
        ? KaChaowStyle.sentence
        : KaChaowStyle.word;
    final options = <Widget>[
      if (surface == ReaderSurface.kaChaow)
        SettingSegmented<KaChaowStyle>(
          label: l10n.kaChaowGranularity,
          description: l10n.pv3FlashDesc,
          value: flash,
          options: [
            (KaChaowStyle.word, l10n.readingModeWord),
            (KaChaowStyle.sentence, l10n.readingModeSentence),
          ],
          onChanged: (v) => _set((x) => x.copyWith(kaChaowStyle: v)),
        ),
      if (surface == ReaderSurface.guided)
        SettingSegmented<HighlightGranularity>(
          label: l10n.bookHighlight,
          description: l10n.pv3GuidedHighlightDesc,
          value: s.bookGranularity,
          options: [
            (HighlightGranularity.word, l10n.readingModeWord),
            (HighlightGranularity.sentence, l10n.readingModeSentence),
          ],
          onChanged: (v) => _set((x) => x.copyWith(bookGranularity: v)),
        ),
      if (surface == ReaderSurface.kaChaow || surface == ReaderSurface.guided)
        SettingSwitch(
          label: l10n.focusModeOnPlay,
          description: l10n.focusModeOnPlayDesc,
          value: s.focusModeOnPlay,
          onChanged: (v) => _set((x) => x.copyWith(focusModeOnPlay: v)),
        ),
      if (surface == ReaderSurface.listen) const NarrationVoiceTile(),
      if (surface == ReaderSurface.read)
        SettingNavRow(
          label: l10n.pv3PagesLink,
          description: l10n.pv3PagesLinkDesc,
          onTap: () => Navigator.of(context).push(
            KaPageRoute(
              builder: (_) => const SettingsCategoryScreen(
                category: SettingsCategory.pages,
              ),
            ),
          ),
        ),
    ];
    return [
      (
        l10n.pv3HowYouRead,
        [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PreviewChoiceGrid(
                  semanticLabel: l10n.mode,
                  children: [
                    for (final m in ReaderSurface.values)
                      PreviewChoiceTile(
                        selected: surface == m,
                        label: surfaceName(l10n, m),
                        previewHeight: 92,
                        // Only the chosen way of reading moves; the others
                        // hold a still frame. It rests too while a tuned
                        // setting's own preview has the stage.
                        preview: ModePreview(
                          surface: m,
                          settings: s,
                          flashStyle: flash,
                          playing: surface == m && _spotlight == null,
                        ),
                        onTap: () => _setSurface(m),
                      ),
                  ],
                ),
                PreviewCaptionBar(
                  text: surfaceBlurb(l10n, surface),
                  onTry: () => showModeDemo(
                    context,
                    settings: s,
                    surface: surface,
                    title: surfaceName(l10n, surface),
                    hint: surfaceBlurb(l10n, surface),
                    onUse: _setSurface,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      if (options.isNotEmpty)
        (l10n.pv3OptionsFor(surfaceName(l10n, surface)), options),
      (
        l10n.pv3GroupSpeed,
        [
          PreviewRow(
            child: PreviewCard(
              height: 112,
              semanticLabel: l10n.pv3DemoSpeedTitle,
              onTry: () => showSpeedDemo(
                context,
                settings: s,
                onUse: (w) => _set((x) => x.copyWith(targetWpm: w)),
              ),
              // Rests on a word; plays while the speed is being tuned and
              // a few seconds after, so the change can be seen.
              child: PlayAfterChange(
                value: s.targetWpm,
                onPlayingChanged: _spot(#speed),
                builder: (context, changed) => RsvpPreview(
                  settings: s,
                  showSpeed: true,
                  crosshairs: false,
                  playing: _lit(#speed, changed),
                ),
              ),
            ),
          ),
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
        ],
      ),
      (
        l10n.focusPoint,
        [
          PreviewRow(
            caption: l10n.pv3FocusCaption,
            child: PreviewCard(
              height: 112,
              semanticLabel: l10n.pv3DemoFocusTitle,
              onTry: () => showFocusPointDemo(
                context,
                settings: s,
                onChanged: (v) => _set(
                  (x) => x.copyWith(orpOffsetPct: v, orpEnabled: true),
                  burst: true,
                ),
              ),
              child: PlayAfterChange(
                value: (s.orpOffsetPct, s.orpEnabled, s.crosshairs),
                onPlayingChanged: _spot(#focus),
                builder: (context, changed) => FocusPointPreview(
                  settings: s,
                  playing: _lit(#focus, changed),
                ),
              ),
            ),
          ),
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
        l10n.uiPageTurn,
        [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PreviewChoiceGrid(
                  semanticLabel: l10n.uiPageTurn,
                  children: [
                    for (final t in PageTurnStyle.values)
                      PreviewChoiceTile(
                        selected: s.pageTurnStyle == t,
                        label: pageTurnLabel(l10n, t),
                        previewHeight: 108,
                        // Only the chosen turn plays; the rest hold the
                        // turn caught halfway, which says it best.
                        preview: PageTurnPreview(
                          style: t,
                          settings: s,
                          playing: s.pageTurnStyle == t,
                        ),
                        onTap: () => _set((x) => _withTurn(x, t)),
                      ),
                  ],
                ),
                PreviewCaptionBar(
                  text: pageTurnBlurb(l10n, s.pageTurnStyle),
                  onTry: () => showPageTurnDemo(
                    context,
                    settings: s,
                    initial: s.pageTurnStyle,
                    onUse: (t) => _set((x) => _withTurn(x, t)),
                  ),
                ),
              ],
            ),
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
            divisions: (kMaxReaderDim * 20).round(),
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
      // Page theme, font, presets and the finer type: the same controls as
      // the reader's Themes & Settings sheet (typography_controls.dart).
      (
        l10n.ty3Page,
        [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: PageThemePicker(
              settings: s,
              onChanged: (v) => _set((x) => x.copyWith(pageTheme: v)),
            ),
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
            min: kMinBookFontSize,
            max: kMaxBookFontSize,
            divisions: (kMaxBookFontSize - kMinBookFontSize).round(),
            valueLabel: '${s.bookFontSize.round()} $pt',
            onChanged: (v) => _set(
              (x) => x.copyWith(bookFontSize: v.roundToDouble()),
              burst: true,
            ),
          ),
          SettingRow(
            stacked: true,
            label: l10n.ty3Font,
            description: l10n.ty3FontDesc,
            child: ReadingFontPicker(
              value: s.readingFont,
              onChanged: (f) => _set((x) => x.copyWith(readingFont: f)),
            ),
          ),
          SettingRow(
            stacked: true,
            label: l10n.ty3Presets,
            child: TypographyPresetRow(settings: s, onApply: _set),
          ),
        ],
      ),
      (
        l10n.ty3TypeGroup,
        [
          ...typographySettingsRows(context, s, _set),
          TypographyResetButton(
            settings: s,
            onReset: () => _set(resetTypography),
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
          if (s.lineGuideEnabled)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: LineGuideControls(settings: s, onChanged: _set),
            ),
        ],
      ),
      (
        null,
        [
          SettingRow(
            stacked: true,
            label: l10n.lg3Readout,
            description: l10n.lg3ReadoutDesc,
            child: PageReadoutControl(
              value: s.pageReadout,
              onChanged: (v) => _set((x) => x.copyWith(pageReadout: v)),
            ),
          ),
        ],
      ),
    ];
  }

  /// The pacing knobs, grouped by what they act on. Moving one points the
  /// preview's tape at the words it changes.
  List<(String?, List<Widget>)> _pacingGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    const d = AppSettings();
    return [
      (
        l10n.pv3GroupPauses,
        [
          SettingSlider(
            label: l10n.sentenceEndPause,
            description: l10n.sentenceEndPauseDesc,
            value: s.punctEndMul,
            min: 1,
            max: 3,
            divisions: 20,
            valueLabel: '${_dec(s.punctEndMul, 2)}×',
            onChanged: (v) => _pace(
              PacingFocus.punctuation,
              (x) => x.copyWith(punctEndMul: v),
            ),
          ),
          SettingSlider(
            label: l10n.clausePause,
            description: l10n.clausePauseDesc,
            value: s.punctClauseMul,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${_dec(s.punctClauseMul, 2)}×',
            onChanged: (v) => _pace(
              PacingFocus.punctuation,
              (x) => x.copyWith(punctClauseMul: v),
            ),
          ),
        ],
      ),
      (
        l10n.pv3GroupTricky,
        [
          SettingSlider(
            label: l10n.longWordSlowdown,
            description: l10n.longWordSlowdownDesc,
            value: s.lengthMulLong,
            min: 1,
            max: 2.5,
            divisions: 15,
            valueLabel: '${_dec(s.lengthMulLong, 2)}×',
            onChanged: (v) =>
                _pace(PacingFocus.tricky, (x) => x.copyWith(lengthMulLong: v)),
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
                _pace(PacingFocus.tricky, (x) => x.copyWith(complexityMul: v)),
          ),
        ],
      ),
      (
        l10n.pv3GroupCommon,
        [
          SettingSlider(
            label: l10n.commonWordSpeedup,
            description: l10n.commonWordSpeedupDesc,
            value: s.freqMul,
            min: 0.5,
            max: 1,
            divisions: 10,
            valueLabel: '${_dec(s.freqMul, 2)}×',
            onChanged: (v) =>
                _pace(PacingFocus.common, (x) => x.copyWith(freqMul: v)),
          ),
        ],
      ),
      (
        null,
        [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: KaButton(
              label: l10n.pv3ResetPacing,
              style: KaButtonStyle.plain,
              expand: true,
              onPressed: () {
                setState(() => _pacingFocus = PacingFocus.all);
                _set(
                  (x) => x.copyWith(
                    punctEndMul: d.punctEndMul,
                    punctClauseMul: d.punctClauseMul,
                    lengthMulLong: d.lengthMulLong,
                    complexityMul: d.complexityMul,
                    freqMul: d.freqMul,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ];
  }

  List<(String?, List<Widget>)> _displayGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    // The flashed word's preview grows with the word-size slider.
    final wordPreview = 16 + (s.readingFontSize - 28) / (80 - 28) * 22;
    return [
      (
        null,
        [
          SettingRow(
            stacked: true,
            label: l10n.appStyle,
            description: l10n.appStyleHint,
            child: StylePicker(
              value: s.appStyle,
              onChanged: (v) => _set((x) => x.copyWith(appStyle: v)),
            ),
          ),
          SettingRow(
            stacked: true,
            label: l10n.theme,
            description: l10n.uiThemeHint,
            child: ThemePicker(
              value: s.themeId,
              onChanged: (v) => _set((x) => x.copyWith(themeId: v)),
            ),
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
        ],
      ),
      (
        l10n.uiGroupFlashWord,
        [
          PreviewRow(
            child: PreviewCard(
              height: 124,
              child: PlayAfterChange(
                value: (
                  s.readingFontSize,
                  s.readingFont,
                  s.bionicEnabled,
                  s.themeId,
                ),
                onPlayingChanged: _spot(#word),
                builder: (context, changed) => RsvpPreview(
                  settings: s,
                  maxWordSize: wordPreview,
                  playing: _lit(#word, changed),
                ),
              ),
            ),
          ),
          SettingRow(
            stacked: true,
            label: l10n.readingFont,
            description: l10n.uiReadingFontDesc,
            child: ReadingFontPicker(
              value: s.readingFont,
              onChanged: (v) => _set((x) => x.copyWith(readingFont: v)),
            ),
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
          PreviewRow(
            child: PreviewCard(
              height: 104,
              semanticLabel: l10n.bionicReading,
              child: BionicPreview(settings: s),
            ),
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
        // The row names itself: a header saying the same would stutter.
        null,
        [
          // Switching language re-labels this very screen; an undo toast
          // in the old language would be odd, so it commits directly.
          appLanguageSetting(context, ref, s),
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

  List<(String?, List<Widget>)> _wellbeingGroups(
    AppSettings s,
    AppLocalizations l10n,
  ) {
    return [
      (
        l10n.pv3GroupGoal,
        [
          PreviewRow(
            child: PlayAfterChange(
              value: s.dailyGoalMinutes,
              onPlayingChanged: _spot(#goal),
              builder: (context, changed) => DailyGoalPreview(
                minutes: s.dailyGoalMinutes,
                playing: _lit(#goal, changed),
              ),
            ),
          ),
          // The same goal wheel as Stats and the celebration screen.
          SettingNavRow(
            label: l10n.dailyGoal,
            description: l10n.dailyGoalDesc,
            value: '${s.dailyGoalMinutes} ${l10n.min}',
            onTap: () => showGoalPickerSheet(context, ref),
          ),
        ],
      ),
      (
        l10n.pv3GroupBreaks,
        [
          PreviewRow(
            child: RestReminderPreview(enabled: s.restRemindersEnabled),
          ),
          SettingSwitch(
            label: l10n.restReminders,
            description: l10n.restRemindersDesc,
            value: s.restRemindersEnabled,
            onChanged: (v) => _set((x) => x.copyWith(restRemindersEnabled: v)),
          ),
          PreviewRow(
            child: PomodoroPreview(
              workMinutes: s.pomodoroWorkMinutes,
              breakMinutes: s.pomodoroBreakMinutes,
              enabled: s.pomodoroEnabled,
            ),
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
        ],
      ),
    ];
  }

  List<Widget> _aboutRows(AppLocalizations l10n) {
    return [
      SettingValueRow(label: l10n.uiVersion, value: kAppVersion),
      SettingNavRow(
        key: const ValueKey('settings-highlights-export'),
        label: l10n.hxSettingsRow,
        description: l10n.hxSettingsRowDesc,
        onTap: () => Navigator.of(
          context,
        ).push(KaPageRoute<void>(builder: (_) => const ExportSettingsScreen())),
      ),
      SettingNavRow(
        key: const ValueKey('settings-contact-us'),
        label: l10n.contactUs,
        description: l10n.contactUsDesc,
        onTap: () => contactSupport(context),
      ),
      SettingNavRow(
        key: const ValueKey('settings-report-issue'),
        label: l10n.rptTitle,
        description: l10n.rptRowDesc,
        onTap: () => openReportIssue(context),
      ),
      SettingNavRow(
        label: l10n.uiLicenses,
        description: l10n.uiLicensesDesc,
        onTap: () => Navigator.of(
          context,
        ).push(KaPageRoute<void>(builder: (_) => const LicensesScreen())),
      ),
      // The component catalogue, for whoever builds the app (never in a
      // release build).
      if (kDebugMode)
        SettingNavRow(
          key: const ValueKey('settings-component-gallery'),
          label: 'Component gallery',
          description: 'Every shared component, in this theme',
          onTap: () => Navigator.of(
            context,
          ).push(KaPageRoute<void>(builder: (_) => const KaGallery())),
        ),
    ];
  }
}

/// The About page's header: the app's mark, name and one-line promise.
class _AboutHero extends StatelessWidget {
  const _AboutHero();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          const KaAppMark(size: 84),
          const SizedBox(height: 16),
          Text(kAppName, style: ka.display(size: 24)),
          const SizedBox(height: 6),
          Text(
            l10n.uiAboutTagline,
            textAlign: TextAlign.center,
            style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// A slice of a book page (page theme, font and every type knob),
/// rendered with the reader's own tokens, so the
/// Pages knobs show their effect immediately.
class _PagePreview extends ConsumerWidget {
  const _PagePreview();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    // The shared live sample (page theme, font and every type knob). The
    // Line Guide has its own live preview in its group.
    return TypographySample(settings: s, maxHeight: 200);
  }
}

/// The reader's name for a surface (Read, Listen, Guided, Ka-Chaow).
String surfaceName(AppLocalizations l10n, ReaderSurface s) => switch (s) {
  ReaderSurface.read => l10n.readingModeNormal,
  ReaderSurface.listen => l10n.readingModeAudio,
  ReaderSurface.guided => l10n.readingModeBook,
  ReaderSurface.kaChaow => l10n.readingModeKaChaow,
};

/// What a surface gives you, in one line.
String surfaceBlurb(AppLocalizations l10n, ReaderSurface s) => switch (s) {
  ReaderSurface.read => l10n.pv3ModeReadBlurb,
  ReaderSurface.listen => l10n.pv3ModeListenBlurb,
  ReaderSurface.guided => l10n.pv3ModeGuidedBlurb,
  ReaderSurface.kaChaow => l10n.pv3ModeKaChaowBlurb,
};

/// What a page-turn style feels like, in one line.
String pageTurnBlurb(AppLocalizations l10n, PageTurnStyle s) => switch (s) {
  PageTurnStyle.curl => l10n.pv3TurnCurlBlurb,
  PageTurnStyle.slide => l10n.pv3TurnSlideBlurb,
  PageTurnStyle.fade => l10n.pv3TurnFadeBlurb,
  PageTurnStyle.scroll => l10n.pv3TurnScrollBlurb,
};

/// The "Advanced" disclosure at a page's foot.
class _AdvancedToggle extends StatelessWidget {
  const _AdvancedToggle({required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      expanded: open,
      child: KaPressable(
        pressedScale: 1,
        pressedOpacity: 0.55,
        onTap: onTap,
        child: SettingRow(
          label: l10n.pv3Advanced,
          description: l10n.pv3AdvancedDesc,
          child: AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: reduce ? Duration.zero : KaMotion.base,
            curve: Curves.easeOutCubic,
            child: Icon(
              context.icons.chevronDown,
              size: 18,
              color: ka.inkFaint,
            ),
          ),
        ),
      ),
    );
  }
}
