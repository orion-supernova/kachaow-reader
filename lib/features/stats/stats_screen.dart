import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../data/repositories/stats_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reading_stats.dart';
import '../../providers.dart';
import '../goals/goal_history_card.dart';
import '../goals/goal_wheel_picker.dart';
import '../pro/pro_badge.dart';
import 'stats_painters.dart';

/// The reading dashboard: today's goal ring, streaks, a 14-day chart,
/// lifetime figures, a calendar heatmap, and time per book — hand-painted
/// in the app's gauge language. Before the first session it becomes an
/// invitation instead of a wall of zeros.
///
/// A top-level tab in the home shell (no back button there); still works
/// pushed on its own, e.g. from a test or a deep link.
class StatsScreen extends ConsumerWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final stats = ref.watch(readingStatsProvider);
    final goalMinutes = ref.watch(
      settingsProvider.select((s) => s.dailyGoalMinutes),
    );
    // Free: today, the last 7 days, the streak, the goal and milestones.
    // Pro (advancedStats): 14 days, all-time figures, the 17-week heatmap
    // and time per book; free users get a locked teaser in their place.
    final full =
        !isProFeatureGated(ProFeature.advancedStats) ||
        ref.watch(proStatusProvider);
    final chartDays = full ? 14 : 7;

    final List<Widget> children = stats.when(
      error: (e, _) => [
        Padding(
          padding: const EdgeInsets.only(top: 60),
          child: Text(
            l10n.statsFailedToLoad('$e'),
            textAlign: TextAlign.center,
            style: ka.ui(size: 13.5, color: ka.inkMuted),
          ),
        ),
      ],
      loading: () => [
        Padding(
          padding: const EdgeInsets.only(top: 120),
          child: Center(
            child: Semantics(
              label: l10n.uiStatsLoading,
              child: const KaLoader(),
            ),
          ),
        ),
      ],
      data: (s) => _hasHistory(s)
          ? [
              _TodaySpread(stats: s, goalMinutes: goalMinutes),
              _StreakFigures(stats: s),
              const SizedBox(height: KaSpace.l),
              const GoalHistoryCard(),
              _ChartSection(
                stats: s,
                goalMinutes: goalMinutes,
                days: chartDays,
              ),
              _Section(
                title: l10n.sh2StatsAllTime,
                child: full
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _StatFigures(stats: s),
                          const _Heatmap(),
                          const _PerBook(),
                        ],
                      )
                    : _ProStatsTeaser(
                        preview: Column(
                          children: [
                            _StatFigures(stats: s),
                            const _Heatmap(),
                          ],
                        ),
                      ),
              ),
            ]
          : [
              _Welcome(goalMinutes: goalMinutes),
              _ChartSection(
                stats: s,
                goalMinutes: goalMinutes,
                days: chartDays,
                ghost: true,
              ),
              _PreviewGroup(pro: !full),
            ],
    );

    return KaPage(title: l10n.statsYourReading, children: children);
  }

  /// Anything read, ever (a sub-minute session still counts).
  static bool _hasHistory(ReadingStats s) =>
      s.totalMinutes > 0 ||
      s.totalWords > 0 ||
      s.longestStreak > 0 ||
      s.last14Days.any((d) => d.seconds > 0);
}

// ---- Sections ----------------------------------------------------------------

/// A section of the dashboard, set as a block of the page between rules:
/// a small-caps title (and an optional figure at its end) over the
/// content. No card.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.detail});

  final String title;
  final String? detail;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: KaGrid.section),
      child: KaRuledPanel(
        eyebrow: title,
        mark: detail == null
            ? null
            : Text(
                detail!,
                style: ka.tabular(ka.serif(size: 15, color: ka.inkMuted)),
              ),
        child: child,
      ),
    );
  }
}

/// A sub-heading inside a section ("Last 17 weeks", "Time per book").
class _SubHead extends StatelessWidget {
  const _SubHead(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: KaSpace.xxl, bottom: KaSpace.m),
    child: KaSmallCaps(text, header: true, size: 12),
  );
}

// ---- Today -------------------------------------------------------------------

/// Today, set like a spread: the goal ring (an ink line ending in the
/// dot) with the minutes in display numerals, and beside it where you
/// stand in a display line, a note, and "Edit goal".
class _TodaySpread extends ConsumerWidget {
  const _TodaySpread({required this.stats, required this.goalMinutes});

