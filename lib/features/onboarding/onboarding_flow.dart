import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../pro/paywall_screen.dart';
import 'goal_reminders.dart';
import 'onboarding_kit.dart';
import 'onboarding_state.dart';
import 'steps_demos.dart';
import 'steps_personal.dart';

/// How an onboarding run ended.
class OnboardingResult {
  const OnboardingResult({this.bookId});

  /// The book added during the flow (sample or import), to open next.
  final String? bookId;
}

/// The onboarding flow: a progress bar with back and skip over one step at
/// a time, sliding between steps (cross-fading under reduced motion).
/// Which steps run depends on [mode]; see [stepsFor].
class OnboardingFlow extends ConsumerStatefulWidget {
  const OnboardingFlow({
    super.key,
    required this.mode,
    required this.onFinished,
    this.initialStep,
  });

  final OnboardingMode mode;

  /// Start on this step instead of the first (screenshots, tests).
  final OnboardingStep? initialStep;
  final ValueChanged<OnboardingResult> onFinished;

  @override
  ConsumerState<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends ConsumerState<OnboardingFlow> {
  late final List<OnboardingStep> _steps = _resolveSteps();
  late int _index = math.max(
    0,
    _steps.indexOf(widget.initialStep ?? _steps.first),
  );
  bool _forward = true;
  String? _bookId;
  String? _bookTitle;
  bool _finished = false;

  List<OnboardingStep> _resolveSteps() {
    final reminders = ref.read(goalReminderSchedulerProvider).isSupported;
    final pro = ref.read(proStatusProvider);
    return [
      for (final s in stepsFor(widget.mode))
        if (!(s == OnboardingStep.reminder && !reminders) &&
            !(s == OnboardingStep.paywall && pro))
          s,
    ];
  }

  @override
  void initState() {
    super.initState();
    if (widget.mode == OnboardingMode.firstRun) {
      unawaited(ref.read(onboardingStatusProvider.notifier).markStarted());
    }
  }

  OnboardingStep get _step => _steps[_index];

  /// The colour each step lights the room with: the accent for the app's
  /// own moments, the benefit hues elsewhere (Listen's violet, Read's
  /// paper gold…).
  static Color _stepTone(OnboardingStep step, KaTheme ka) => switch (step) {
    OnboardingStep.welcome ||
    OnboardingStep.kaChaow ||
    OnboardingStep.speed ||
    OnboardingStep.paywall => ka.accent,
    OnboardingStep.read => const Color(0xFFC49230),
    OnboardingStep.listen => const Color(0xFF8C60C8),
    OnboardingStep.guided => const Color(0xFF3B9878),
    OnboardingStep.rhythm => const Color(0xFF4F7BC8),
    OnboardingStep.look => const Color(0xFFE0703F),
    OnboardingStep.reminder => const Color(0xFFD2577E),
    OnboardingStep.firstBook => const Color(0xFF3B7A6B),
  };

  void _go(int to) {
    if (to < 0) return;
    if (to >= _steps.length) {
      _finish();
      return;
    }
    Haptics.tap();
    setState(() {
      _forward = to > _index;
      _index = to;
    });
  }

  void _next() => _go(_index + 1);
  void _back() => _go(_index - 1);

  /// Skip: the first run jumps to its last step (the paywall, which can be
  /// closed); replays end at once.
  void _skip() {
    if (widget.mode == OnboardingMode.firstRun &&
        _steps.last == OnboardingStep.paywall &&
        _step != OnboardingStep.paywall) {
      _go(_steps.length - 1);
    } else {
      _finish();
    }
  }

  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    if (widget.mode == OnboardingMode.firstRun) {
      await ref.read(onboardingStatusProvider.notifier).markCompleted();
    }
    // Personalisation may have changed the goal or language the reminder
    // talks about.
    unawaited(ref.read(reminderProvider.notifier).reschedule());
    widget.onFinished(OnboardingResult(bookId: _bookId));
  }

