import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/notifications/notifications.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/stats_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../library/cover_art.dart';
import 'celebration.dart';
import 'celebration_art.dart';
import 'goal_providers.dart';
import 'goal_wheel_picker.dart';
import 'share_card.dart';

/// Opens the celebration for [c] full screen, with a soft rise-and-fade.
Future<void> showCelebration(BuildContext context, Celebration c) {
  Haptics.tap();
  return Navigator.of(context).push(celebrationRoute(c));
}

Route<void> celebrationRoute(Celebration c) => PageRouteBuilder<void>(
  fullscreenDialog: true,
  transitionDuration: const Duration(milliseconds: 320),
  reverseTransitionDuration: const Duration(milliseconds: 220),
  pageBuilder: (_, _, _) => CelebrationScreen(celebration: c),
  transitionsBuilder: (context, anim, _, child) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween(begin: 0.97, end: 1.0).animate(curved),
        child: child,
      ),
    );
  },
);

/// The moment itself: a ring closing into a check (or a flame, or around
/// a finished book's cover) with a burst of confetti, the number that
/// earned it, the streak and this week's dots — then Share (a card made
/// for it) and Adjust goal (an inline wheel).
///
/// Reached from the in-reader toast, a goal notification, or the Stats
/// history. Under reduced motion everything is shown at rest, no confetti.
class CelebrationScreen extends ConsumerStatefulWidget {
  const CelebrationScreen({super.key, required this.celebration});

  final Celebration celebration;

  @override
  ConsumerState<CelebrationScreen> createState() => _CelebrationScreenState();
}