  final ReadingStats stats;
  final int goalMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final progress = goalMinutes <= 0 ? 0.0 : stats.minutesToday / goalMinutes;
    final met = progress >= 1;
    final left = (goalMinutes - stats.minutesToday).clamp(0, goalMinutes);
    return Padding(
      padding: const EdgeInsets.only(top: KaSpace.xl),
      child: KaRuledPanel(
        eyebrow: l10n.sh2StatsToday,
        padding: const EdgeInsets.symmetric(vertical: KaSpace.xl),
        child: Row(
          children: [
            // Long-press on the ring still edits the goal for those who
            // know it; the visible button is the discoverable way in.
            GestureDetector(
              onLongPress: () => showGoalPickerSheet(context, ref),
              child: _Ring(
                progress: progress,
                size: 124,
                semantics: l10n.uiStatsRingSemantics(
                  stats.minutesToday,
                  goalMinutes,
                ),
                center: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${stats.minutesToday}',
                      style: ka.tabular(ka.displayNumeral(40)),
                    ),
                    const SizedBox(height: KaSpace.xs),
                    KaSmallCaps(l10n.sh2StatsMinUnit, size: 11),
                  ],
                ),
              ),
            ),
            const SizedBox(width: KaSpace.xl),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    met ? l10n.sh2StatsGoalMet : l10n.sh2StatsToGo(left),
                    style: ka.display(size: 24).copyWith(height: 1.15),
                  ),
                  const SizedBox(height: KaSpace.xs),
                  Text(
                    met
                        ? l10n.sh2StatsGoalMetBody(
                            stats.minutesToday,
                            goalMinutes,
                          )
                        : l10n.sh2StatsOfGoal(goalMinutes),
                    style: ka.tabular(ka.marginNote),
                  ),
                  const SizedBox(height: KaSpace.s),
                  KaButton(
                    label: l10n.uiStatsEditGoal,
                    style: KaButtonStyle.plain,
                    onPressed: () => showGoalPickerSheet(context, ref),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The goal ring with a centred label, drawn as an ink line ending in the
/// pivot dot.
class _Ring extends StatelessWidget {
  const _Ring({
    required this.progress,
    required this.size,
    required this.center,
    this.semantics,
  });

  final double progress;
  final double size;
  final Widget center;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      label: semantics,
      excludeSemantics: semantics != null,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: progress),
          duration: KaMotion.duration(context, KaMotion.ambient),
          curve: KaMotion.standard,
          builder: (context, p, child) => CustomPaint(
            painter: GoalRingPainter(
              progress: p,
              track: ka.hairline,
              accent: ka.accent,
              ink: ka.ink,
              strokeWidth: KaRules.heavy,
            ),
            child: child,
          ),
          child: Center(child: center),
        ),
      ),
    );
  }
}

// ---- Welcome (no history yet) ----------------------------------------------

/// Before the first session: an empty ring with the dot waiting at the
/// top, an invitation, and the daily goal with a way to change it.
class _Welcome extends ConsumerWidget {
  const _Welcome({required this.goalMinutes});