  Widget _buildStep(OnboardingStep s) => switch (s) {
    OnboardingStep.welcome => WelcomeStep(
      onNext: _next,
      tour: widget.mode == OnboardingMode.tour,
    ),
    OnboardingStep.kaChaow => KaChaowStep(
      onNext: _next,
      way: modeOrdinal(_steps, OnboardingStep.kaChaow),
    ),
    OnboardingStep.read => ReadStep(
      onNext: _next,
      way: modeOrdinal(_steps, OnboardingStep.read),
    ),
    OnboardingStep.listen => ListenStep(
      onNext: _next,
      way: modeOrdinal(_steps, OnboardingStep.listen),
    ),
    OnboardingStep.guided => GuidedStep(
      onNext: _next,
      way: modeOrdinal(_steps, OnboardingStep.guided),
    ),
    OnboardingStep.rhythm => RhythmStep(onNext: _next),
    OnboardingStep.look => LookStep(onNext: _next),
    OnboardingStep.speed => SpeedStep(onNext: _next),
    OnboardingStep.reminder => ReminderStep(onNext: _next),
    OnboardingStep.firstBook => FirstBookStep(
      onNext: _next,
      addedTitle: _bookTitle,
      onBookAdded: (id, title) => setState(() {
        _bookId = id;
        _bookTitle = title;
      }),
    ),
    OnboardingStep.paywall => PaywallView(
      closeLabel: AppLocalizations.of(context)!.ob4NotNow,
      onClose: (_) => _finish(),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final mq = MediaQuery.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final isPaywall = _step == OnboardingStep.paywall;
    final last = _index == _steps.length - 1;
    final wide = obWide(mq.size);
    final gutter = wide ? 40.0 : (mq.size.width < 360 ? 16.0 : 20.0);

    final stepView = KeyedSubtree(
      key: ValueKey(_step),
      child: isPaywall
          ? _buildStep(_step)
          : Padding(
              padding: EdgeInsets.fromLTRB(
                gutter + mq.padding.left,
                0,
                gutter + mq.padding.right,
                math.max(14, mq.padding.bottom + 8),
              ),
              child: _buildStep(_step),
            ),
    );

    final switcher = AnimatedSwitcher(
      duration: Duration(milliseconds: reduce ? 120 : 340),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, animation) {
        final fade = FadeTransition(opacity: animation, child: child);
        if (reduce) return fade;
        final incoming = child.key == ValueKey(_step);
        final dir = (_forward ? 1.0 : -1.0) * (incoming ? 1 : -1);
        return SlideTransition(
          position: Tween(
            begin: Offset(0.08 * dir, 0),
            end: Offset.zero,
          ).animate(animation),
          child: fade,
        );
      },
      child: stepView,
    );

    final topBar = Padding(
      padding: EdgeInsets.fromLTRB(
        8 + mq.padding.left,
        mq.padding.top + 4,
        8 + mq.padding.right,
        8,
      ),
      child: SizedBox(
        height: KaA11y.minTarget(context),
        child: Row(
          children: [
            SizedBox(
              width: 76,
              child: Align(
                alignment: Alignment.centerLeft,
                child: AnimatedOpacity(
                  opacity: _index > 0 ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: IgnorePointer(
                    ignoring: _index == 0,
                    child: KaIconButton(
                      key: const ValueKey('ob-back'),
                      icon: context.icons.back,
                      tooltip: l10n.ob4Back,
                      onPressed: _back,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: ObProgress(
                count: _steps.length,
                index: _index,
                label: l10n.ob4Progress(_index + 1, _steps.length),
              ),
            ),
            SizedBox(
              width: 76,
              child: Align(
                alignment: Alignment.centerRight,
                child: KaButton(
                  key: const ValueKey('ob-skip'),
                  label: last ? l10n.ob4Done : l10n.ob4Skip,
                  style: KaButtonStyle.plain,
                  onPressed: _skip,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return PopScope(
      canPop: _index == 0 && widget.mode != OnboardingMode.firstRun,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _index > 0) _back();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _skip,
          const SingleActivator(LogicalKeyboardKey.arrowLeft): _back,
        },
        child: Focus(
          autofocus: true,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: (ka.brightness == Brightness.dark || isPaywall)
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark,
            child: Material(
              color: ka.canvas,
              child: Stack(
                children: [
                  // Stage light: each step lights the room in its own
                  // colour, drifting from one to the next (a snap under
                  // reduce motion). The accent text in the light (the
                  // eyebrow, Skip) keeps AA too.
                  if (!isPaywall)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: mq.size.height * 0.62,
                      child: KaAmbientGlow(
                        color: KaAmbientGlow.lightFor(_stepTone(_step, ka), ka),
                        intensity: 0.85,
                        focus: const Alignment(0, -0.6),
                        keepLegible: [ka.accent],
                      ),
                    ),
                  Column(
                    children: [
                      if (!isPaywall) topBar,
                      Expanded(
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: !isPaywall,
                          child: switcher,
                        ),
                      ),
                    ],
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

/// Opens a replay of onboarding ([OnboardingMode.tour] or
/// [OnboardingMode.personalise]) as a full-screen page.
Future<void> openOnboardingReplay(BuildContext context, OnboardingMode mode) {
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (context, _, _) => OnboardingFlow(
        mode: mode,
        onFinished: (_) => Navigator.of(context).pop(),
      ),
      transitionsBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        if (MediaQuery.disableAnimationsOf(context)) {
          return FadeTransition(opacity: curved, child: child);
        }
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween(begin: 0.97, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}
