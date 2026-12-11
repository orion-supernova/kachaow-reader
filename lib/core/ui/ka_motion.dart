import 'package:flutter/material.dart';

import '../theme/ka_tokens.dart';

/// Content arriving: fades in while rising a few points into place, after
/// a [KaMotion.stagger] delay for its [index] — so a screen assembles
/// top to bottom instead of popping in at once.
///
/// It plays once, when first built. Under reduce motion (or with [enabled]
/// false) the child simply appears. It never changes layout: the child
/// takes its full size from the first frame, so nothing below it jumps.
class KaEntrance extends StatefulWidget {
  const KaEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.rise = 14,
    this.enabled = true,
  });

  final Widget child;

  /// Position in its group (the stagger order).
  final int index;

  /// How far below its place the child starts, in points.
  final double rise;

  final bool enabled;

  @override
  State<KaEntrance> createState() => _KaEntranceState();
}

class _KaEntranceState extends State<KaEntrance>
    with SingleTickerProviderStateMixin {
  // The stagger delay is the head of one controller's run (an Interval),
  // not a Timer: one ticker per tile, nothing left pending on dispose.
  late final Duration _delay = KaMotion.stagger(widget.index);
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: KaMotion.slow + _delay,
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _c,
    curve: Interval(
      _delay.inMilliseconds / (KaMotion.slow + _delay).inMilliseconds,
      1,
      curve: KaMotion.emphasized,
    ),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!widget.enabled || KaMotion.reduced(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      builder: (context, child) {
        final v = _t.value;
        if (v >= 1) return child!;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.rise * (1 - v)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Switches between children with the app's "fade through": the old one
/// fades out quickly, the new one fades in while settling from a hair
/// smaller — a focus pull, not a slide, so nothing on the screen appears to
/// travel. For swapping whole surfaces in place (reading modes, a tab's
/// state). Children need distinct keys.
class KaFadeThrough extends StatelessWidget {
  const KaFadeThrough({super.key, required this.child, this.scale = 0.985});

  final Widget child;

  /// Where the incoming child's scale starts (1 = no scale).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final reduce = KaMotion.reduced(context);
    return AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.base),
      reverseDuration: KaMotion.duration(context, KaMotion.quick),
      switchInCurve: KaMotion.emphasized,
      switchOutCurve: KaMotion.exit,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      transitionBuilder: (child, anim) {
        final fade = FadeTransition(opacity: anim, child: child);
        if (reduce || scale == 1) return fade;
        return ScaleTransition(
          scale: Tween(begin: scale, end: 1.0).animate(anim),
          child: fade,
        );
      },
      child: child,
    );
  }
}