  final int goalMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(top: KaSpace.xl),
      child: KaRuledPanel(
        padding: const EdgeInsets.symmetric(vertical: KaSpace.xxl),
        child: Column(
          children: [
            _Ring(
              progress: 0,
              size: 84,
              semantics: l10n.uiStatsRingSemantics(0, goalMinutes),
              center: Icon(
                context.glyphs.flameOutline,
                size: 26,
                color: ka.inkMuted,
              ),
            ),
            const SizedBox(height: KaSpace.l),
            Text(
              l10n.sh2StatsEmptyTitle,
              textAlign: TextAlign.center,
              style: ka.display(size: 24).copyWith(height: 1.2),
            ),
            const SizedBox(height: KaSpace.s),
            Text(
              l10n.sh2StatsEmptyBody,
              textAlign: TextAlign.center,
              style: ka.serif(size: 15, color: ka.inkMuted),
            ),
            const SizedBox(height: KaSpace.l),
            const KaRule.hairline(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${l10n.sh2StatsDailyGoal} · '
                    '${l10n.sh2FactGoal(goalMinutes)}',
                    style: ka.tabular(ka.serif(size: 15)),
                  ),
                ),
                KaButton(
                  label: l10n.uiStatsEditGoal,
                  style: KaButtonStyle.plain,
                  onPressed: () => showGoalPickerSheet(context, ref),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What the dashboard will show, as a quiet preview list.
class _PreviewGroup extends StatelessWidget {
  const _PreviewGroup({required this.pro});

  /// These all-time figures are Pro for this user: mark each.
  final bool pro;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final g = context.glyphs;
    return KaGroup(
      header: l10n.sh2StatsWhatYoullSee,
      margin: const EdgeInsets.only(top: KaGrid.section),
      dividerIndent: 46,
      children: [
        for (final (icon, title, sub) in [
          (g.clock, l10n.sh2StatsTotalTime, l10n.sh2StatsTrackTime),
          (g.words, l10n.sh2StatsWords, l10n.sh2StatsTrackWords),
          (g.pace, l10n.sh2StatsPace, l10n.sh2StatsTrackPace),
          (g.finished, l10n.sh2StatsFinished, l10n.sh2StatsTrackFinished),
        ])
          KaListRow(
            leading: KaIconBadge(icon: icon, color: ka.accent),
            title: title,
            subtitle: sub,
            trailing: pro
                ? const ProBadge(feature: ProFeature.advancedStats)
                : null,
          ),
      ],
    );
  }
}

// ---- Streaks -----------------------------------------------------------------

/// The current and the best streak, as figures between hairlines.
class _StreakFigures extends StatelessWidget {
  const _StreakFigures({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final lit = stats.currentStreak > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaFigureRow(
          figures: [
            KaFigure(
              value: '${stats.currentStreak}',
              label: lit
                  ? l10n.sh2StatsCurrentStreak
                  : l10n.sh2StatsStreakStart,
              note: l10n.sh2StatsDaysUnit(stats.currentStreak),
              size: 40,
              color: lit ? null : KaTheme.of(context).inkMuted,
            ),
            KaFigure(
              value: '${stats.longestStreak}',
              label: l10n.sh2StatsBestStreak,
              note: l10n.sh2StatsDaysUnit(stats.longestStreak),
              size: 40,
            ),
          ],
        ),
        const KaRule.hairline(),
      ],
    );
  }
}

// ---- 14-day chart ------------------------------------------------------------

class _ChartSection extends StatelessWidget {
  const _ChartSection({
    required this.stats,
    required this.goalMinutes,
    this.days = 14,
    this.ghost = false,
  });

  final ReadingStats stats;
  final int goalMinutes;

  /// How many of the last 14 days to chart (7 on the free app).
  final int days;
  final bool ghost;

  static int _weekdayOf(int dayKey) =>
      DateTime(dayKey ~/ 10000, (dayKey ~/ 100) % 100, dayKey % 100).weekday;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final weekdayLetters = l10n.statsWeekdayLetters.split(',');
    final all = stats.last14Days;
    final days = all.length > this.days
        ? all.sublist(all.length - this.days)
        : all;
    final labels = days
        .map((d) => weekdayLetters[_weekdayOf(d.dayKey) - 1])
        .toList();
    final goalSeconds = goalMinutes * 60;
    final totalSeconds = days.fold(0, (sum, d) => sum + d.seconds);
    // A painted chart is invisible to screen readers; summarise it.
    final summary = l10n.uiStatsBarChartSemantics(
      days.where((d) => d.seconds > 0).length,
      goalSeconds > 0 ? days.where((d) => d.seconds >= goalSeconds).length : 0,
      goalMinutes,
      stats.minutesToday,
    );
    final labelStyle = ka.smallCaps(size: 11, color: ka.inkFaint);
    final chart = Semantics(
      label: summary,
      image: true,
      child: CustomPaint(
        size: Size.infinite,
        painter: BarChartPainter(
          daySeconds: days.map((d) => d.seconds).toList(),
          dayLabels: labels,
          goalSeconds: goalSeconds,
          accent: ka.accent,
          hairline: ka.hairline,
          ink: ka.ink,
          labelStyle: labelStyle,
          todayLabelStyle: ka.smallCaps(size: 11, color: ka.accent),
          goalLabel: context.upper(l10n.sh2StatsGoalLabel),
          goalLabelStyle: ka.smallCaps(size: 10.5, color: ka.inkMuted),
          ghost: ghost,
        ),
      ),
    );
    return _Section(
      title: this.days >= 14 ? l10n.sh2StatsLast14 : l10n.sh2StatsLast7,
      detail: ghost ? null : formatMinutes(context, totalSeconds ~/ 60),
      child: SizedBox(
        height: 150,
        child: ghost
            ? Stack(
                fit: StackFit.expand,
                children: [
                  chart,
                  Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      l10n.sh2StatsEmptyChart,
                      textAlign: TextAlign.center,
                      style: ka.marginNote,
                    ),
                  ),
                ],
              )
            : chart,
      ),
    );
  }
}

