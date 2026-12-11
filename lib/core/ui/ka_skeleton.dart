import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';

/// A shimmering placeholder block for content that is still loading
/// (skeleton screens). Holds still under reduce motion.
class KaSkeleton extends StatefulWidget {
  const KaSkeleton({
    super.key,
    this.width,
    this.height,
    this.radius = KaRadius.sm,
  });

  final double? width;
  final double? height;
  final double radius;

  @override
  State<KaSkeleton> createState() => _KaSkeletonState();
}

class _KaSkeletonState extends State<KaSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KaMotion.reduced(context)) {
      _c.stop();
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
    final ka = KaTheme.of(context);
    final base = ka.ink.withValues(alpha: ka.isDark ? 0.07 : 0.06);
    final hi = ka.ink.withValues(alpha: ka.isDark ? 0.13 : 0.1);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value * 3 - 1;
          return Container(
            width: widget.width,
            height: widget.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: LinearGradient(
                begin: Alignment(t - 1, -0.3),
                end: Alignment(t + 1, 0.3),
                colors: [base, hi, base],
              ),
            ),
          );
        },
      ),
    );
  }
}
