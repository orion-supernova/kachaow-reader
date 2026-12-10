import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/home_tab.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'stats_painters.dart';
import 'stats_screen.dart';

/// Compact stats entry point for the library header: today's goal ring
/// wrapped around a streak flame, with the streak count beside it. Stays
/// quiet (outline flame, no count) until there's anything to show.
///
/// Inside the home shell a tap switches to the Stats tab; elsewhere it
/// pushes [StatsScreen]. The hit area is at least 44pt square even though
/// the compact badge draws smaller.
class StreakBadge extends ConsumerWidget {
  const StreakBadge({super.key, this.expanded = false});

  /// Sidebar variant: adds a label and stretches to the row.
  final bool expanded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final stats = ref.watch(readingStatsProvider).value;
    final goal = ref.watch(settingsProvider.select((s) => s.dailyGoalMinutes));

    final streak = stats?.currentStreak ?? 0;
    final minutes = stats?.minutesToday ?? 0;
    final progress = goal <= 0 ? 0.0 : minutes / goal;
    final lit = streak > 0;

    final ring = SizedBox(
      width: 34,
      height: 34,
      child: CustomPaint(
        painter: GoalRingPainter(
          progress: progress,
          track: ka.fill,
          accent: ka.accent,
          strokeWidth: 2.6,
        ),
        child: Center(
          child: SizedBox(
            width: 12,
            height: 15,
            child: CustomPaint(
              painter: StreakFlamePainter(
                color: lit ? ka.accent : ka.inkFaint,
                lit: lit,
              ),
            ),
          ),
        ),
      ),
    );

    final child = expanded
        ? Row(
            children: [
              ring,
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  lit ? l10n.statsStreakDays(streak) : l10n.statsYourReading,
                  style: ka
                      .ui(size: 13.5)
                      .copyWith(color: lit ? ka.ink : ka.inkMuted),
                ),
              ),
              Text(
                '$minutes${l10n.unitMinuteShort}',
                style: ka
                    .ui(size: 12.5, weight: FontWeight.w600, color: ka.inkFaint)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ring,
              if (lit) ...[
                const SizedBox(width: 7),
                Text(
                  '$streak',
                  style: ka
                      .ui(size: 15, weight: FontWeight.w700)
                      .copyWith(
                        color: ka.accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ],
          );

    return Semantics(
      button: true,
      label: l10n.streakBadgeSemantics(streak, minutes),
      child: KaPressable(
        haptic: false,
        pressedScale: 0.92,
        onTap: () {
          Haptics.tap();
          if (HomeShellScope.of(context)) {
            ref.read(homeTabProvider.notifier).select(HomeTab.stats);
          } else {
            Navigator.of(
              context,
            ).push(KaPageRoute(builder: (_) => const StatsScreen()));
          }
        },
        borderRadius: BorderRadius.circular(22),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: expanded
                ? const EdgeInsets.symmetric(horizontal: 4, vertical: 8)
                : const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      ),
    );
  }
}
