import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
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
import '../pro/pro_glyphs.dart';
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
              const SizedBox(height: 16),
              _TodayCard(stats: s, goalMinutes: goalMinutes),
              const SizedBox(height: 12),
              _StreakRow(stats: s),
              const SizedBox(height: 12),
              const GoalHistoryCard(),
              const SizedBox(height: 12),
              _ChartCard(stats: s, goalMinutes: goalMinutes, days: chartDays),
              _SectionLabel(l10n.sh2StatsAllTime),
              if (full) ...[
                _StatTiles(stats: s),
                const SizedBox(height: 12),
                const _HeatmapCard(),
                const _PerBookCard(),
              ] else
                _ProStatsTeaser(
                  preview: Column(
                    children: [
                      _StatTiles(stats: s),
                      const SizedBox(height: 12),
                      const _HeatmapCard(),
                    ],
                  ),
                ),
            ]
          : [
              const SizedBox(height: 16),
              _WelcomeCard(goalMinutes: goalMinutes),
              const SizedBox(height: 12),
              _ChartCard(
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

const _tabular = [FontFeature.tabularFigures()];

// ---- Today ---------------------------------------------------------------

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.stats, required this.goalMinutes});

  final ReadingStats stats;
  final int goalMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final progress = goalMinutes <= 0 ? 0.0 : stats.minutesToday / goalMinutes;
    final met = progress >= 1;
    final left = (goalMinutes - stats.minutesToday).clamp(0, goalMinutes);
    return _Card(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      child: Row(
        children: [
          // Long-press on the ring still edits the goal for those who know
          // it; the visible button is the discoverable way in.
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
                    style: ka
                        .ui(size: 34, weight: FontWeight.w700)
                        .copyWith(fontFeatures: _tabular, height: 1.05),
                  ),
                  Text(
                    l10n.sh2StatsMinUnit,
                    style: ka.ui(
                      size: 12.5,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.sh2StatsToday,
                  style: ka.ui(
                    size: 13,
                    weight: FontWeight.w600,
                    color: met ? ka.accent : ka.inkMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  met ? l10n.sh2StatsGoalMet : l10n.sh2StatsToGo(left),
                  style: ka.display(size: 22).copyWith(height: 1.15),
                ),
                const SizedBox(height: 4),
                Text(
                  met
                      ? l10n.sh2StatsGoalMetBody(
                          stats.minutesToday,
                          goalMinutes,
                        )
                      : l10n.sh2StatsOfGoal(goalMinutes),
                  style: ka
                      .ui(size: 13, color: ka.inkMuted)
                      .copyWith(height: 1.35, fontFeatures: _tabular),
                ),
                const SizedBox(height: 10),
                _EditGoalButton(
                  onPressed: () => showGoalPickerSheet(context, ref),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The goal ring with a centred label, sized for the dashboard.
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
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: semantics,
      excludeSemantics: semantics != null,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: progress),
          duration: still ? Duration.zero : const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, p, child) => CustomPaint(
            painter: GoalRingPainter(
              progress: p,
              track: ka.fill,
              accent: ka.accent,
              strokeWidth: size * 0.085,
            ),
            child: child,
          ),
          child: Center(child: center),
        ),
      ),
    );
  }
}

