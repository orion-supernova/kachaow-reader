import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/notifications/notifications.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../data/repositories/stats_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'celebration.dart';
import 'celebration_art.dart';
import 'celebration_screen.dart';
import 'goal_providers.dart';

/// Watches reading inside an open book for moments worth celebrating — the
/// daily goal, a streak milestone, reaching the end of the book — and
/// marks each one, once:
///
///  * in the foreground, with a small toast that drops in under the status
///    bar, never pauses anything, and leaves on its own after a few
///    seconds (tap it for the celebration screen, flick it up to dismiss);
///  * in the background (audio playing with the screen locked, the app
///    switched away), with a local notification whose tap opens the
///    celebration.
///
/// Reading time reaches the database in the session recorder's periodic
/// flushes, so detection follows the day totals stream: a goal shows within
/// a flush (≤30 s) of being reached.
///
/// Sits in the reader's stage [Stack]; takes no touches outside the toast.
class GoalCelebrationLayer extends ConsumerStatefulWidget {
  const GoalCelebrationLayer({
    super.key,
    required this.bookId,
    required this.bookTitle,
    required this.position,
    required this.length,
  });

  final String bookId;
  final String bookTitle;

  /// The reading cursor, for noticing the end of the book.
  final ValueListenable<int> position;

  /// Tokens in the book.
  final int length;

  /// How long a toast stays up.
  static const showFor = Duration(seconds: 5);

  @override
  ConsumerState<GoalCelebrationLayer> createState() =>
      _GoalCelebrationLayerState();
}

class _GoalCelebrationLayerState extends ConsumerState<GoalCelebrationLayer>
    with WidgetsBindingObserver {
  final _queue = <Celebration>[];
  Celebration? _showing;
  Timer? _hideTimer;
  late bool _wasAtEnd;
  ProviderSubscription<AsyncValue<List<DayTotal>>>? _totalsSub;
  ProviderSubscription<int>? _goalSub;

  @override
  void initState() {
    super.initState();
    // A book reopened on its last page was celebrated (or not) before.
    _wasAtEnd = isAtBookEnd(widget.position.value, widget.length);
    widget.position.addListener(_onPosition);
    _totalsSub = ref.listenManual(dayTotalsProvider, (_, next) => _check());
    // What's already in (a goal reached in a session that closed before
    // its flush landed) is checked once the reader is up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    // Lowering the goal below what's been read today counts straight away.
    _goalSub = ref.listenManual(
      settingsProvider.select((s) => s.dailyGoalMinutes),
      (_, _) => _check(),
    );
  }

  @override
  void didUpdateWidget(GoalCelebrationLayer old) {
    super.didUpdateWidget(old);
    if (old.position != widget.position) {
      old.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _totalsSub?.close();
    _goalSub?.close();
    _hideTimer?.cancel();
    super.dispose();
  }

  List<DayTotal>? get _totals => ref.read(dayTotalsProvider).value;

  void _check() {
    final totals = _totals;
    if (totals == null || !mounted) return;
    final earned = ref
        .read(celebrationsProvider.notifier)
        .check(
          totals: totals,
          goalMinutes: ref.read(settingsProvider).dailyGoalMinutes,
          bookId: widget.bookId,
          bookTitle: widget.bookTitle,
        );
    earned.forEach(_present);
  }

  void _onPosition() {
    final atEnd = isAtBookEnd(widget.position.value, widget.length);
    if (atEnd && !_wasAtEnd) {
      final c = ref
          .read(celebrationsProvider.notifier)
          .bookFinished(
            bookId: widget.bookId,
            bookTitle: widget.bookTitle,
            totals: _totals ?? const [],
            goalMinutes: ref.read(settingsProvider).dailyGoalMinutes,
          );
      if (c != null) _present(c);
    }
    _wasAtEnd = atEnd;
  }

  bool get _inForeground {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed;
  }

  void _present(Celebration c) {
    if (!mounted) return;
    if (_inForeground) {
      _queue.add(c);
      if (_showing == null) _next();
    } else {
      _notify(c);
    }
  }

  void _notify(Celebration c) {
    final l10n = AppLocalizations.of(context)!;
    final (title, body) = switch (c.kind) {
      CelebrationKind.dailyGoal => (
        l10n.gl4ToastGoal,
        l10n.gl4NotifGoalBody(c.minutes),
      ),
      CelebrationKind.streak => (
        l10n.gl4ToastStreak(c.streak),
        l10n.gl4NotifStreakBody(c.streak),
      ),
      CelebrationKind.bookFinished => (
        l10n.gl4ToastBook,
        l10n.gl4NotifBookBody(c.bookTitle ?? widget.bookTitle),
      ),
    };
    unawaited(
      AppNotifications.instance.show(
        id: c.notificationId,
        title: title,
        body: body,
        payload: c.payload,
        channel: AppNotificationChannel(
          id: 'reading_goals',
          name: l10n.gl4NotifChannel,
          description: l10n.gl4NotifChannelDesc,
        ),
      ),
    );
  }

  void _next() {
    _hideTimer?.cancel();
    if (_queue.isEmpty) {
      setState(() => _showing = null);
      return;
    }
    Haptics.press();
    setState(() => _showing = _queue.removeAt(0));
    _hideTimer = Timer(GoalCelebrationLayer.showFor, _dismiss);
  }

  void _dismiss() {
    if (!mounted) return;
    _hideTimer?.cancel();
    setState(() => _showing = null);
    // Let the exit animation play before the next one drops in.
    if (_queue.isNotEmpty) {
      _hideTimer = Timer(const Duration(milliseconds: 420), _next);
    }
  }

  void _open(Celebration c) {
    _dismiss();
    unawaited(showCelebration(context, c));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final still = MediaQuery.disableAnimationsOf(context);
    final c = _showing;
    return Positioned(
      top: top + 8,
      left: 12,
      right: 12,
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: still ? Duration.zero : const Duration(milliseconds: 380),
          reverseDuration: still
              ? Duration.zero
              : const Duration(milliseconds: 240),
          switchInCurve: Curves.easeOutBack,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, -0.6),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          ),
          child: c == null
              ? const SizedBox.shrink()
              : GoalToast(
                  key: ValueKey(c.key),
                  celebration: c,
                  onTap: () => _open(c),
                  onDismiss: _dismiss,
                ),
        ),
      ),
    );
  }
}

