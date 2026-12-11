import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/pro/typography_tiers.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/theme/page_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_app_mark.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../library/import_flow.dart';
import '../pro/pro_badge.dart';
import '../pro/pro_glyphs.dart';
import '../reader/reader_chrome.dart' show ReaderSurface, readerSurfaceOf;

import '../reader/typography_controls.dart' show pageThemeLabel;
import '../settings/previews/mode_previews.dart';
import '../settings/previews/preview_paint.dart';
import 'goal_reminders.dart';
import 'onboarding_kit.dart';
import 'sample_book.dart';

/// The make-it-yours steps: goal and favourite mode, look and language,
/// reading-speed calibration, the reminder ask, and the first book.

const kGoalChoices = [5, 10, 15, 20, 30, 45, 60];

// ---------------------------------------------------------------------------
// Rhythm: daily goal + favourite mode
// ---------------------------------------------------------------------------

String surfaceTitle(AppLocalizations l10n, ReaderSurface s) => switch (s) {
  ReaderSurface.read => l10n.readingModeNormal,
  ReaderSurface.listen => l10n.readingModeAudio,
  ReaderSurface.guided => l10n.readingModeBook,
  ReaderSurface.kaChaow => l10n.readingModeKaChaow,
};

String surfaceLine(AppLocalizations l10n, ReaderSurface s) => switch (s) {
  ReaderSurface.read => l10n.ob4ModeReadLine,
  ReaderSurface.listen => l10n.ob4ModeListenLine,
  ReaderSurface.guided => l10n.ob4ModeGuidedLine,
  ReaderSurface.kaChaow => l10n.ob4ModeKaChaowLine,
};

/// Settings for "my favourite way to read is [s]".
AppSettings withSurface(AppSettings x, ReaderSurface s) => switch (s) {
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
};

class RhythmStep extends ConsumerWidget {
  const RhythmStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final s = ref.watch(settingsProvider);
    final surface = readerSurfaceOf(s.readingMode, s.kaChaowStyle);
    void update(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);

