import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_app_mark.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../pro/paywall_screen.dart' show FlashWord, NightPanel;
import '../pro/pro_badge.dart';
import '../pro/pro_glyphs.dart';
import '../reader/paged/page_turn.dart';
import '../reader/tts_service.dart';
import '../settings/previews/mode_previews.dart';
import '../settings/previews/page_turn_previews.dart';
import '../settings/previews/preview_paint.dart';
import 'onboarding_kit.dart';

/// The show-and-try steps: welcome and the four ways to read, each a live
/// demo drawn by the reader's own painters.

// ---------------------------------------------------------------------------
// Welcome
// ---------------------------------------------------------------------------

class WelcomeStep extends ConsumerWidget {
  const WelcomeStep({super.key, required this.onNext, this.tour = false});

  final VoidCallback onNext;
  final bool tour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final locale = ref.watch(settingsProvider.select((s) => s.localeCode));
    return ObStepFrame(
      eyebrow: tour ? l10n.ob4TourEyebrow : null,
      title: tour ? l10n.ob4TourTitle : l10n.ob4WelcomeTitle,
      body: l10n.ob4WelcomeBody,
      visual: const _WelcomeVisual(),
      extra: tour
          ? null
          : Row(
              children: [
                Icon(KaGlyphs.globe, size: 18, color: ka.inkMuted),
                const SizedBox(width: 10),
                Expanded(
                  child: KaSegmented<String>(
                    value: locale,
                    options: [('en', l10n.english), ('tr', l10n.turkish)],
                    onChanged: (code) => ref
                        .read(settingsProvider.notifier)
                        .update((s) => s.copyWith(localeCode: code)),
                  ),
                ),
              ],
            ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: tour ? l10n.ob4TourStart : l10n.ob4WelcomeCta,
        large: true,
        expand: true,
        onPressed: onNext,
      ),
    );
  }
}