class _CelebrationScreenState extends ConsumerState<CelebrationScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: kCelebrationDuration,
  );
  bool _started = false;
  bool _popped = false;
  bool _adjusting = false;
  bool _sharing = false;
  int? _draftGoal;
  int? _savedGoal;
  Timer? _askTimer;
  final _shareKey = GlobalKey();
  final _editorKey = GlobalKey();

  Celebration get c => widget.celebration;

  @override
  void initState() {
    super.initState();
    _anim.addListener(_onTick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _anim.value = 1;
    } else {
      _anim.forward();
    }
    // Right after a celebration is when a "tell me next time" makes sense.
    // Asked once ever; a no-op afterwards.
    _askTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) unawaited(AppNotifications.instance.requestPermission());
    });
  }

  void _onTick() {
    if (!_popped && discPhase(_anim.value) > 0.3) {
      _popped = true;
      Haptics.press();
    }
  }

  @override
  void dispose() {
    _askTimer?.cancel();
    _anim.dispose();
    super.dispose();
  }

  Book? _book(List<Book>? books) {
    final id = c.bookId;
    if (id == null || books == null) return null;
    for (final b in books) {
      if (b.id == id) return b;
    }
    return null;
  }

  /// The headline figure and its caption.
  (int, String) _figure(AppLocalizations l10n, int minutesToday, int bookMin) =>
      switch (c.kind) {
        CelebrationKind.dailyGoal => (
          minutesToday,
          l10n.gl4MinutesToday(minutesToday),
        ),
        CelebrationKind.streak => (c.streak, l10n.gl4DaysInARow(c.streak)),
        CelebrationKind.bookFinished => (
          bookMin,
          l10n.gl4MinutesWithBook(bookMin),
        ),
      };

  String _eyebrow(AppLocalizations l10n) => switch (c.kind) {
    CelebrationKind.dailyGoal => l10n.gl4EyebrowGoal,
    CelebrationKind.streak => l10n.gl4EyebrowStreak,
    CelebrationKind.bookFinished => l10n.gl4EyebrowBook,
  };

  String _title(AppLocalizations l10n) => switch (c.kind) {
    CelebrationKind.dailyGoal => l10n.gl4TitleGoal,
    CelebrationKind.streak => switch (c.streak) {
      7 => l10n.gl4TitleStreak7,
      30 => l10n.gl4TitleStreak30,
      100 => l10n.gl4TitleStreak100,
      _ => l10n.gl4TitleStreak(c.streak),
    },
    CelebrationKind.bookFinished => l10n.gl4TitleBook,
  };

  String _body(AppLocalizations l10n, String? title) => switch (c.kind) {
    CelebrationKind.dailyGoal => l10n.gl4BodyGoal(c.goalMinutes),
    CelebrationKind.streak => switch (c.streak) {
      7 => l10n.gl4BodyStreak7,
      30 => l10n.gl4BodyStreak30,
      100 => l10n.gl4BodyStreak100,
      _ => l10n.gl4BodyStreakOther(c.streak),
    },
    CelebrationKind.bookFinished => l10n.gl4BodyBook(
      title ?? c.bookTitle ?? '',
    ),
  };

  Future<void> _share({
    required AppLocalizations l10n,
    required Book? book,
    required int figure,
    required int streak,
  }) async {
    if (_sharing) return;
    setState(() => _sharing = true);
    final ka = KaTheme.of(context);
    final view = View.of(context);
    final locale = Localizations.localeOf(context).toString();
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final share = ref.read(shareImageProvider);
    try {
      final data = ShareCardData(
        kind: c.kind,
        glyph: c.kind == CelebrationKind.streak ? context.glyphs.flame : null,
        eyebrow: context.upper(_eyebrow(l10n)),
        headline: _title(l10n),
        dateLabel: DateFormat.MMMd(locale).format(c.at),
        bookTitle: book?.title ?? c.bookTitle,
        bookAuthor: book?.author,
        coverPath: book?.coverPath,
        stats: [
          if (c.kind == CelebrationKind.bookFinished)
            ('$figure', l10n.gl4CardWithBook)
          else
            ('${_minutesShown()}', l10n.gl4CardMinToday),
          if (streak > 0) ('$streak', l10n.gl4CardDayStreak),
          ('${ref.read(settingsProvider).dailyGoalMinutes}', l10n.gl4CardGoal),
        ],
      );
      final cover = await loadShareCover(data.coverPath);
      final png = await renderShareCard(data, ka: ka, view: view, cover: cover);
      cover?.dispose();
      await share(png, l10n.gl4ShareText(_title(l10n)), origin: origin);
    } catch (e) {
      debugPrint('Share failed: $e');
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// Scrolls the inline wheel into view once it has opened.
  void _revealEditor(bool still) {
    Timer(Duration(milliseconds: still ? 0 : 300), () {
      final ctx = _editorKey.currentContext;
      if (!mounted || ctx == null) return;
      Scrollable.ensureVisible(
        ctx,
        alignment: 1,
        duration: still ? Duration.zero : const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  /// Minutes on the day celebrated: live for today, as recorded otherwise.
  int _minutesShown() {
    final today = StatsRepository.dayKeyOf(ref.read(goalClockProvider)());
    if (c.dayKey != today) return c.minutes;
    final live = ref.read(readingStatsProvider).value?.minutesToday ?? 0;
    return math.max(live, c.minutes);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final media = MediaQuery.of(context);
    final now = ref.watch(goalClockProvider)();
    final goal = ref.watch(settingsProvider.select((s) => s.dailyGoalMinutes));
    final stats = ref.watch(readingStatsProvider).value;
    final totals = ref.watch(dayTotalsProvider).value ?? const <DayTotal>[];
    final book = _book(ref.watch(booksProvider).value);
    final bookSeconds = c.bookId == null
        ? 0
        : ref.watch(bookStatsProvider(c.bookId!)).value?.seconds ?? 0;

    final isToday = c.dayKey == StatsRepository.dayKeyOf(now);
    final minutesToday = isToday
        ? math.max(stats?.minutesToday ?? 0, c.minutes)
        : c.minutes;
    final streak = isToday
        ? math.max(stats?.currentStreak ?? 0, c.streak)
        : c.streak;
    final (figure, caption) = _figure(l10n, minutesToday, bookSeconds ~/ 60);
    final week = WeekSummary.of(totals, goalMinutes: goal, now: now);
    final still = media.disableAnimations;
    final emblemSize = math.min(176.0, media.size.width * 0.44);

    final emblem = SizedBox.square(
      dimension: emblemSize,
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, child) {
          final t = _anim.value;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: CelebrationEmblemPainter(
                    t: t,
                    kind: c.kind,
                    accent: ka.accent,
                    track: ka.fill,
                    onAccent: Colors.white,
                    glyph: c.kind == CelebrationKind.streak
                        ? context.glyphs.flame
                        : null,
                  ),
                ),
              ),
              if (c.kind == CelebrationKind.bookFinished && book != null)
                Transform.scale(
                  scale: 0.6 + 0.4 * discPhase(t),
                  child: Opacity(
                    opacity: discPhase(t).clamp(0.0, 1.0),
                    child: SizedBox(
                      width: emblemSize * 0.42,
                      height: emblemSize * 0.63,
                      child: BookCoverArt(book: book, radius: 4),
                    ),
                  ),
                ),
              if (!still)
                // Confetti flies well past the emblem, over the title.
                Positioned(
                  left: -emblemSize,
                  right: -emblemSize,
                  top: -emblemSize,
                  bottom: -emblemSize,
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: ConfettiPainter(
                        t: t,
                        colors: confettiColors(ka),
                        emblemRadius: emblemSize / 2,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );

    final number = AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        final p = Curves.easeOutCubic.transform(
          ((_anim.value - 0.3) / 0.45).clamp(0.0, 1.0),
        );
        return Text(
          '${(figure * p).round()}',
          style: ka
              .ui(size: 64, weight: FontWeight.w700, color: ka.accent)
              .copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1,
                letterSpacing: -1.5,
              ),
        );
      },
    );

    final dayLetters = DateFormat('EEEEE', locale);

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Center(child: emblem),
        const SizedBox(height: 28),
        Text(
          context.upper(_eyebrow(l10n)),
          textAlign: TextAlign.center,
          style: ka
              .ui(size: 12, weight: FontWeight.w700, color: ka.accent)
              .copyWith(letterSpacing: 1.4),
        ),
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: Text(
            _title(l10n),
            textAlign: TextAlign.center,
            style: ka.display(size: 34).copyWith(letterSpacing: -0.4),
          ),
        ),
        const SizedBox(height: 18),
        Semantics(
          label: '$figure $caption',
          excludeSemantics: true,
          child: Column(
            children: [
              number,
              const SizedBox(height: 4),
              Text(
                caption,
                textAlign: TextAlign.center,
                style: ka.ui(
                  size: 14,
                  weight: FontWeight.w600,
                  color: ka.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            _body(l10n, book?.title),
            textAlign: TextAlign.center,
            style: ka.ui(size: 15.5, color: ka.inkMuted).copyWith(height: 1.45),
          ),
        ),
        const SizedBox(height: 22),
        _WeekCard(
          week: week,
          streak: streak,
          showStreak: c.kind != CelebrationKind.streak,
          letters: [for (final d in week.dates) dayLetters.format(d)],
        ),
        const SizedBox(height: 22),
        KaButton(
          key: _shareKey,
          label: l10n.gl4Share,
          icon: context.icons.share,
          large: true,
          expand: true,
          onPressed: _sharing
              ? null
              : () => _share(
                  l10n: l10n,
                  book: book,
                  figure: figure,
                  streak: streak,
                ),
        ),
        const SizedBox(height: 10),
        KaButton(
          label: l10n.gl4AdjustGoal,
          style: KaButtonStyle.tonal,
          large: true,
          expand: true,
          onPressed: () {
            setState(() {
              _adjusting = !_adjusting;
              _draftGoal = goal;
            });
            if (_adjusting) _revealEditor(still);
          },
        ),
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _adjusting
              ? _InlineGoalEditor(
                  key: _editorKey,
                  value: _draftGoal ?? goal,
                  onChanged: (v) => _draftGoal = v,
                  onDone: () {
                    final v = _draftGoal ?? goal;
                    saveDailyGoal(ref, v);
                    setState(() {
                      _adjusting = false;
                      _savedGoal = v;
                    });
                  },
                )
              : _savedGoal != null
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Text(
                    l10n.gl4GoalSaved(_savedGoal!),
                    textAlign: TextAlign.center,
                    style: ka.ui(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        const SizedBox(height: 12),
      ],
    );

    return Scaffold(
      backgroundColor: ka.canvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(0, -0.62),
            radius: 0.9,
            colors: [
              Color.alphaBlend(
                ka.accent.withValues(
                  alpha: ka.brightness == Brightness.dark ? 0.14 : 0.08,
                ),
                ka.canvas,
              ),
              ka.canvas,
            ],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(
                  children: [
                    KaIconButton(
                      icon: context.icons.close,
                      tooltip: l10n.gl4Close,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      child: content,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The streak and this week's seven dots.
class _WeekCard extends StatelessWidget {
  const _WeekCard({
    required this.week,
    required this.streak,
    required this.showStreak,
    required this.letters,
  });

  final WeekSummary week;
  final int streak;
  final bool showStreak;
  final List<String> letters;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: dark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 16,
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.gl4ThisWeek,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 14, weight: FontWeight.w700),
                ),
              ),
              if (showStreak && streak > 0) ...[
                const SizedBox(width: 8),
                Icon(context.glyphs.flame, size: 15, color: ka.accent),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    l10n.statsStreakDays(streak),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: ka.accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Semantics(
            label: l10n.gl4WeekSemantics(week.goalDays),
            image: true,
            child: SizedBox(
              height: 34,
              child: CustomPaint(
                painter: WeekDotsPainter(
                  days: week.days,
                  progress: week.progress,
                  todayIndex: week.todayIndex,
                  accent: ka.accent,
                  fill: ka.fill,
                  faint: ka.inkFaint,
                  onAccent: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: Row(
              children: [
                for (final (i, l) in letters.indexed)
                  Expanded(
                    child: Text(
                      l,
                      textAlign: TextAlign.center,
                      style: ka.ui(
                        size: 11.5,
                        weight: i == week.todayIndex
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i == week.todayIndex ? ka.ink : ka.inkFaint,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The wheel, opened in place under Adjust goal.
class _InlineGoalEditor extends StatefulWidget {
  const _InlineGoalEditor({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onDone,
  });

  final int value;
  final ValueChanged<int> onChanged;
  final VoidCallback onDone;

  @override
  State<_InlineGoalEditor> createState() => _InlineGoalEditorState();
}

class _InlineGoalEditorState extends State<_InlineGoalEditor> {
  late int _value = widget.value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: ka.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.gl4PickerTitle,
                    style: ka.ui(size: 14, weight: FontWeight.w700),
                  ),
                ),
                KaButton(
                  label: l10n.gl4Done,
                  style: KaButtonStyle.plain,
                  onPressed: widget.onDone,
                ),
              ],
            ),
            const SizedBox(height: 4),
            DailyGoalWheel(
              value: _value,
              autofocus: true,
              onChanged: (v) {
                setState(() => _value = v);
                widget.onChanged(v);
              },
            ),
          ],
        ),
      ),
    );
  }
}