    return ObStepFrame(
      eyebrow: l10n.ob4PersonalEyebrow,
      title: l10n.ob4RhythmTitle,
      body: l10n.ob4RhythmBody,
      scrollable: true,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Label(l10n.ob4GoalLabel),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in kGoalChoices)
                ObChip(
                  key: ValueKey('ob-goal-$m'),
                  label: l10n.ob4Minutes(m),
                  selected: s.dailyGoalMinutes == m,
                  onTap: () => update((x) => x.copyWith(dailyGoalMinutes: m)),
                ),
            ],
          ),
          const SizedBox(height: 22),
          _Label(l10n.ob4FavouriteLabel),
          for (final r in ReaderSurface.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ObChoiceTile(
                key: ValueKey('ob-mode-${r.name}'),
                selected: surface == r,
                dense: true,
                onTap: () => update((x) => withSurface(x, r)),
                title: surfaceTitle(l10n, r),
                subtitle: surfaceLine(l10n, r),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 58,
                    height: 44,
                    child: ColoredBox(
                      color: ka.fill,
                      child: ExcludeSemantics(
                        child: ModePreview(surface: r, settings: s),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: onNext,
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Text(
        context.upper(text),
        style: ka
            .ui(size: 12, weight: FontWeight.w700, color: ka.inkMuted)
            .copyWith(letterSpacing: 1.1),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Look: identity, page, language
// ---------------------------------------------------------------------------

class LookStep extends ConsumerWidget {
  const LookStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final s = ref.watch(settingsProvider);
    final pro = ref.watch(proStatusProvider);
    void update(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);
    final look = PreviewLook(s);

    String themeName(KaThemeId id) => switch (id) {
      KaThemeId.obsidian => l10n.obsidian,
      KaThemeId.atelier => l10n.atelier,
      KaThemeId.velocity => l10n.velocity,
    };
    String themeLine(KaThemeId id) => switch (id) {
      KaThemeId.obsidian => l10n.ob4ThemeObsidianLine,
      KaThemeId.atelier => l10n.ob4ThemeAtelierLine,
      KaThemeId.velocity => l10n.ob4ThemeVelocityLine,
    };

    return ObStepFrame(
      eyebrow: l10n.ob4PersonalEyebrow,
      title: l10n.ob4LookTitle,
      body: l10n.ob4LookBody,
      scrollable: true,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // A live sample of the page with the current choices.
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              color: look.paper,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.ty3SampleTitle,
                    style: readingTextStyle(
                      s.readingFont,
                      size: 18,
                      color: look.ink,
                      weight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l10n.ty3SampleText1,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: readingTextStyle(
                      s.readingFont,
                      size: 15,
                      color: look.ink,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          _Label(l10n.ob4ThemeLabel),
          for (final id in KaThemeId.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ObChoiceTile(
                key: ValueKey('ob-theme-${id.name}'),
                selected: s.themeId == id,
                dense: true,
                onTap: () => update((x) => x.copyWith(themeId: id)),
                title: themeName(id),
                subtitle: themeLine(id),
                leading: _ThemeSwatch(theme: KaTheme.forId(id)),
              ),
            ),
          const SizedBox(height: 14),
          _Label(l10n.ob4PageLabel),
          SizedBox(
            // The swatch plus its label, which grows with the text size.
            height: 62 + MediaQuery.textScalerOf(context).scale(16),
            child: ListView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              children: [
                // The free pages only: no paywall in the middle of
                // onboarding. A Pro user (redoing it) sees them all.
                for (final id in PageThemeId.values)
                  if (pro || !pageThemeIsPro(id))
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: _PageSwatch(
                        key: ValueKey('ob-page-${id.name}'),
                        id: id,
                        base: KaTheme.forId(s.themeId),
                        selected: s.pageTheme == id,
                        label: pageThemeLabel(l10n, id),
                        pro: pageThemeIsPro(id),
                        onTap: () => update((x) => x.copyWith(pageTheme: id)),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Label(l10n.language),
          KaSegmented<String>(
            value: s.localeCode,
            options: [('en', l10n.english), ('tr', l10n.turkish)],
            onChanged: (c) => update(
              (x) => x.copyWith(localeCode: c, followSystemLanguage: false),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.ob4LookFootnote,
            style: ka.ui(size: 12.5, color: ka.inkFaint),
          ),
        ],
      ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: onNext,
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.theme});
  final KaTheme theme;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: theme.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.hairline, width: 1),
      ),
      alignment: Alignment.center,
      child: Text(
        'Aa',
        style: TextStyle(
          fontFamily: 'Fraunces',
          fontSize: 17,
          fontWeight: FontWeight.w600,
          color: theme.ink,
        ),
      ),
    );
  }
}

class _PageSwatch extends StatelessWidget {
  const _PageSwatch({
    super.key,
    required this.id,
    required this.base,
    required this.selected,
    required this.label,
    required this.onTap,
    this.pro = false,
  });

  final PageThemeId id;
  final KaTheme base;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  /// A Pro page (only offered to Pro users): carries the Pro badge.
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final (paper, ink) = pageThemeSwatch(base, id);
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: KaPressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        pressedScale: 0.94,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 48,
              height: 52,
              decoration: BoxDecoration(
                color: paper,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: selected ? ka.accent : ka.ink.withValues(alpha: 0.12),
                  width: selected ? 2 : 1,
                ),
              ),
              alignment: Alignment.center,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(
                    child: Text(
                      'Aa',
                      style: TextStyle(
                        fontFamily: 'Literata',
                        fontSize: 15,
                        color: ink,
                      ),
                    ),
                  ),
                  if (pro)
                    const Positioned(
                      top: 2,
                      right: 2,
                      child: ProBadge(compact: true),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            ExcludeSemantics(
              child: Text(
                label,
                style: ka.ui(
                  size: 11.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Speed calibration
// ---------------------------------------------------------------------------

/// Words per minute for [words] read in [elapsed].
int measuredWpm(int words, Duration elapsed) {
  final minutes = elapsed.inMilliseconds / 60000;
  if (minutes <= 0) return 0;
  return (words / minutes).round();
}

/// The Ka-Chaow speed to start at for a measured page-reading speed:
/// RSVP removes eye travel, so most readers are comfortable ~20% faster.
/// Rounded to the reader's 25-wpm steps and kept within 150–700.
int suggestedKaChaowWpm(int measured) {
  final raw = measured * 1.2;
  final stepped = (raw / 25).round() * 25;
  return stepped.clamp(150, 700);
}

/// Faster than this over the passage means it was skimmed, not read.
const int kImplausibleWpm = 1200;

enum _SpeedPhase { ready, reading, result }

class SpeedStep extends ConsumerStatefulWidget {
  const SpeedStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  ConsumerState<SpeedStep> createState() => _SpeedStepState();
}

class _SpeedStepState extends ConsumerState<SpeedStep> {
  _SpeedPhase _phase = _SpeedPhase.ready;
  final Stopwatch _watch = Stopwatch();
  int _measured = 0;
  bool _tooFast = false;

  void _start() {
    Haptics.press();
    _watch
      ..reset()
      ..start();
    setState(() {
      _phase = _SpeedPhase.reading;
      _tooFast = false;
    });
  }

  void _finish(String passage) {
    _watch.stop();
    final words = passage
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .length;
    final wpm = measuredWpm(words, _watch.elapsed);
    Haptics.press();
    setState(() {
      if (wpm > kImplausibleWpm) {
        _tooFast = true;
        _phase = _SpeedPhase.ready;
      } else {
        _measured = wpm;
        _phase = _SpeedPhase.result;
      }
    });
  }

  void _use() {
    final wpm = suggestedKaChaowWpm(_measured);
    ref
        .read(settingsProvider.notifier)
        .update((x) => x.copyWith(targetWpm: wpm));
    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final s = ref.watch(settingsProvider);
    final look = PreviewLook(s);
    final passage = l10n.ob4CalibrationText;

    final Widget primary;
    final Widget? secondary;
    switch (_phase) {
      case _SpeedPhase.ready:
        primary = KaButton(
          key: const ValueKey('ob-speed-start'),
          label: l10n.ob4SpeedStart,
          large: true,
          expand: true,
          onPressed: _start,
        );
        secondary = ObTextAction(
          label: l10n.ob4SpeedSkip,
          onTap: widget.onNext,
        );
      case _SpeedPhase.reading:
        primary = KaButton(
          key: const ValueKey('ob-speed-done'),
          label: l10n.ob4SpeedDone,
          large: true,
          expand: true,
          onPressed: () => _finish(passage),
        );
        secondary = null;
      case _SpeedPhase.result:
        primary = KaButton(
          key: const ValueKey('ob-speed-use'),
          label: l10n.ob4SpeedUse(suggestedKaChaowWpm(_measured)),
          large: true,
          expand: true,
          onPressed: _use,
        );
        secondary = ObTextAction(label: l10n.ob4SpeedAgain, onTap: _start);
    }

    final reading = _phase == _SpeedPhase.reading;
    final textBlock = AnimatedOpacity(
      opacity: _phase == _SpeedPhase.ready ? 0.0 : 1.0,
      duration: const Duration(milliseconds: 260),
      child: Text(
        passage,
        style: readingTextStyle(
          s.readingFont,
          size: 16.5,
          color: look.ink,
          height: 1.55,
        ),
      ),
    );

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Container(
        color: look.paper,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Stack(
          children: [
            textBlock,
            if (_phase == _SpeedPhase.ready)
              Positioned.fill(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        KaGlyphs.timer,
                        size: 30,
                        color: look.ink.withValues(alpha: 0.55),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _tooFast ? l10n.ob4SpeedTooFast : l10n.ob4SpeedHidden,
                        textAlign: TextAlign.center,
                        style: ka
                            .ui(
                              size: 14,
                              color: look.ink.withValues(alpha: 0.7),
                            )
                            .copyWith(height: 1.35),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final result = _phase == _SpeedPhase.result
        ? Container(
            key: const ValueKey('ob-speed-result'),
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ka.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                Icon(KaGlyphs.gaugeFill, size: 28, color: ka.accent),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.ob4SpeedResult(_measured),
                        style: ka
                            .ui(size: 16, weight: FontWeight.w700)
                            .copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        l10n.ob4SpeedResultBody(suggestedKaChaowWpm(_measured)),
                        style: ka
                            .ui(size: 13, color: ka.inkMuted)
                            .copyWith(height: 1.35),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();

    return ObStepFrame(
      eyebrow: l10n.ob4PersonalEyebrow,
      title: l10n.ob4SpeedTitle,
      body: reading ? l10n.ob4SpeedReading : l10n.ob4SpeedBody,
      scrollable: true,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [card, result],
      ),
      primary: primary,
      secondary: secondary,
    );
  }
}

// ---------------------------------------------------------------------------
// Reminder
// ---------------------------------------------------------------------------

const kReminderTimes = [(8, 0), (12, 30), (18, 0), (21, 0)];

class ReminderStep extends ConsumerStatefulWidget {
  const ReminderStep({super.key, required this.onNext});

  final VoidCallback onNext;

  @override
  ConsumerState<ReminderStep> createState() => _ReminderStepState();
}

class _ReminderStepState extends ConsumerState<ReminderStep> {
  late (int, int) _time = () {
    final r = ref.read(reminderProvider);
    return (r.hour, r.minute);
  }();
  bool _asking = false;

  Future<void> _enable() async {
    if (_asking) return;
    setState(() => _asking = true);
    final l10n = AppLocalizations.of(context)!;
    final ok = await ref
        .read(reminderProvider.notifier)
        .enable(_time.$1, _time.$2);
    if (!mounted) return;
    setState(() => _asking = false);
    if (!ok) {
      KaToast.show(
        context,
        message: l10n.ob4ReminderDenied,
        icon: context.icons.info,
      );
    }
    widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final goal = ref.watch(settingsProvider.select((s) => s.dailyGoalMinutes));
    final ml = MaterialLocalizations.of(context);
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    String fmt((int, int) t) => ml.formatTimeOfDay(
      TimeOfDay(hour: t.$1, minute: t.$2),
      alwaysUse24HourFormat: use24,
    );
    return ObStepFrame(
      eyebrow: l10n.ob4PersonalEyebrow,
      title: l10n.ob4ReminderTitle,
      body: l10n.ob4ReminderBody(goal),
      visual: _NotificationMock(
        title: l10n.ob4ReminderNoteTitle,
        body: l10n.ob4ReminderNoteBody(goal),
        time: fmt(_time),
      ),
      extra: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in kReminderTimes)
            ObChip(
              key: ValueKey('ob-time-${t.$1}-${t.$2}'),
              label: fmt(t),
              selected: _time == t,
              onTap: () => setState(() => _time = t),
            ),
        ],
      ),
      primary: KaButton(
        key: const ValueKey('ob-reminder-on'),
        label: l10n.ob4ReminderCta,
        icon: KaGlyphs.bellRingingFill,
        large: true,
        expand: true,
        onPressed: _asking ? null : _enable,
      ),
      secondary: ObTextAction(
        key: const ValueKey('ob-reminder-skip'),
        label: l10n.ob4NotNow,
        onTap: widget.onNext,
      ),
    );
  }
}

/// A lock-screen notification, as the reminder will look.
class _NotificationMock extends StatelessWidget {
  const _NotificationMock({
    required this.title,
    required this.body,
    required this.time,
  });

  final String title;
  final String body;
  final String time;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final glass = KaGlass(
      borderRadius: BorderRadius.circular(22),
      tint: ka.surfaceRaised,
      opacity: 0.92,
      shadow: true,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const KaAppMark(size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 14.5, weight: FontWeight.w700),
                        ),
                      ),
                      Text(time, style: ka.ui(size: 12, color: ka.inkFaint)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    body,
                    style: ka
                        .ui(size: 13.5, color: ka.inkMuted)
                        .copyWith(height: 1.3),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    // A lock-screen moment: the time, then the nudge sliding in.
    // The clock only shows when the stage is tall enough for it.
    final note = LayoutBuilder(
      builder: (context, c) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.maxHeight >
              190 * MediaQuery.textScalerOf(context).scale(1)) ...[
            Text(
              time,
              style: ka.display(size: 44).copyWith(color: ka.inkMuted),
            ),
            const SizedBox(height: 18),
          ],
          IntrinsicHeight(child: glass),
        ],
      ),
    );
    return ObStage(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: reduce
                ? note
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 650),
                    curve: Curves.easeOutBack,
                    builder: (_, v, child) => Opacity(
                      opacity: v.clamp(0, 1),
                      child: Transform.translate(
                        offset: Offset(0, -30 * (1 - v)),
                        child: child,
                      ),
                    ),
                    child: note,
                  ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// First book
// ---------------------------------------------------------------------------

class FirstBookStep extends ConsumerStatefulWidget {
  const FirstBookStep({
    super.key,
    required this.onNext,
    required this.onBookAdded,
    this.addedTitle,
  });

  final VoidCallback onNext;
  final void Function(String id, String title) onBookAdded;

  /// The book added earlier in this flow, if any.
  final String? addedTitle;

  @override
  ConsumerState<FirstBookStep> createState() => _FirstBookStepState();
}

class _FirstBookStepState extends ConsumerState<FirstBookStep> {
  bool _busy = false;

  Future<void> _sample() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context)!;
    final code = ref.read(settingsProvider).localeCode;
    setState(() => _busy = true);
    Haptics.tap();
    try {
      final title = l10n.ob4SampleTitle;
      final id = await ref.read(addSampleBookProvider)(
        localeCode: code,
        title: title,
      );
      widget.onBookAdded(id, title);
    } catch (e) {
      if (mounted) {
        KaToast.show(
          context,
          message: l10n.ob4SampleFailed,
          icon: context.icons.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    Haptics.tap();
    // One book, and a duplicate's "Open existing" hands its id back
    // instead of opening the reader mid-onboarding.
    final id = await runImportFlow(
      context,
      ref,
      allowMultiple: false,
      openExistingInReader: false,
    );
    if (id == null || !mounted) return;
    final book = await ref.read(libraryRepositoryProvider).getBook(id);
    widget.onBookAdded(id, book?.title ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final added = widget.addedTitle;

    Widget option({
      required Key key,
      required IconData glyph,
      required Color hue,
      required String title,
      required String line,
      required VoidCallback onTap,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: KaPressable(
        key: key,
        onTap: onTap,
        pressedScale: 0.98,
        borderRadius: BorderRadius.circular(18),
        semanticLabel: title,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ka.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ka.ink.withValues(alpha: 0.06)),
          ),
          child: Row(
            children: [
              KaIconBadge(icon: glyph, color: hue, size: 40),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: ka.ui(size: 16, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      line,
                      style: ka
                          .ui(size: 13, color: ka.inkMuted)
                          .copyWith(height: 1.3),
                    ),
                  ],
                ),
              ),
              Icon(context.icons.chevronRight, size: 16, color: ka.inkFaint),
            ],
          ),
        ),
      ),
    );

    return ObStepFrame(
      eyebrow: l10n.ob4AlmostEyebrow,
      title: l10n.ob4BookTitle,
      body: l10n.ob4BookBody,
      scrollable: true,
      extra: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (added != null)
            Container(
              key: const ValueKey('ob-book-added'),
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF3B9878).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Icon(
                    KaGlyphs.checkCircleFill,
                    color: const Color(0xFF3B9878),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.ob4BookAdded(added),
                      style: ka.ui(size: 14.5, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          option(
            key: const ValueKey('ob-book-sample'),
            glyph: KaGlyphs.bookOpenTextFill,
            hue: const Color(0xFFE0703F),
            title: l10n.ob4BookSample,
            line: l10n.ob4BookSampleLine,
            onTap: _sample,
          ),
          option(
            key: const ValueKey('ob-book-import'),
            glyph: KaGlyphs.fileArrowUpFill,
            hue: const Color(0xFF4A79CF),
            title: l10n.ob4BookImport,
            line: l10n.ob4BookImportLine,
            onTap: _import,
          ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.ob4BookAdding,
                textAlign: TextAlign.center,
                style: ka.ui(size: 13, color: ka.inkMuted),
              ),
            ),
        ],
      ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: added != null ? l10n.ob4Continue : l10n.ob4BookLater,
        style: added != null ? KaButtonStyle.primary : KaButtonStyle.tonal,
        large: true,
        expand: true,
        onPressed: widget.onNext,
      ),
    );
  }
}
