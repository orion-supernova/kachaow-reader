import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_pressable.dart';
import 'ka_surfaces.dart';

/// A round frosted-glass icon button: the control that floats over content
/// (the reader's top bar, the expanded player). A soft blur of what's
/// behind, a hairline rim and a gentle lift; it eases down under the
/// finger. The hit target never drops below the platform minimum.
///
/// With a [label] it grows into a glass pill (icon + word), for the few
/// actions worth naming ("Ask").
class KaGlassIconButton extends StatelessWidget {
  const KaGlassIconButton({
    super.key,
    this.icon,
    this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.label,
    this.size = 40,
    this.iconSize = 19,
    this.selected = false,
    this.color,
  });

  final IconData? icon;

  /// A drawn mark ([KaMark]) in place of [icon]; coloured and sized
  /// through [IconTheme].
  final Widget? glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Shown beside the icon, turning the circle into a pill.
  final String? label;
  final double size;
  final double iconSize;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final fg =
        color ??
        (selected ? ka.accent : ka.ink).withValues(
          alpha: onPressed == null ? 0.35 : 1,
        );
    final text = label;
    final glass = KaGlass.recipe(
      KaGlassRecipe.chrome,
      ka: ka,
      borderRadius: BorderRadius.circular(size / 2),
      shadow: true,
      tint: selected ? Color.alphaBlend(ka.accentSoft, ka.surfaceRaised) : null,
      child: SizedBox(
        height: size,
        width: text == null ? size : null,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: text == null ? 0 : 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (glyph case final g?)
                IconTheme.merge(
                  data: IconThemeData(color: fg, size: iconSize + 1),
                  child: g,
                )
              else
                Icon(icon, size: iconSize, color: fg),
              if (text != null) ...[
                const SizedBox(width: 7),
                Text(
                  text,
                  maxLines: 1,
                  // The pill has a fixed height: the word grows only a
                  // little with large text (the tooltip says it in full).
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.2),
                  style: ka.ui(size: 14.5, weight: FontWeight.w600, color: fg),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final target = math.max(KaA11y.minTarget(context), size);
    return KaPressable(
      onTap: onPressed,
      pressedScale: 0.9,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: selected ? true : null,
      hoverColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: target, minHeight: target),
        child: Center(widthFactor: 1, heightFactor: 1, child: glass),
      ),
    );
  }
}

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