// ---- Lifetime figures ----------------------------------------------------------

class _StatFigures extends ConsumerWidget {
  const _StatFigures({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final finished = ref.watch(booksFinishedProvider).value ?? 0;
    final figures = [
      KaFigure(
        value: formatMinutes(context, stats.totalMinutes),
        label: l10n.sh2StatsTotalTime,
      ),
      KaFigure(
        value: formatCount(context, stats.totalWords),
        label: l10n.sh2StatsWords,
      ),
      KaFigure(
        value: stats.avgWpm > 0
            ? formatCount(context, stats.avgWpm.round())
            : '–',
        note: stats.avgWpm > 0 ? l10n.sh2StatsWpmUnit : null,
        label: l10n.sh2StatsPace,
      ),
      KaFigure(
        value: formatCount(context, finished),
        label: l10n.sh2StatsFinished,
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        // Four across on wide windows, two by two on phones.
        final perRow = c.maxWidth >= 600 ? 4 : 2;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < figures.length; i += perRow) ...[
              if (i > 0) const KaRule.hairline(),
              KaFigureRow(figures: figures.sublist(i, i + perRow)),
            ],
          ],
        );
      },
    );
  }
}

// ---- Heatmap -----------------------------------------------------------------

class _Heatmap extends ConsumerWidget {
  const _Heatmap();

  static const _weeksShown = 17;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final totals = ref.watch(dayTotalsProvider).value ?? const [];
    final goal = ref.watch(settingsProvider.select((s) => s.dailyGoalMinutes));
    final byDay = {for (final t in totals) t.dayKey: t.seconds};

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Last column is the current (possibly partial) Monday-start week.
    final currentMonday = today.subtract(Duration(days: today.weekday - 1));
    final weeks = [
      for (var w = _weeksShown - 1; w >= 0; w--)
        [
          for (var d = 0; d < 7; d++)
            () {
              final day = currentMonday.add(Duration(days: d - w * 7));
              if (day.isAfter(today)) return -1;
              return byDay[StatsRepository.dayKeyOf(day)] ?? 0;
            }(),
        ],
    ];

    final l10n = AppLocalizations.of(context)!;
    final shown = [for (final w in weeks) ...w.where((s) => s >= 0)];
    final goalSeconds = goal * 60;
    Widget swatch(int seconds) => SizedBox.square(
      dimension: 12,
      child: CustomPaint(
        painter: HeatmapPainter(
          weeks: [List.filled(7, -1)..[0] = seconds],
          goalSeconds: goalSeconds,
          accent: ka.accent,
          empty: ka.inkFaint,
          ink: ka.ink,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SubHead(l10n.sh2StatsLastWeeks(_weeksShown)),
        Semantics(
          label: l10n.uiStatsHeatmapSemantics(
            _weeksShown,
            shown.where((s) => s > 0).length,
            goalSeconds > 0 ? shown.where((s) => s >= goalSeconds).length : 0,
          ),
          image: true,
          child: AspectRatio(
            aspectRatio: _weeksShown / 7.6,
            child: CustomPaint(
              size: Size.infinite,
              painter: HeatmapPainter(
                weeks: weeks,
                goalSeconds: goalSeconds,
                accent: ka.accent,
                empty: ka.inkFaint,
                ink: ka.ink,
              ),
            ),
          ),
        ),
        const SizedBox(height: KaSpace.m),
        ExcludeSemantics(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(l10n.sh2StatsLess, style: ka.marginNoteSmall),
              const SizedBox(width: KaSpace.s),
              for (final f in [0.0, 0.2, 0.5, 0.8, 1.0])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1),
                  child: swatch((f * math.max(goalSeconds, 60)).round()),
                ),
              const SizedBox(width: KaSpace.s),
              Text(l10n.sh2StatsMore, style: ka.marginNoteSmall),
            ],
          ),
        ),
      ],
    );
  }
}

// ---- Per-book list -------------------------------------------------------------

class _PerBook extends ConsumerWidget {
  const _PerBook();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final books = ref.watch(timePerBookProvider).value ?? const [];
    if (books.isEmpty) return const SizedBox.shrink();

