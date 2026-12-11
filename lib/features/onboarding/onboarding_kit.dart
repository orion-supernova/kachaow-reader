import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../pro/pro_glyphs.dart';

/// Shared pieces of the onboarding flow: the step frame (visual + words +
/// actions, portrait or side by side), the progress bar, the animated
/// finger hints, and selectable tiles.

/// Whether the flow lays steps out side by side (landscape phones, iPad
/// landscape, desktop windows).
bool obWide(Size s) => s.width > s.height && s.width >= 600;

/// A step's frame. Portrait: the visual on top taking the spare height,
/// the words, then the actions pinned at the bottom. Wide: the visual on
/// the left, words and actions on the right.
class ObStepFrame extends StatelessWidget {
  const ObStepFrame({
    super.key,
    required this.title,
    required this.primary,
    this.eyebrow,
    this.body,
    this.visual,
    this.extra,
    this.secondary,
    this.scrollable = false,
    this.dropCap = false,
  });

  /// Open the body with a drop cap, as a chapter opens (the welcome, the
  /// first book).
  final bool dropCap;

  final String? eyebrow;
  final String title;
  final String? body;

  /// The demo / illustration. Null for form-like steps.
  final Widget? visual;

  /// Controls under the words (chips, segmented controls).
  final Widget? extra;

  final Widget primary;
  final Widget? secondary;

  /// Form steps scroll their words and [extra]; the actions stay pinned.
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    // The demos are pictures of the app in a fixed stage: their text grows
    // a little with the reader's size, the step's own words fully.
    final visual = this.visual == null
        ? null
        : MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: this.visual!,
          );
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        final compact = size.height < 600;
        // The words rise in once the step has slid in (at once under
        // reduce motion).
        final words = KaEntrance(
          index: 1,
          child: _Words(
            eyebrow: eyebrow,
            title: title,
            body: body,
            compact: compact,
            dropCap: dropCap,
          ),
        );
        final actions = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [primary, ?secondary],
        );

        if (obWide(size)) {
          final side = math.min(440.0, size.width * 0.44);
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (visual != null) ...[
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: visual,
                  ),
                ),
                const SizedBox(width: 36),
              ] else
                const Spacer(),
              SizedBox(
                width: visual == null
                    ? math.min(560.0, size.width * 0.6)
                    : side,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              words,
                              if (extra != null) ...[
                                const SizedBox(height: 18),
                                extra!,
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    actions,
                  ],
                ),
              ),
              if (visual == null) const Spacer(),
            ],
          );
        }

        // Larger text scrolls the whole step (demo, words and controls)
        // instead of squeezing the demo to nothing.
        final bigText = MediaQuery.textScalerOf(context).scale(10) > 12;
        final column = ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: scrollable || visual == null || bigText
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.only(top: 8, bottom: 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (visual != null) ...[
                              SizedBox(
                                height: compact ? 150 : 210,
                                child: visual,
                              ),
                              const SizedBox(height: 18),
                            ],
                            words,
                            if (extra != null) ...[
                              SizedBox(height: compact ? 14 : 20),
                              extra!,
                            ],
                          ],
                        ),
                      ),
                    ),
                    actions,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: visual),
                    SizedBox(height: compact ? 14 : 22),
                    words,
                    if (extra != null) ...[
                      SizedBox(height: compact ? 10 : 16),
                      extra!,
                    ],
                    SizedBox(height: compact ? 14 : 22),
                    actions,
                  ],
                ),
        );
        return Center(child: column);
      },
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({
    required this.eyebrow,
    required this.title,
    required this.body,
    required this.compact,
    this.dropCap = false,
  });

  final String? eyebrow;
  final String title;
  final String? body;
  final bool compact;
  final bool dropCap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (eyebrow != null) ...[
          KaSmallCaps(eyebrow!, dot: true, color: ka.ink),
          const SizedBox(height: KaSpace.s + 2),
        ],
        Semantics(
          header: true,
          child: Text(
            title,
            // The hero type, as for a book on its own stage.
            style: compact ? ka.title1 : ka.displayHero,
          ),
        ),
        if (body != null) ...[
          SizedBox(height: compact ? KaSpace.s : KaSpace.m),
          if (dropCap && !compact)
            KaDropCap(
              text: body!,
              style: ka
                  .serif(size: 17, color: ka.inkMuted)
                  .copyWith(height: 1.45),
            )
          else
            Text(
              body!,
              style: ka
                  .serif(size: compact ? 15 : 17, color: ka.inkMuted)
                  .copyWith(height: 1.45),
            ),
        ],
      ],
    );
  }
}

