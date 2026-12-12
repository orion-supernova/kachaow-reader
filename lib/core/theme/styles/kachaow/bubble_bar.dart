import 'package:flutter/material.dart';

import '../../ka_skin.dart';
import '../../ka_style.dart';
import '../../ka_theme.dart';
import '../../ka_tokens.dart';
import 'kachaow_ink.dart';

/// The bubble bar: Ka-Chaow!'s tab bar. A floating comic panel (thick ink
/// line, hard shadow) holding the destinations; the current one speaks
/// up as a filled speech bubble whose tail breaks out through the panel's
/// lower edge toward the bottom of the screen. Changing tabs, the new
/// bubble pops (0.8 → 1.06 → 1) out of a burst of halftone dots. Under
/// reduce motion it simply changes.
class BubbleBar extends StatefulWidget {
  const BubbleBar({super.key, required this.spec, required this.height});

  final KaNavBarSpec spec;
  final double height;

  /// How far the chosen bubble's tail hangs below the bar.
  static const double tailOut = 7;

  @override
  State<BubbleBar> createState() => _BubbleBarState();
}

class _BubbleBarState extends State<BubbleBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pop = AnimationController(
    vsync: this,
    value: 1,
  );

  static final Animatable<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.8,
        end: 1.06,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 60,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.06,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 40,
    ),
  ]);

  @override
  void didUpdateWidget(BubbleBar old) {
    super.didUpdateWidget(old);
    if (old.spec.selectedIndex == widget.spec.selectedIndex) return;
    final d = KaMotion.duration(context, KaMotion.ease);
    if (d == Duration.zero) {
      _pop.value = 1;
    } else {
      _pop
        ..duration = d
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final s = widget.spec;
    return SizedBox(
      height: widget.height,
      child: InkPanel(
        fill: KcInk.paper(ka),
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        radius: 16,
        seed: 3,
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.xs + 2),
        child: Row(
          children: [
            for (final (i, item) in s.items.indexed)
              Expanded(
                child: s.tab(
                  i,
                  i == s.selectedIndex
                      ? AnimatedBuilder(
                          animation: _pop,
                          builder: (context, child) => _Bubble(
                            item: item,
                            textScale: s.textScale,
                            scale: _scale.transform(_pop.value),
                            burst: _pop.value,
                          ),
                        )
                      : _Quiet(item: item, textScale: s.textScale),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The current tab: a filled speech bubble, the glyph and the word in
/// white on the accent, its tail pointing down out of the bar.
class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.item,
    required this.textScale,
    required this.scale,
    required this.burst,
  });

  final KaNavItem item;
  final TextScaler textScale;
  final double scale;
  final double burst;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // The bubble sits a little high in its slot; the tail reaches from
    // its lower edge, across the bar's own line, toward the screen edge.
    const top = 7.0, bottom = 9.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: top - 6,
          bottom: bottom - 6,
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: DotBurstPainter(t: burst, color: KcInk.line(ka)),
            ),
          ),
        ),
        Positioned.fill(
          top: top,
          bottom: bottom,
          left: KaSpace.xxs,
          right: KaSpace.xxs,
          child: Transform.scale(
            scale: scale,
            alignment: Alignment(rtl ? 0.4 : -0.4, 1),
            child: CustomPaint(
              painter: BubblePainter(
                fill: ka.accentFill,
                line: KcInk.line(ka),
                tail: bottom + BubbleBar.tailOut,
                tailAt: 0.3,
                radius: 14,
                rtl: rtl,
              ),
              child: _TabFace(
                item: item,
                selected: true,
                color: Colors.white,
                textScale: textScale,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A tab at rest: the glyph over its word, muted.
class _Quiet extends StatelessWidget {
  const _Quiet({required this.item, required this.textScale});

  final KaNavItem item;
  final TextScaler textScale;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 7, bottom: 9),
      child: _TabFace(
        item: item,
        selected: false,
        color: ka.inkMuted,
        textScale: textScale,
      ),
    );
  }
}

class _TabFace extends StatelessWidget {
  const _TabFace({
    required this.item,
    required this.selected,
    required this.color,
    required this.textScale,
  });

  final KaNavItem item;
  final bool selected;
  final Color color;
  final TextScaler textScale;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(selected ? item.activeIcon : item.icon, size: 21, color: color),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              context.labelCase(item.label),
              maxLines: 1,
              textScaler: textScale,
              style: ka
                  .ui(
                    size: 10.5,
                    weight: selected ? FontWeight.w800 : FontWeight.w700,
                    color: color,
                  )
                  .copyWith(letterSpacing: 0.9, height: 1.1),
            ),
          ),
        ],
      ),
    );
  }
}
