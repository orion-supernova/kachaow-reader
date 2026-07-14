import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_back_button.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/repositories/stats_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../models/reading_stats.dart';
import '../../providers.dart';
import 'stats_painters.dart';

/// Full reading-stats surface: today's goal ring, streaks, a 14-day bar
/// chart, lifetime tiles, a calendar heatmap, and time per book — all
/// hand-painted in the app's gauge language.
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

    return Scaffold(
      backgroundColor: ka.canvas,
      appBar: AppBar(
        leading: const KaBackButton(),
        title: Text(l10n.statsYourReading),
      ),
      body: stats.when(
        error: (e, _) => Center(
          child: Text(
            l10n.statsFailedToLoad('$e'),
            style: ka.ui(size: 13).copyWith(color: ka.inkMuted),
          ),
        ),
        loading: () => const SizedBox.shrink(),
        data: (s) => ListView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
          children: [
            Center(child: _TodayRing(stats: s, goalMinutes: goalMinutes)),
            const SizedBox(height: 26),
            _StreakRow(stats: s),
            const SizedBox(height: 14),
            _Card(
              title: l10n.statsLast14Days,
              child: SizedBox(
                height: 132,
                child: _BarChart(stats: s, goalMinutes: goalMinutes),
              ),
            ),
            const SizedBox(height: 14),
            _StatTiles(stats: s),
            const SizedBox(height: 14),
            const _HeatmapCard(),
            const SizedBox(height: 14),
            const _PerBookCard(),
          ],
        ),
      ),
    );
  }
}

// ---- Today ring ----------------------------------------------------------

class _TodayRing extends ConsumerWidget {
  const _TodayRing({required this.stats, required this.goalMinutes});

  final ReadingStats stats;
  final int goalMinutes;