/// Where you are in the flow, set as a progress line: a hairline that
/// fills with ink up to the current step and ends in the pivot dot.
class ObProgress extends StatelessWidget {
  const ObProgress({
    super.key,
    required this.count,
    required this.index,
    required this.label,
  });

  final int count;
  final int index;
  final String label;

  @override
  Widget build(BuildContext context) {
    final target = count <= 0 ? 0.0 : (index + 1) / count;
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: target),
          duration: KaMotion.duration(context, KaMotion.arrive),
          curve: KaMotion.standard,
          builder: (context, v, _) => KaDotProgress(value: v.clamp(0.0, 1.0)),
        ),
      ),
    );
  }
}

/// The gesture a [HandHint] acts out.
enum HandGesture { tap, swipeLeft, swipeRight, longPress }

/// An animated fingertip acting out a gesture over a demo: a soft touch
/// dot with an expanding ring (tap), a glide with a fading trail
/// (swipe), or a ring that fills while held (long-press). Still and
/// centred on the spot under reduced motion. Never takes touches.
class HandHint extends StatefulWidget {
  const HandHint({
    super.key,
    required this.gesture,
    this.travel = 120,
    this.color = Colors.white,
  });

  final HandGesture gesture;

  /// How far a swipe travels.
  final double travel;
  final Color color;

  static const Duration period = KaMotion.breath;

  @override
  State<HandHint> createState() => _HandHintState();
}

class _HandHintState extends State<HandHint>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: HandHint.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c
        ..stop()
        ..value = 0.45;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: widget.travel + 90,
          height: 110,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => CustomPaint(
              painter: _HandPainter(
                t: _c.value,
                gesture: widget.gesture,
                travel: widget.travel,
                color: widget.color,
              ),
              child: _HandGlyph(
                t: _c.value,
                gesture: widget.gesture,
                travel: widget.travel,
                color: widget.color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the fingertip is at phase [t], relative to the hint's centre.
Offset _tipAt(double t, HandGesture g, double travel) {
  switch (g) {
    case HandGesture.swipeLeft:
    case HandGesture.swipeRight:
      final dir = g == HandGesture.swipeLeft ? -1.0 : 1.0;
      final k = Curves.easeInOutCubic.transform(
        ((t - 0.15) / 0.55).clamp(0, 1),
      );
      return Offset(dir * travel * (k - 0.5), 0);
    case HandGesture.tap:
    case HandGesture.longPress:
      return Offset.zero;
  }
}

/// How firmly the finger is down at [t] (0 lifted … 1 pressed).
double _pressAt(double t, HandGesture g) => switch (g) {
  HandGesture.tap =>
    t < 0.2
        ? t / 0.2
        : t < 0.32
        ? 1 - (t - 0.2) / 0.12
        : 0,
  HandGesture.longPress =>
    t < 0.12
        ? t / 0.12
        : t < 0.75
        ? 1
        : math.max(0, 1 - (t - 0.75) / 0.1),
  _ =>
    t < 0.12
        ? t / 0.12
        : t < 0.72
        ? 1
        : math.max(0, 1 - (t - 0.72) / 0.1),
};

class _HandPainter extends CustomPainter {
  _HandPainter({
    required this.t,
    required this.gesture,
    required this.travel,
    required this.color,
  });

  final double t;
  final HandGesture gesture;
  final double travel;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final tip = c + _tipAt(t, gesture, travel);
    final press = _pressAt(t, gesture);
    final visible = (t < 0.9 ? 1.0 : 1 - (t - 0.9) / 0.1).clamp(0.0, 1.0);

    // Swipe trail.
    if (gesture == HandGesture.swipeLeft || gesture == HandGesture.swipeRight) {
      final start = c + _tipAt(0.15, gesture, travel);
      final trail = Paint()
        ..shader = LinearGradient(
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0.45 * press * visible),
          ],
        ).createShader(Rect.fromPoints(start, tip))
        ..strokeWidth = 14
        ..strokeCap = StrokeCap.round;
      if ((tip - start).distance > 2) canvas.drawLine(start, tip, trail);
    }

    // Tap ripple ring.
    if (gesture == HandGesture.tap && t > 0.18 && t < 0.7) {
      final k = (t - 0.18) / 0.52;
      canvas.drawCircle(
        tip,
        16 + 26 * Curves.easeOutCubic.transform(k),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(alpha: 0.7 * (1 - k)),
      );
    }

    // Long-press progress ring.
    if (gesture == HandGesture.longPress && t > 0.12 && t < 0.85) {
      final k = ((t - 0.12) / 0.55).clamp(0.0, 1.0);
      final rect = Rect.fromCircle(center: tip, radius: 26);
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * k,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: 0.85),
      );
    }

    // The touch dot.
    final r = 15 - 3 * press;
    canvas.drawCircle(
      tip,
      r + 6,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.14 * visible)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      tip,
      r,
      Paint()..color = color.withValues(alpha: (0.55 + 0.3 * press) * visible),
    );
  }

  @override
  bool shouldRepaint(_HandPainter old) =>
      old.t != t || old.gesture != gesture || old.color != color;
}