/// A small tonal pill: the visible way to change the daily goal. The hit
/// area is 44pt tall around the ~32pt pill.
class _EditGoalButton extends StatelessWidget {
  const _EditGoalButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final label = AppLocalizations.of(context)!.uiStatsEditGoal;
    return Semantics(
      button: true,
      label: label,
      onTap: onPressed,
      excludeSemantics: true,
      child: KaPressable(
        onTap: onPressed,
        haptic: false,
        pressedScale: 0.94,
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: KaA11y.minTarget(context)),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: 1,
            heightFactor: 1,
            child: Container(
              padding: const EdgeInsets.fromLTRB(11, 7, 14, 7),
              decoration: BoxDecoration(
                color: ka.fill,
                borderRadius: BorderRadius.circular(KaTheme.radiusPill),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(context.icons.edit, size: 14, color: ka.ink),
                  const SizedBox(width: 6),
                  Text(label, style: ka.ui(size: 13, weight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Welcome (no history yet) ----------------------------------------------

class _WelcomeCard extends ConsumerWidget {
  const _WelcomeCard({required this.goalMinutes});

  final int goalMinutes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    return _Card(
      padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
      child: Column(
        children: [
          SizedBox.square(
            dimension: 96,
            child: Stack(
              alignment: Alignment.center,
              children: [
                // A glow of accent behind the ring: an open invitation.
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        ka.accent.withValues(alpha: dark ? 0.22 : 0.14),
                        ka.accent.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
                _Ring(
                  progress: 0,
                  size: 78,
                  semantics: l10n.uiStatsRingSemantics(0, goalMinutes),
                  center: Icon(
                    context.glyphs.flame,
                    size: 28,
                    color: ka.accent,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.sh2StatsEmptyTitle,
            textAlign: TextAlign.center,
            style: ka.display(size: 22).copyWith(height: 1.2),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.sh2StatsEmptyBody,
            textAlign: TextAlign.center,
            style: ka.ui(size: 14, color: ka.inkMuted).copyWith(height: 1.45),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
            decoration: BoxDecoration(
              color: ka.fill,
              borderRadius: BorderRadius.circular(KaTheme.radiusPill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(context.glyphs.target, size: 15, color: ka.inkMuted),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    '${l10n.sh2StatsDailyGoal} · '
                    '${l10n.sh2FactGoal(goalMinutes)}',
                    style: ka
                        .ui(size: 13, weight: FontWeight.w600)
                        .copyWith(fontFeatures: _tabular),
                  ),
                ),
                const SizedBox(width: 4),
                KaIconButton(
                  icon: context.icons.edit,
                  size: 32,
                  iconSize: 14,
                  background: ka.surface,
                  tooltip: l10n.uiStatsEditGoal,
                  onPressed: () => showGoalPickerSheet(context, ref),
                ),
              ],
            ),
          ),
        ],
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
    final l10n = AppLocalizations.of(context)!;
    final g = context.glyphs;
    return KaGroup(
      header: l10n.sh2StatsWhatYoullSee,
      dividerIndent: 60,
      children: [
        for (final (icon, hue, title, sub) in [
          (g.clock, _Hues.time, l10n.sh2StatsTotalTime, l10n.sh2StatsTrackTime),
          (g.words, _Hues.words, l10n.sh2StatsWords, l10n.sh2StatsTrackWords),
          (g.pace, _Hues.pace, l10n.sh2StatsPace, l10n.sh2StatsTrackPace),
          (
            g.finished,
            _Hues.books,
            l10n.sh2StatsFinished,
            l10n.sh2StatsTrackFinished,
          ),
        ])
          KaListRow(
            leading: KaIconBadge(icon: icon, color: hue),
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

// ---- Streaks ---------------------------------------------------------------

class _StreakRow extends StatelessWidget {
  const _StreakRow({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final lit = stats.currentStreak > 0;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _StreakTile(
              icon: lit ? context.glyphs.flame : context.glyphs.flameOutline,
              iconColor: lit ? ka.accent : ka.inkFaint,
              glow: lit,
              value: stats.currentStreak,
              caption: lit
                  ? l10n.sh2StatsCurrentStreak
                  : l10n.sh2StatsStreakStart,
              semantics: lit
                  ? l10n.statsStreakDays(stats.currentStreak)
                  : l10n.sh2StatsStreakStart,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _StreakTile(
              icon: context.glyphs.trophy,
              iconColor: _Hues.trophy,
              value: stats.longestStreak,
              caption: l10n.sh2StatsBestStreak,
            ),
          ),
        ],
      ),
    );
  }
}

class _StreakTile extends StatelessWidget {
  const _StreakTile({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.caption,
    this.glow = false,
    this.semantics,
  });

  final IconData icon;
  final Color iconColor;
  final int value;
  final String caption;
  final bool glow;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return MergeSemantics(
      child: _Card(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: iconColor.withValues(alpha: glow ? 0.16 : 0.12),
              ),
              child: Icon(icon, size: 18, color: iconColor),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  '$value',
                  style: ka
                      .ui(size: 28, weight: FontWeight.w700)
                      .copyWith(fontFeatures: _tabular, height: 1),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    l10n.sh2StatsDaysUnit(value),
                    style: ka.ui(
                      size: 13,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              caption,
              semanticsLabel: semantics,
              style: ka
                  .ui(size: 12.5, color: ka.inkMuted)
                  .copyWith(height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- 14-day chart ----------------------------------------------------------

class _ChartCard extends StatelessWidget {
  const _ChartCard({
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
    final labelStyle = ka
        .ui(size: 11, weight: FontWeight.w500, color: ka.inkFaint)
        .copyWith(fontFeatures: _tabular);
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
          labelStyle: labelStyle,
          todayLabelStyle: labelStyle.copyWith(
            color: ka.accent,
            fontWeight: FontWeight.w700,
          ),
          goalLabel: l10n.sh2StatsGoalLabel,
          ghost: ghost,
          neutral: ka.ink.withValues(
            alpha: ka.brightness == Brightness.dark ? 0.2 : 0.14,
          ),
        ),
      ),
    );
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: _CardTitle(
                  this.days >= 14 ? l10n.sh2StatsLast14 : l10n.sh2StatsLast7,
                ),
              ),
              if (!ghost)
                Text(
                  formatMinutes(context, totalSeconds ~/ 60),
                  style: ka
                      .ui(size: 14, weight: FontWeight.w600, color: ka.inkMuted)
                      .copyWith(fontFeatures: _tabular),
                ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 150,
            child: ghost
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      chart,
                      Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: ka.fill,
                              borderRadius: BorderRadius.circular(
                                KaTheme.radiusPill,
                              ),
                            ),
                            child: Text(
                              l10n.sh2StatsEmptyChart,
                              textAlign: TextAlign.center,
                              style: ka.ui(
                                size: 13,
                                weight: FontWeight.w500,
                                color: ka.inkMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : chart,
          ),
        ],
      ),
    );
  }
}

// ---- Lifetime tiles --------------------------------------------------------

/// Badge hues for the dashboard's figures.
abstract final class _Hues {
  static const time = Color(0xFF4A79CF);
  static const words = Color(0xFF3B9878);
  static const pace = Color(0xFFE0703F);
  static const books = Color(0xFF8C60C8);
  static const trophy = Color(0xFFC49230);
}

class _StatTiles extends ConsumerWidget {
  const _StatTiles({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final g = context.glyphs;
    final finished = ref.watch(booksFinishedProvider).value ?? 0;
    final tiles = [
      _StatTile(
        icon: g.clock,
        hue: _Hues.time,
        value: formatMinutes(context, stats.totalMinutes),
        label: l10n.sh2StatsTotalTime,
      ),
      _StatTile(
        icon: g.words,
        hue: _Hues.words,
        value: formatCount(context, stats.totalWords),
        label: l10n.sh2StatsWords,
      ),
      _StatTile(
        icon: g.pace,
        hue: _Hues.pace,
        value: stats.avgWpm > 0
            ? formatCount(context, stats.avgWpm.round())
            : '–',
        unit: stats.avgWpm > 0 ? l10n.sh2StatsWpmUnit : null,
        label: l10n.sh2StatsPace,
      ),
      _StatTile(
        icon: g.finished,
        hue: _Hues.books,
        value: formatCount(context, finished),
        label: l10n.sh2StatsFinished,
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        // Four across on wide windows, a 2 × 2 grid on phones.
        final perRow = c.maxWidth >= 600 ? 4 : 2;
        final rows = <Widget>[];
        for (var i = 0; i < tiles.length; i += perRow) {
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + perRow; j++) ...[
                    if (j > i) const SizedBox(width: 12),
                    Expanded(child: tiles[j]),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          children: [
            for (final (i, r) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 12),
              r,
            ],
          ],
        );
      },
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.hue,
    required this.value,
    required this.label,
    this.unit,
  });

  final IconData icon;
  final Color hue;
  final String value;
  final String? unit;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return MergeSemantics(
      child: _Card(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            KaIconBadge(icon: icon, color: hue, size: 28),
            const SizedBox(height: 14),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    value,
                    style: ka
                        .ui(size: 24, weight: FontWeight.w700)
                        .copyWith(fontFeatures: _tabular, height: 1.1),
                  ),
                  if (unit != null) ...[
                    const SizedBox(width: 4),
                    Text(
                      unit!,
                      style: ka.ui(
                        size: 13,
                        weight: FontWeight.w600,
                        color: ka.inkMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: ka
                  .ui(size: 12.5, color: ka.inkMuted)
                  .copyWith(height: 1.3),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Heatmap ---------------------------------------------------------------

class _HeatmapCard extends ConsumerWidget {
  const _HeatmapCard();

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
    final empty = ka.fill;
    Widget swatch(Color c) => Container(
      width: 10,
      height: 10,
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(3),
      ),
    );
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardTitle(l10n.sh2StatsLastWeeks(_weeksShown)),
          const SizedBox(height: 14),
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
                  empty: empty,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  l10n.sh2StatsLess,
                  style: ka.ui(size: 11.5, color: ka.inkFaint),
                ),
                const SizedBox(width: 6),
                swatch(empty),
                for (final a in [0.25, 0.48, 0.72, 1.0])
                  swatch(ka.accent.withValues(alpha: a)),
                const SizedBox(width: 6),
                Text(
                  l10n.sh2StatsMore,
                  style: ka.ui(size: 11.5, color: ka.inkFaint),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Per-book list ---------------------------------------------------------

class _PerBookCard extends ConsumerWidget {
  const _PerBookCard();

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

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CardTitle(l10n.sh2StatsPerBook),
            const SizedBox(height: 14),
            for (final (i, b) in living.take(8).indexed) ...[
              if (i > 0) const SizedBox(height: 14),
              _BookTimeRow(
                title: b.title!,
                seconds: b.seconds,
                fraction: maxSeconds > 0 ? b.seconds / maxSeconds : 0,
              ),
            ],
            if (removedSeconds > 0) ...[
              if (living.isNotEmpty) const SizedBox(height: 14),
              _BookTimeRow(
                title: l10n.statsRemovedBooks,
                seconds: removedSeconds,
                fraction: maxSeconds > 0 ? removedSeconds / maxSeconds : 0,
                muted: true,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(
                  size: 14,
                  weight: FontWeight.w500,
                  color: muted ? ka.inkFaint : ka.ink,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatMinutes(context, seconds ~/ 60),
              style: ka
                  .ui(size: 13, weight: FontWeight.w600, color: ka.inkMuted)
                  .copyWith(fontFeatures: _tabular),
            ),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            height: 6,
            child: Stack(
              children: [
                Container(color: ka.fill),
                FractionallySizedBox(
                  widthFactor: fraction.clamp(0.03, 1.0),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: muted ? ka.inkFaint.withValues(alpha: 0.5) : null,
                      borderRadius: BorderRadius.circular(3),
                      gradient: muted
                          ? null
                          : LinearGradient(
                              colors: [
                                ka.accent.withValues(alpha: 0.55),
                                ka.accent,
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ---- Pro teaser --------------------------------------------------------------

/// What a free user sees in place of the Pro figures: their own all-time
/// tiles and heatmap, softly blurred, under a card with the Pro badge, a
/// line on what Pro shows and "See with Pro" (the paywall for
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
              opacity: 0.6,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                child: preview,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: _Card(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const ProBadge(),
                  const SizedBox(height: 12),
                  Text(
                    l10n.ob4HeadlineStats,
                    textAlign: TextAlign.center,
                    style: ka.ui(size: 17, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.stProTeaserBody,
                    textAlign: TextAlign.center,
                    style: ka
                        .ui(size: 13.5, color: ka.inkMuted)
                        .copyWith(height: 1.4),
                  ),
                  const SizedBox(height: 14),
                  KaButton(
                    key: const ValueKey('stats-see-with-pro'),
                    label: l10n.stProTeaserCta,
                    icon: KaGlyphs.sparkleFill,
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
      ],
    );
  }
}

// ---- Shared chrome & formatting ---------------------------------------------

/// The dashboard's card: a soft filled surface, no outline.
class _Card extends StatelessWidget {
  const _Card({
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(18, 16, 18, 16),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 14,
                  offset: const Offset(0, 1.5),
                ),
              ],
      ),
      child: child,
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Text(text, style: ka.ui(size: 15.5, weight: FontWeight.w700));
  }
}

/// A small caption between dashboard sections.
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
      child: Text(
        context.upper(text),
        style: ka
            .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
            .copyWith(letterSpacing: 0.6),
      ),
    );
  }
}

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