  Future<void> _editGoal(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    final l10n = AppLocalizations.of(context)!;
    final result = await showKaInputDialog(
      context,
      title: l10n.statsDailyGoalTitle,
      initial: '$goalMinutes',
      hint: '5–120',
      confirmLabel: l10n.statsSetGoal,
    );
    final minutes = int.tryParse(result ?? '');
    if (minutes == null) return;
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(dailyGoalMinutes: minutes.clamp(5, 120)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final progress = goalMinutes <= 0
        ? 0.0
        : stats.minutesToday / goalMinutes;
    final met = progress >= 1;
    return GestureDetector(
      onLongPress: () => _editGoal(context, ref),
      child: Column(
        children: [
          SizedBox(
            width: 168,
            height: 168,
            child: CustomPaint(
              painter: GoalRingPainter(
                progress: progress,
                track: ka.hairline,
                accent: ka.accent,
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${stats.minutesToday}',
                      style: ka
                          .display(size: 44, weight: FontWeight.w600)
                          .copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                    Text(
                      l10n.statsMinToday,
                      style: ka
                          .ui(size: 9.5, weight: FontWeight.w600)
                          .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => _editGoal(context, ref),
            child: Text(
              met
                  ? l10n.statsGoalMet(goalMinutes)
                  : l10n.statsOfGoal(goalMinutes),
              style: ka
                  .ui(size: 12.5)
                  .copyWith(color: met ? ka.accent : ka.inkMuted),
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Streak row ----------------------------------------------------------

class _StreakRow extends StatelessWidget {
  const _StreakRow({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final lit = stats.currentStreak > 0;
    return _Card(
      child: Row(
        children: [
          SizedBox(
            width: 26,
            height: 32,
            child: CustomPaint(
              painter: StreakFlamePainter(
                color: lit ? ka.accent : ka.inkFaint,
                lit: lit,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lit
                      ? l10n.statsStreakDays(stats.currentStreak)
                      : l10n.statsNoStreak,
                  style: ka.ui(size: 16, weight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  lit ? l10n.statsStreakKeepAlive : l10n.statsStreakLight,
                  style: ka.ui(size: 12).copyWith(color: ka.inkMuted),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${stats.longestStreak}',
                style: ka
                    .display(size: 22)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              Text(
                l10n.statsBest,
                style: ka
                    .ui(size: 9, weight: FontWeight.w600)
                    .copyWith(color: ka.inkFaint, letterSpacing: 2),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- 14-day bar chart ----------------------------------------------------

class _BarChart extends StatelessWidget {
  const _BarChart({required this.stats, required this.goalMinutes});

  final ReadingStats stats;
  final int goalMinutes;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final weekdayLetters =
        AppLocalizations.of(context)!.statsWeekdayLetters.split(',');
    final labels = stats.last14Days
        .map((d) => weekdayLetters[_weekdayOf(d.dayKey) - 1])
        .toList();
    return CustomPaint(
      size: Size.infinite,
      painter: BarChartPainter(
        daySeconds: stats.last14Days.map((d) => d.seconds).toList(),
        dayLabels: labels,
        goalSeconds: goalMinutes * 60,
        accent: ka.accent,
        hairline: ka.hairline,
        labelStyle: ka.mono(size: 9, color: ka.inkFaint),
      ),
    );
  }

  static int _weekdayOf(int dayKey) =>
      DateTime(dayKey ~/ 10000, (dayKey ~/ 100) % 100, dayKey % 100).weekday;
}

// ---- Lifetime tiles ------------------------------------------------------

class _StatTiles extends ConsumerWidget {
  const _StatTiles({required this.stats});

  final ReadingStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final finished = ref.watch(booksFinishedProvider).value ?? 0;
    Widget tile(String value, String label) =>
        Expanded(child: _StatTile(value: value, label: label));
    return Column(
      children: [
        Row(
          children: [
            tile(
              formatMinutes(context, stats.totalMinutes),
              l10n.statsTotalTime,
            ),
            const SizedBox(width: 12),
            tile(formatCount(stats.totalWords), l10n.statsWordsRead),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            tile(
              stats.avgWpm > 0 ? '${stats.avgWpm.round()}' : '—',
              l10n.statsAvgWpm,
            ),
            const SizedBox(width: 12),
            tile('$finished', l10n.statsBooksFinished),
          ],
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 13),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        // Centered: the Turkish captions run long enough to wrap, and a
        // ragged left-aligned second line reads as a layout accident.
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            value,
            style: ka
                .display(size: 21)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            textAlign: TextAlign.center,
            style: ka
                .ui(size: 9, weight: FontWeight.w600)
                .copyWith(color: ka.inkFaint, letterSpacing: 1.8),
          ),
        ],
      ),
    );
  }
}

// ---- Heatmap -------------------------------------------------------------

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

    return _Card(
      title: AppLocalizations.of(context)!.statsLastWeeks(_weeksShown),
      child: AspectRatio(
        aspectRatio: _weeksShown / 7.6,
        child: CustomPaint(
          size: Size.infinite,
          painter: HeatmapPainter(
            weeks: weeks,
            goalSeconds: goal * 60,
            accent: ka.accent,
            empty: ka.hairline.withValues(alpha: 0.55),
          ),
        ),
      ),
    );
  }
}

// ---- Per-book list -------------------------------------------------------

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

    return _Card(
      title: l10n.statsTimePerBook,
      child: Column(
        children: [
          for (final (i, b) in living.take(8).indexed) ...[
            if (i > 0) const SizedBox(height: 12),
            _BookTimeRow(
              title: b.title!,
              seconds: b.seconds,
              fraction: maxSeconds > 0 ? b.seconds / maxSeconds : 0,
            ),
          ],
          if (removedSeconds > 0) ...[
            if (living.isNotEmpty) const SizedBox(height: 12),
            _BookTimeRow(
              title: l10n.statsRemovedBooks,
              seconds: removedSeconds,
              fraction: maxSeconds > 0 ? removedSeconds / maxSeconds : 0,
              muted: true,
            ),
          ],
        ],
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
                style: ka
                    .ui(size: 13, weight: FontWeight.w500)
                    .copyWith(color: muted ? ka.inkFaint : ka.ink),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatMinutes(context, seconds ~/ 60),
              style: ka.mono(size: 11.5, color: ka.inkMuted),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            child: Stack(
              children: [
                Container(color: ka.hairline.withValues(alpha: 0.6)),
                FractionallySizedBox(
                  widthFactor: fraction.clamp(0.02, 1.0),
                  child: ColoredBox(
                    color: muted
                        ? ka.inkFaint
                        : ka.accent.withValues(alpha: 0.85),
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

// ---- Shared chrome & formatting -------------------------------------------

class _Card extends StatelessWidget {
  const _Card({required this.child, this.title});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(
              title!,
              style: ka
                  .ui(size: 10, weight: FontWeight.w700)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
            ),
            const SizedBox(height: 14),
          ],
          child,
        ],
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

String formatCount(int n) {
  if (n < 10000) return '$n';
  if (n < 1000000) {
    final k = n / 1000;
    return k >= 100 ? '${k.round()}k' : '${(k * 10).round() / 10}k';
  }
  final m = n / 1000000;
  return '${(math.max(m, 0.1) * 10).round() / 10}M';
}
