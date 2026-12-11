import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../l10n/app_localizations.dart';
import 'celebration.dart';
import 'celebration_art.dart';
import 'celebration_screen.dart';
import 'goal_providers.dart';

/// The Stats dashboard's record of celebrations: goal days, streak
/// milestones and finished books, newest first. Each row reopens its
/// celebration (and its share card).
class GoalHistoryCard extends ConsumerStatefulWidget {
  const GoalHistoryCard({super.key});

  /// Rows shown before "Show all".
  static const collapsedRows = 4;

  @override
  ConsumerState<GoalHistoryCard> createState() => _GoalHistoryCardState();
}

class _GoalHistoryCardState extends ConsumerState<GoalHistoryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final all = ref.watch(celebrationsProvider);
    final newest = all.reversed.toList();
    final goalDays = all
        .where((c) => c.kind == CelebrationKind.dailyGoal)
        .length;
    final shown = _expanded
        ? newest.take(30).toList()
        : newest.take(GoalHistoryCard.collapsedRows).toList();
    final date = DateFormat.MMMd(locale);

    // A ruled section of the stats page, like the others: the small-caps
    // title, the goal-day count as a margin note, the milestones as an
    // index with their dates as folios.
    return KaRuledPanel(
      eyebrow: l10n.gl4HistoryTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (goalDays > 0)
            Text(
              l10n.gl4GoalDays(goalDays),
              style: ka.tabular(ka.marginNote.copyWith(color: ka.accent)),
            ),
          if (newest.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 34,
                    child: CustomPaint(
                      painter: CelebrationEmblemPainter(
                        t: 0.3,
                        kind: CelebrationKind.dailyGoal,
                        accent: ka.accent,
                        track: ka.fill,
                        onAccent: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: KaSpace.m),
                  Expanded(
                    child: Text(l10n.gl4HistoryEmpty, style: ka.marginNote),
                  ),
                ],
              ),
            )
          else ...[
            for (final c in shown)
              _HistoryRow(
                celebration: c,
                title: switch (c.kind) {
                  CelebrationKind.dailyGoal => l10n.gl4HistoryGoal(c.minutes),
                  CelebrationKind.streak => l10n.gl4HistoryStreak(c.streak),
                  CelebrationKind.bookFinished => l10n.gl4HistoryBook(
                    c.bookTitle ?? '',
                  ),
                },
                date: date.format(c.at),
              ),
            if (newest.length > GoalHistoryCard.collapsedRows)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: KaPressable(
                  onTap: () => setState(() => _expanded = !_expanded),
                  pressedScale: 0.96,
                  semanticLabel: _expanded ? l10n.gl4ShowLess : l10n.gl4ShowAll,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Align(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: KaSmallCaps(
                        _expanded ? l10n.gl4ShowLess : l10n.gl4ShowAll,
                        dot: true,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.celebration,
    required this.title,
    required this.date,
  });

  final Celebration celebration;
  final String title;
  final String date;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final c = celebration;
    final Widget badge = c.kind == CelebrationKind.bookFinished
        ? KaIconBadge(icon: context.icons.book, color: ka.accent, size: 28)
        : CustomPaint(
            painter: CelebrationEmblemPainter(
              t: 1,
              kind: c.kind,
              accent: ka.accent,
              track: ka.fill,
              onAccent: Colors.white,
              compact: true,
              glyph: c.kind == CelebrationKind.streak
                  ? context.glyphs.flame
                  : null,
            ),
          );
    return KaPressable(
      onTap: () => showCelebration(context, c),
      pressedScale: 1,
      pressedOpacity: 0.55,
      semanticLabel: '$title, $date',
      child: KaIndexRow(
        leading: SizedBox.square(dimension: 28, child: badge),
        title: title,
        titleMaxLines: 1,
        folio: date,
        dense: true,
      ),
    );
  }
}