    // Deleted books collapse into one quiet catch-all row at the bottom.
    final living = books.where((b) => b.title != null).toList();
    final removedSeconds = books
        .where((b) => b.title == null)
        .fold(0, (sum, b) => sum + b.seconds);
    final maxSeconds = books.first.seconds;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SubHead(l10n.sh2StatsPerBook),
        for (final (i, b) in living.take(8).indexed) ...[
          if (i > 0) const SizedBox(height: KaSpace.l),
          _BookTimeRow(
            title: b.title!,
            seconds: b.seconds,
            fraction: maxSeconds > 0 ? b.seconds / maxSeconds : 0,
          ),
        ],
        if (removedSeconds > 0) ...[
          if (living.isNotEmpty) const SizedBox(height: KaSpace.l),
          _BookTimeRow(
            title: l10n.statsRemovedBooks,
            seconds: removedSeconds,
            fraction: maxSeconds > 0 ? removedSeconds / maxSeconds : 0,
            muted: true,
          ),
        ],
      ],
    );
  }
}

/// A book and its time: the title in serif, the time as a folio, and an
/// ink line ending in the dot for its share.
class _BookTimeRow extends StatelessWidget {
  const _BookTimeRow({
    required this.title,
    required this.seconds,
    required this.fraction,
    this.muted = false,
  });

  final String title;
  final int seconds;
  final double fraction;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted
                      ? ka.serif(
                          size: 15,
                          color: ka.inkMuted,
                          style: FontStyle.italic,
                        )
                      : ka.serif(size: 15),
                ),
              ),
              const SizedBox(width: KaSpace.m),
              Text(
                formatMinutes(context, seconds ~/ 60),
                style: ka.tabular(ka.serif(size: 14, color: ka.inkMuted)),
              ),
            ],
          ),
          const SizedBox(height: KaSpace.s),
          KaDotProgress(
            value: fraction.clamp(0.03, 1.0),
            color: muted ? ka.inkFaint : ka.ink,
          ),
        ],
      ),
    );
  }
}

// ---- Pro teaser ----------------------------------------------------------------

/// What a free user sees in place of the Pro figures: their own all-time
/// figures and calendar, softly blurred, under a ruled panel with the Pro
/// seal, a line on what Pro shows and "See with Pro" (the paywall for
/// [ProFeature.advancedStats]).
class _ProStatsTeaser extends ConsumerWidget {
  const _ProStatsTeaser({required this.preview});

  final Widget preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Stack(
      key: const ValueKey('stats-pro-teaser'),
      alignment: Alignment.center,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(
            child: Opacity(
              opacity: 0.5,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                child: preview,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.xl),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: KaPaper(
              vignette: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: KaSpace.l),
                child: KaRuledPanel(
                  padding: const EdgeInsets.symmetric(vertical: KaSpace.xl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ProBadge(),
                      const SizedBox(height: KaSpace.m),
                      Text(
                        l10n.ob4HeadlineStats,
                        textAlign: TextAlign.center,
                        style: ka.display(size: 22).copyWith(height: 1.2),
                      ),
                      const SizedBox(height: KaSpace.s),
                      Text(
                        l10n.stProTeaserBody,
                        textAlign: TextAlign.center,
                        style: ka.serif(size: 15, color: ka.inkMuted),
                      ),
                      const SizedBox(height: KaSpace.l),
                      KaButton(
                        key: const ValueKey('stats-see-with-pro'),
                        label: l10n.stProTeaserCta,
                        glyph: const KaMark.seal(size: 17),
                        onPressed: () => ProPaywall.ensure(
                          context,
                          ref,
                          ProFeature.advancedStats,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---- Formatting ------------------------------------------------------------------

String formatMinutes(BuildContext context, int minutes) {
  final l10n = AppLocalizations.of(context)!;
  if (minutes < 60) return '$minutes${l10n.unitMinuteShort}';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0
      ? '$h${l10n.unitHourShort}'
      : '$h${l10n.unitHourShort} $m${l10n.unitMinuteShort}';
}

/// A count in the app's locale: grouped below 10 000 ("9,412" / "9.412"),
/// compact above it ("12.4K" / "12,4 B").
String formatCount(BuildContext context, int n) {
  final locale = Localizations.localeOf(context).toString();
  if (n < 10000) return NumberFormat.decimalPattern(locale).format(n);
  return NumberFormat.compact(locale: locale).format(n);
}
