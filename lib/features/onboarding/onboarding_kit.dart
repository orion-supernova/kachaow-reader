import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format/letter_case.dart';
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
  });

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
  });

  final String? eyebrow;
  final String title;
  final String? body;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (eyebrow != null) ...[
          Text(
            context.upper(eyebrow!),
            style: ka
                .ui(size: 12, weight: FontWeight.w700, color: ka.accent)
                .copyWith(letterSpacing: 1.3),
          ),
          const SizedBox(height: 8),
        ],
        Semantics(
          header: true,
          child: Text(
            title,
            // The hero type, as for a book on its own stage.
            style: compact
                ? ka.displayHero.copyWith(fontSize: 26)
                : ka.displayHero,
          ),
        ),
        if (body != null) ...[
          SizedBox(height: compact ? 6 : 10),
          Text(
            body!,
            style: ka
                .ui(size: compact ? 14.5 : 16, color: ka.inkMuted)
                .copyWith(height: 1.42),
          ),
        ],
      ],
    );
  }
}

/// A slim segmented progress bar: one segment per step, the done ones in
/// the accent, the current one filling in.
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
    final ka = KaTheme.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: SizedBox(
                    height: 4,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: ka.ink.withValues(alpha: 0.09)),
                        AnimatedFractionallySizedBox(
                          duration: Duration(milliseconds: reduce ? 0 : 320),
                          curve: Curves.easeOutCubic,
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: i <= index ? 1 : 0,
                          child: ColoredBox(
                            color: i < index
                                ? ka.accent.withValues(alpha: 0.55)
                                : ka.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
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

  static const Duration period = Duration(milliseconds: 1800);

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
            shadows: const [
              Shadow(
                color: Color(0x66000000),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A selectable card: a leading visual, a title and an optional line, and
/// a check when chosen.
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
    final dark = ka.brightness == Brightness.dark;
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: KaPressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        pressedScale: 0.97,
        borderRadius: BorderRadius.circular(16),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: dense ? 10 : 12,
          ),
          decoration: BoxDecoration(
            color: selected
                ? Color.alphaBlend(
                    ka.accent.withValues(alpha: dark ? 0.14 : 0.07),
                    ka.surfaceRaised,
                  )
                : ka.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected ? ka.accent : ka.ink.withValues(alpha: 0.07),
              width: selected ? 1.6 : 1,
            ),
          ),
          child: Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: ka.ui(size: 15, weight: FontWeight.w600),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: ka
                            .ui(size: 12.5, color: ka.inkMuted)
                            .copyWith(height: 1.3),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: Icon(
                  KaGlyphs.checkCircleFill,
                  size: 22,
                  color: ka.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small selectable capsule (goal minutes, reminder times).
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
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: KaA11y.minTarget(context),
          constraints: const BoxConstraints(minWidth: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? ka.accentFill : ka.fill,
            borderRadius: BorderRadius.circular(KaTheme.radiusPill),
          ),
          child: Center(
            widthFactor: 1,
            child: Text(
              label,
              style: ka
                  .ui(
                    size: 14.5,
                    weight: FontWeight.w600,
                    color: selected ? Colors.white : ka.ink,
                  )
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A rounded stage for demos, on the previews' recessed colour.
class ObStage extends StatelessWidget {
  const ObStage({super.key, required this.child, this.color});

  final Widget child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: ColoredBox(
          color:
              color ??
              (dark
                  ? Color.alphaBlend(
                      Colors.white.withValues(alpha: 0.045),
                      ka.surface,
                    )
                  : Color.alphaBlend(
                      ka.ink.withValues(alpha: 0.045),
                      ka.surface,
                    )),
          child: child,
        ),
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