class _WelcomeVisual extends StatelessWidget {
  const _WelcomeVisual();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return LayoutBuilder(
      builder: (context, c) {
        final h = c.maxHeight.isFinite ? c.maxHeight : 260.0;
        final small = h < 240;
        final reduce = MediaQuery.disableAnimationsOf(context);
        final mark = KaAppMark(size: small ? 48 : 64);
        return ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: NightPanel(
            child: SizedBox.expand(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (reduce)
                      mark
                    else
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0.6, end: 1),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutBack,
                        builder: (_, v, child) => Opacity(
                          opacity: ((v - 0.6) / 0.4).clamp(0, 1),
                          child: Transform.scale(scale: v, child: child),
                        ),
                        child: mark,
                      ),
                    SizedBox(height: small ? 12 : 22),
                    SizedBox(
                      height: small ? 62 : 92,
                      child: FlashWord(
                        words: [
                          l10n.ob4FlashRead,
                          l10n.ob4FlashListen,
                          l10n.ob4FlashGuided,
                          l10n.ob4FlashKaChaow,
                        ],
                        size: small ? 36 : 50,
                        color: const Color(0xFFF4EFE6),
                        period: const Duration(milliseconds: 900),
                      ),
                    ),
                    SizedBox(height: small ? 8 : 16),
                    Text(
                      kAppName.toUpperCase(),
                      style: KaTheme.of(context)
                          .ui(
                            size: 11.5,
                            weight: FontWeight.w700,
                            color: const Color(
                              0xFFF4EFE6,
                            ).withValues(alpha: 0.55),
                          )
                          .copyWith(letterSpacing: 2.2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Ka-Chaow (RSVP)
// ---------------------------------------------------------------------------

class KaChaowStep extends ConsumerStatefulWidget {
  const KaChaowStep({super.key, required this.onNext, this.way = (1, 4)});

  final VoidCallback onNext;

  /// Its place among the ways of reading the flow shows.
  final (int, int) way;

  @override
  ConsumerState<KaChaowStep> createState() => _KaChaowStepState();
}

class _KaChaowStepState extends ConsumerState<KaChaowStep> {
  bool _playing = true;
  bool _tapped = false;
  int _wpm = 350;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsProvider);
    final look = PreviewLook(settings);
    return ObStepFrame(
      eyebrow: l10n.ob4ModeEyebrow(widget.way.$1, widget.way.$2),
      title: l10n.ob4KaChaowTitle,
      body: l10n.ob4KaChaowBody,
      visual: Semantics(
        button: true,
        label: _playing ? l10n.ob4Pause : l10n.ob4Play,
        child: GestureDetector(
          key: const ValueKey('ob-rsvp-stage'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            Haptics.press();
            setState(() {
              _playing = !_playing;
              _tapped = true;
            });
          },
          child: ObStage(
            color: look.paper,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TickerMode(
                  enabled: _playing,
                  child: RsvpPreview(
                    key: ValueKey(_wpm),
                    settings: settings.copyWith(targetWpm: _wpm),
                    maxWordSize: 46,
                    showSpeed: true,
                  ),
                ),
                Positioned(
                  right: 12,
                  top: 12,
                  child: _PlayPill(playing: _playing, look: look),
                ),
                if (!_tapped)
                  Align(
                    alignment: const Alignment(0, 0.62),
                    child: HandHint(
                      gesture: HandGesture.tap,
                      travel: 0,
                      color: _hintColor(look),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      extra: KaSegmented<int>(
        value: _wpm,
        options: [
          for (final w in const [250, 350, 500]) (w, l10n.ob4Wpm(w)),
        ],
        onChanged: (w) => setState(() => _wpm = w),
      ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: widget.onNext,
      ),
    );
  }
}

Color _hintColor(PreviewLook look) =>
    look.dark ? Colors.white : const Color(0xFF2A2520);

class _PlayPill extends StatelessWidget {
  const _PlayPill({required this.playing, required this.look});

  final bool playing;
  final PreviewLook look;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: look.ink.withValues(alpha: 0.08),
      ),
      child: Icon(
        playing ? KaGlyphs.pauseFill : KaGlyphs.playFill,
        size: 15,
        color: look.ink.withValues(alpha: 0.7),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Read: a practice page with the reader's gestures
// ---------------------------------------------------------------------------

/// The gestures the Read practice page teaches, in order.
enum PracticeTask { swipe, tapRight, tapLeft, longPress, tapMiddle }

class ReadStep extends ConsumerStatefulWidget {
  const ReadStep({super.key, required this.onNext, this.way = (2, 4)});

  final VoidCallback onNext;

  /// Its place among the ways of reading the flow shows.
  final (int, int) way;

  @override
  ConsumerState<ReadStep> createState() => _ReadStepState();
}

class _ReadStepState extends ConsumerState<ReadStep>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle = AnimationController(vsync: this)
    ..addListener(_onSettle);
  final ValueNotifier<int> _repaint = ValueNotifier(0);

  final Set<PracticeTask> _done = {};
  PracticeTask? _task = PracticeTask.swipe;
  Timer? _advance;

  int _page = 0;
  double _progress = 0;
  Offset? _finger;
  Offset _grab = Offset.zero;
  double _from = 0;
  double _to = 0;
  Offset? _fingerFrom;
  Offset? _fingerTo;
  bool _dragging = false;
  bool _fromDrag = false;
  bool _chrome = false;
  final Map<int, List<Rect>> _marks = {};

  static const double _pad = 14;

  @override
  void dispose() {
    _advance?.cancel();
    _settle.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _bump() {
    _repaint.value++;
    if (mounted) setState(() {});
  }

  void _complete(PracticeTask t) {
    if (_done.contains(t)) return;
    Haptics.tick();
    _done.add(t);
    _advance?.cancel();
    final next = [
      for (final x in PracticeTask.values)
        if (!_done.contains(x)) x,
    ];
    if (_task == t) {
      _task = null;
      _advance = Timer(const Duration(milliseconds: 500), () {
        if (mounted) setState(() => _task = next.isEmpty ? null : next.first);
      });
    }
    setState(() {});
  }

  Duration _dur(int ms) =>
      Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 1 : ms);

  void _onSettle() {
    final k = Curves.easeOutCubic.transform(_settle.value);
    _progress = _from + (_to - _from) * k;
    if (_fingerFrom != null && _fingerTo != null) {
      _finger = Offset.lerp(_fingerFrom, _fingerTo, k);
    }
    if (_settle.isCompleted) {
      if (_to >= 1) {
        _page++;
        if (_fromDrag) _complete(PracticeTask.swipe);
      }
      _progress = 0;
      _finger = null;
      _fingerFrom = null;
      _fingerTo = null;
    }
    _bump();
  }

  Rect _pageRect(Size stage) => PageTurnStage.pageRectIn(stage, _pad);

  void _turnForward(Size stage, {required bool drag}) {
    final r = _pageRect(stage);
    if (!drag) {
      _grab = Offset(r.width, r.height);
      _fingerFrom = _grab;
    } else {
      _fingerFrom = _finger ?? _grab;
    }
    _fingerTo = fullyTurnedFinger(_grab, r.size);
    _from = drag ? _progress : 0;
    _to = 1;
    _fromDrag = drag;
    _settle.duration = _dur(drag ? 360 : 620);
    _settle.forward(from: 0);
  }

  void _turnBack(Size stage) {
    if (_page == 0) {
      Haptics.tick();
      return;
    }
    final r = _pageRect(stage);
    _page--;
    _grab = Offset(r.width, r.height);
    _fingerFrom = fullyTurnedFinger(_grab, r.size);
    _fingerTo = _grab;
    _from = 1;
    _to = 0;
    _fromDrag = false;
    _settle.duration = _dur(620);
    _settle.forward(from: 0);
  }

  void _onTapUp(TapUpDetails d, Size stage) {
    if (_settle.isAnimating) return;
    final r = _pageRect(stage);
    final x = (d.localPosition.dx - r.left) / r.width;
    if (x > 0.7) {
      _turnForward(stage, drag: false);
      _complete(PracticeTask.tapRight);
    } else if (x < 0.3) {
      final could = _page > 0;
      _turnBack(stage);
      if (could) _complete(PracticeTask.tapLeft);
    } else {
      Haptics.tap();
      setState(() => _chrome = !_chrome);
      if (_chrome) _complete(PracticeTask.tapMiddle);
    }
  }

  void _onLongPress(LongPressStartDetails d, Size stage) {
    if (_settle.isAnimating || _finger != null) return;
    final r = _pageRect(stage);
    final p = d.localPosition - r.topLeft;
    final w = r.width * 0.42;
    final h = math.max(12.0, r.height * 0.05);
    final rect = Rect.fromCenter(center: p, width: w, height: h);
    final clamped = rect.shift(
      Offset(
        rect.left < 8
            ? 8 - rect.left
            : (rect.right > r.width - 8 ? r.width - 8 - rect.right : 0),
        0,
      ),
    );
    Haptics.press();
    setState(() => (_marks[_page] ??= []).add(clamped));
    _complete(PracticeTask.longPress);
  }

  void _onPanStart(DragStartDetails d, Size stage) {
    _settle.stop();
    _dragging = true;
    final r = _pageRect(stage);
    _grab = grabPointFor(d.localPosition - r.topLeft, r.size);
    _finger = _grab;
  }

  void _onPanUpdate(DragUpdateDetails d, Size stage) {
    if (!_dragging) return;
    final r = _pageRect(stage);
    _finger = (_finger ?? _grab) + d.delta;
    final dx = (_grab.dx - _finger!.dx).clamp(0.0, r.width * 1.6);
    _progress = (dx / (r.width * 1.25)).clamp(0.0, 1.0);
    _bump();
  }

  void _onPanEnd(DragEndDetails d, Size stage) {
    if (!_dragging) return;
    _dragging = false;
    final vx = d.velocity.pixelsPerSecond.dx;
    if (_progress > 0.3 || vx < -300) {
      Haptics.tick();
      _turnForward(stage, drag: true);
    } else if (_progress < 0.05 && vx > 300) {
      _finger = null;
      _progress = 0;
      _turnBack(stage);
    } else {
      _fingerFrom = _finger;
      _fingerTo = _grab;
      _from = _progress;
      _to = 0;
      _fromDrag = false;
      _settle.duration = _dur(300);
      _settle.forward(from: 0);
    }
  }

  String _taskText(AppLocalizations l10n, PracticeTask? t) => switch (t) {
    PracticeTask.swipe => l10n.ob4TaskSwipe,
    PracticeTask.tapRight => l10n.ob4TaskTapRight,
    PracticeTask.tapLeft => l10n.ob4TaskTapLeft,
    PracticeTask.longPress => l10n.ob4TaskHold,
    PracticeTask.tapMiddle => l10n.ob4TaskTapMiddle,
    null =>
      _done.length == PracticeTask.values.length
          ? l10n.ob4TaskAllDone
          : l10n.ob4TaskNice,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsProvider);
    final look = PreviewLook(settings);
    final allDone = _done.length == PracticeTask.values.length;
    return ObStepFrame(
      eyebrow: l10n.ob4ModeEyebrow(widget.way.$1, widget.way.$2),
      title: l10n.ob4ReadTitle,
      body: _taskText(l10n, _task),
      visual: ObStage(
        child: LayoutBuilder(
          builder: (context, c) {
            final stage = Size(c.maxWidth, c.maxHeight);
            final r = _pageRect(stage);
            return Semantics(
              label: l10n.ob4ReadStageLabel,
              child: GestureDetector(
                key: const ValueKey('ob-read-stage'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => _onTapUp(d, stage),
                onLongPressStart: (d) => _onLongPress(d, stage),
                onPanStart: (d) => _onPanStart(d, stage),
                onPanUpdate: (d) => _onPanUpdate(d, stage),
                onPanEnd: (d) => _onPanEnd(d, stage),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: PageTurnStage(
                        style: PageTurnStyle.curl,
                        look: look,
                        repaint: _repaint,
                        pagePadding: _pad,
                        frame: (size) {
                          final f = _finger;
                          return TurnFrame(
                            front: _page,
                            progress: _progress,
                            curl: f == null
                                ? null
                                : curlFor(grab: _grab, finger: f, size: size),
                          );
                        },
                      ),
                    ),
                    if (_finger == null && !_settle.isAnimating)
                      for (final m in _marks[_page] ?? const <Rect>[])
                        Positioned.fromRect(
                          rect: m.shift(r.topLeft),
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFFF2C94C,
                                ).withValues(alpha: look.dark ? 0.32 : 0.42),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                        ),
                    _ZoneHint(task: _task, page: r, look: look),
                    _MockChrome(visible: _chrome, page: r, look: look),
                    if (_task != null && !_dragging) _hint(_task!, r, look),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      extra: _TaskChecklist(done: _done, current: _task),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: allDone ? l10n.ob4NextNice : l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: widget.onNext,
      ),
    );
  }

  Widget _hint(PracticeTask t, Rect r, PreviewLook look) {
    final (Offset at, HandGesture g, double travel) = switch (t) {
      PracticeTask.swipe => (r.center, HandGesture.swipeLeft, r.width * 0.5),
      PracticeTask.tapRight => (
        Offset(r.right - r.width * 0.15, r.center.dy),
        HandGesture.tap,
        0.0,
      ),
      PracticeTask.tapLeft => (
        Offset(r.left + r.width * 0.15, r.center.dy),
        HandGesture.tap,
        0.0,
      ),
      PracticeTask.longPress => (
        Offset(r.left + r.width * 0.45, r.top + r.height * 0.4),
        HandGesture.longPress,
        0.0,
      ),
      PracticeTask.tapMiddle => (r.center, HandGesture.tap, 0.0),
    };
    final w = travel + 90;
    return Positioned(
      key: ValueKey(t),
      left: at.dx - w / 2,
      top: at.dy - 55,
      child: HandHint(gesture: g, travel: travel, color: _hintColor(look)),
    );
  }
}

/// The tap zone the current task asks for, softly lit.
class _ZoneHint extends StatelessWidget {
  const _ZoneHint({required this.task, required this.page, required this.look});

  final PracticeTask? task;
  final Rect page;
  final PreviewLook look;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final (double a, double b, String? label) = switch (task) {
      PracticeTask.tapRight => (0.7, 1.0, l10n.ob4ZoneNext),
      PracticeTask.tapLeft => (0.0, 0.3, l10n.ob4ZoneBack),
      PracticeTask.tapMiddle => (0.3, 0.7, l10n.ob4ZoneMenu),
      _ => (0.0, 0.0, null),
    };
    final visible = label != null;
    final ka = KaTheme.of(context);
    return Positioned(
      left: page.left + page.width * a,
      top: page.top,
      width: math.max(1, page.width * (b - a)),
      height: page.height,
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ka.accent.withValues(alpha: look.dark ? 0.14 : 0.08),
              border: Border.all(
                color: ka.accent.withValues(alpha: 0.35),
                width: 1,
              ),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Align(
              alignment: const Alignment(0, 0.86),
              child: label == null
                  ? const SizedBox()
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: ka.accent,
                        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
                      ),
                      child: Text(
                        label,
                        maxLines: 1,
                        style: ka.ui(
                          size: 11,
                          weight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A miniature of the reader's chrome (top and bottom bars) that the
/// centre tap toggles, as in the real reader.
class _MockChrome extends StatelessWidget {
  const _MockChrome({
    required this.visible,
    required this.page,
    required this.look,
  });

  final bool visible;
  final Rect page;
  final PreviewLook look;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final ink = look.ink;
    Widget bar(List<Widget> children) => KaGlass(
      borderRadius: BorderRadius.circular(14),
      tint: look.paper,
      opacity: 0.9,
      shadow: true,
      child: SizedBox(
        height: 34,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: children),
        ),
      ),
    );
    return Positioned.fromRect(
      rect: page.deflate(8),
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 220),
          child: Column(
            children: [
              bar([
                Icon(KaGlyphs.caretLeft, size: 15, color: ink),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    l10n.ty3SampleTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(
                      size: 11.5,
                      weight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
                Icon(KaGlyphs.textAa, size: 15, color: ink),
              ]),
              const Spacer(),
              bar([
                Icon(KaGlyphs.playFill, size: 13, color: ka.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(2),
                    ),
                    alignment: AlignmentDirectional.centerStart,
                    child: FractionallySizedBox(
                      widthFactor: 0.32,
                      child: Container(
                        decoration: BoxDecoration(
                          color: ka.accent,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '32%',
                  style: ka
                      .ui(size: 11, color: ink.withValues(alpha: 0.7))
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskChecklist extends StatelessWidget {
  const _TaskChecklist({required this.done, required this.current});

  final Set<PracticeTask> done;
  final PracticeTask? current;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    String label(PracticeTask t) => switch (t) {
      PracticeTask.swipe => l10n.ob4ChipSwipe,
      PracticeTask.tapRight => l10n.ob4ChipTapRight,
      PracticeTask.tapLeft => l10n.ob4ChipTapLeft,
      PracticeTask.longPress => l10n.ob4ChipHold,
      PracticeTask.tapMiddle => l10n.ob4ChipMiddle,
    };
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final t in PracticeTask.values)
          AnimatedContainer(
            key: ValueKey('ob-task-${t.name}'),
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.fromLTRB(8, 5, 10, 5),
            decoration: BoxDecoration(
              color: done.contains(t)
                  ? const Color(0xFF3B9878).withValues(alpha: 0.14)
                  : (t == current
                        ? ka.accent.withValues(alpha: 0.12)
                        : ka.fill),
              borderRadius: BorderRadius.circular(KaTheme.radiusPill),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  done.contains(t)
                      ? KaGlyphs.checkCircleFill
                      : KaGlyphs.handTap,
                  size: 14,
                  color: done.contains(t)
                      ? const Color(0xFF3B9878)
                      : (t == current ? ka.accent : ka.inkMuted),
                ),
                const SizedBox(width: 5),
                Text(
                  label(t),
                  style: ka.ui(
                    size: 12.5,
                    weight: FontWeight.w600,
                    color: done.contains(t) || t == current
                        ? ka.ink
                        : ka.inkMuted,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Listen
// ---------------------------------------------------------------------------

class ListenStep extends ConsumerStatefulWidget {
  const ListenStep({super.key, required this.onNext, this.way = (3, 4)});

  final VoidCallback onNext;

  /// Its place among the ways of reading the flow shows.
  final (int, int) way;

  @override
  ConsumerState<ListenStep> createState() => _ListenStepState();
}

class _ListenStepState extends ConsumerState<ListenStep> {
  bool _speaking = false;
  TtsService? _tts;

  @override
  void dispose() {
    final tts = _tts;
    if (tts != null) unawaited(tts.stop());
    super.dispose();
  }

  Future<void> _speak() async {
    final l10n = AppLocalizations.of(context)!;
    final code = ref.read(settingsProvider).localeCode;
    Haptics.press();
    final TtsService tts = _tts ?? ref.read(ttsServiceProvider);
    _tts = tts;
    if (_speaking) {
      await tts.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    setState(() => _speaking = true);
    final ok = await tts.speak(
      text: '${l10n.ty3SampleText1} ${l10n.ty3SampleText2}',
      language: code == 'tr' ? 'tr-TR' : 'en-US',
      rate: 0.5,
    );
    if (!ok && mounted) setState(() => _speaking = false);
    // The sample is short; settle the button back after it.
    Future.delayed(const Duration(seconds: 12), () {
      if (mounted) setState(() => _speaking = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsProvider);
    final look = PreviewLook(settings);
    return ObStepFrame(
      eyebrow: l10n.ob4ModeEyebrow(widget.way.$1, widget.way.$2),
      title: l10n.ob4ListenTitle,
      body: l10n.ob4ListenBody,
      visual: ObStage(
        color: look.paper,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 70),
              child: FlowPreview(
                settings: settings,
                listen: true,
                fontSize: 17,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 12,
              child: Center(
                child: KaButton(
                  key: const ValueKey('ob-listen-play'),
                  label: _speaking ? l10n.ob4ListenStop : l10n.ob4ListenPlay,
                  icon: _speaking
                      ? KaGlyphs.pauseFill
                      : KaGlyphs.speakerHighFill,
                  style: KaButtonStyle.ink,
                  onPressed: _speak,
                ),
              ),
            ),
          ],
        ),
      ),
      extra: const _VoiceTiers(),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: widget.onNext,
      ),
    );
  }
}

/// System and small neural voices are free; Advanced and ElevenLabs are
/// Pro.
class _VoiceTiers extends StatelessWidget {
  const _VoiceTiers();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    Widget pill(String text, {bool pro = false}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: pro ? ka.accent.withValues(alpha: 0.10) : ka.fill,
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pro ? KaGlyphs.headphonesFill : KaGlyphs.waveformFill,
            size: 13,
            color: pro ? ka.accent : ka.inkMuted,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: ka.ui(size: 12.5, weight: FontWeight.w600),
            ),
          ),
          if (pro) ...[const SizedBox(width: 6), const ProBadge()],
        ],
      ),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        pill(l10n.ob4VoicesSystem),
        pill(l10n.ob4VoicesNeural),
        pill(l10n.ob4VoicesPro, pro: true),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Guided
// ---------------------------------------------------------------------------

class GuidedStep extends ConsumerStatefulWidget {
  const GuidedStep({super.key, required this.onNext, this.way = (4, 4)});

  final VoidCallback onNext;

  /// Its place among the ways of reading the flow shows.
  final (int, int) way;

  @override
  ConsumerState<GuidedStep> createState() => _GuidedStepState();
}

class _GuidedStepState extends ConsumerState<GuidedStep> {
  HighlightGranularity? _granularity;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(settingsProvider);
    final g = _granularity ?? settings.bookGranularity;
    final s = settings.copyWith(bookGranularity: g);
    final look = PreviewLook(s);
    return ObStepFrame(
      eyebrow: l10n.ob4ModeEyebrow(widget.way.$1, widget.way.$2),
      title: l10n.ob4GuidedTitle,
      body: l10n.ob4GuidedBody,
      visual: ObStage(
        color: look.paper,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: FlowPreview(
            key: ValueKey(g),
            settings: s,
            listen: false,
            fontSize: 17,
          ),
        ),
      ),
      extra: KaSegmented<HighlightGranularity>(
        value: g,
        options: [
          (HighlightGranularity.word, l10n.ob4GuidedWord),
          (HighlightGranularity.sentence, l10n.ob4GuidedSentence),
        ],
        onChanged: (v) {
          setState(() => _granularity = v);
          ref
              .read(settingsProvider.notifier)
              .update((x) => x.copyWith(bookGranularity: v));
        },
      ),
      primary: KaButton(
        key: const ValueKey('ob-next'),
        label: l10n.ob4Next,
        large: true,
        expand: true,
        onPressed: widget.onNext,
      ),
    );
  }
}