/// The toast itself: a raised pill with a tiny emblem that closes as it
/// arrives, what happened, and a chevron into the celebration.
class GoalToast extends StatefulWidget {
  const GoalToast({
    super.key,
    required this.celebration,
    required this.onTap,
    required this.onDismiss,
  });

  final Celebration celebration;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  State<GoalToast> createState() => _GoalToastState();
}

class _GoalToastState extends State<GoalToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _emblem = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _emblem.value = 1;
    } else if (!_emblem.isAnimating && _emblem.value == 0) {
      _emblem.forward();
    }
  }

  @override
  void dispose() {
    _emblem.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final c = widget.celebration;
    final dark = ka.brightness == Brightness.dark;
    final (title, subtitle) = switch (c.kind) {
      CelebrationKind.dailyGoal => (
        l10n.gl4ToastGoal,
        l10n.gl4ToastMinutes(c.minutes),
      ),
      CelebrationKind.streak => (
        l10n.gl4ToastStreak(c.streak),
        l10n.gl4ToastTap,
      ),
      CelebrationKind.bookFinished => (l10n.gl4ToastBook, l10n.gl4ToastTap),
    };
    return Semantics(
      liveRegion: true,
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      onTap: widget.onTap,
      onDismiss: widget.onDismiss,
      child: GestureDetector(
        // A flick up sends it away.
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -120) widget.onDismiss();
        },
        child: KaPressable(
          onTap: widget.onTap,
          pressedScale: 0.97,
          borderRadius: BorderRadius.circular(26),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, minHeight: 56),
            child: Container(
              padding: const EdgeInsets.fromLTRB(10, 9, 14, 9),
              decoration: BoxDecoration(
                color: ka.surfaceRaised,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(
                  color: dark
                      ? Colors.white.withValues(alpha: 0.07)
                      : Colors.black.withValues(alpha: 0.04),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 38,
                    child: AnimatedBuilder(
                      animation: _emblem,
                      builder: (context, _) => CustomPaint(
                        painter: CelebrationEmblemPainter(
                          // The toast's emblem plays the ring-to-mark part
                          // of the timeline only.
                          t: _emblem.value * 0.7,
                          kind: c.kind == CelebrationKind.bookFinished
                              ? CelebrationKind.dailyGoal
                              : c.kind,
                          accent: ka.accent,
                          track: ka.fill,
                          onAccent: Colors.white,
                          glyph: c.kind == CelebrationKind.streak
                              ? context.glyphs.flame
                              : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 15, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka
                              .ui(size: 12.5, color: ka.inkMuted)
                              .copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Icon(
                    context.icons.chevronRight,
                    size: 16,
                    color: ka.inkFaint,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