/// The pointing hand under the touch dot.
class _HandGlyph extends StatelessWidget {
  const _HandGlyph({
    required this.t,
    required this.gesture,
    required this.travel,
    required this.color,
  });

  final double t;
  final HandGesture gesture;
  final double travel;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final tip = _tipAt(t, gesture, travel);
    final press = _pressAt(t, gesture);
    final visible = (t < 0.9 ? 1.0 : 1 - (t - 0.9) / 0.1).clamp(0.0, 1.0);
    return Center(
      child: Transform.translate(
        offset: tip + Offset(14, 30 - 4 * press),
        child: Opacity(
          opacity: visible,
          child: Icon(
            KaGlyphs.handPointingFill,
            size: 40,
            color: color,
            shadows: [
              Shadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A choice set on the page: a leading visual, the title in serif and an
/// optional italic line, the pivot dot at the trailing edge (a ring until
/// chosen), and a hairline under it. No card: a list of these reads like
/// a column of options in a printed form.
class ObChoiceTile extends StatelessWidget {
  const ObChoiceTile({
    super.key,
    required this.selected,
    required this.onTap,
    required this.title,
    this.subtitle,
    this.leading,
    this.dense = false,
  });

  final bool selected;
  final VoidCallback onTap;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: KaPressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        pressedScale: 1,
        pressedOpacity: 0.6,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(
                vertical: dense ? KaSpace.s + 2 : KaSpace.m,
              ),
              child: Row(
                children: [
                  if (leading != null) ...[
                    leading!,
                    const SizedBox(width: KaSpace.m),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: KaMotion.duration(context, KaMotion.quick),
                          style: ka
                              .serif(size: 16.5)
                              .copyWith(
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                              ),
                          child: Text(title),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: KaSpace.xxs),
                          Text(subtitle!, style: ka.marginNoteSmall),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: KaSpace.m),
                  KaPivotDot(
                    size: KaRules.dot + 2,
                    hollow: !selected,
                    color: selected ? ka.accent : ka.inkFaint,
                  ),
                ],
              ),
            ),
            selected ? KaRule.section(color: ka.ink) : const KaRule.hairline(),
          ],
        ),
      ),
    );
  }
}

/// A small choice set as a word (goal minutes, reminder times): tabular
/// serif figures in muted ink, the chosen one in ink with the pivot dot
/// under it. No capsule.
class ObChip extends StatelessWidget {
  const ObChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: KaPressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        pressedScale: 0.94,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 56,
            minHeight: KaA11y.minTarget(context),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  style: ka.tabular(
                    ka
                        .serif(size: 16, color: selected ? ka.ink : ka.inkMuted)
                        .copyWith(
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                  ),
                ),
                const SizedBox(height: KaSpace.xs),
                AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: KaMotion.duration(context, KaMotion.quick),
                  child: const KaPivotDot(size: KaRules.dot - 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The stage a demo plays on: a plate of the page, set off by a hairline
/// frame with square shoulders, like an illustration printed in a book.
/// No gradient, no shadow.
class ObStage extends StatelessWidget {
  const ObStage({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? ka.surface,
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(
          color: ka.ink.withValues(alpha: ka.isDark ? 0.22 : 0.28),
          width: KaRules.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KaRadius.button),
        child: child,
      ),
    );
  }
}

/// A plain text action under the primary button ("Not now", "Skip").
class ObTextAction extends StatelessWidget {
  const ObTextAction({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: KaButton(
        label: label,
        style: KaButtonStyle.plain,
        onPressed: onTap,
      ),
    );
  }
}
