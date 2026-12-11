import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../format/letter_case.dart';
import '../theme/app_icons.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_pressable.dart';

/// Frosted glass: a backdrop blur under a translucent tint of the canvas
/// and a rim that catches the light — brighter along the top edge, fading
/// to a hairline at the bottom — so the pane reads as a material with a
/// thickness, not a flat cut-out. For chrome that floats over content (the
/// tab bar, the reader's bars, toolbars over scrolling lists). See
/// [KaGlassRecipe] for the standard blur / opacity pairs.
class KaGlass extends StatelessWidget {
  const KaGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.tint,
    this.opacity = 0.78,
    this.blur = 24,
    this.border = true,
    this.shadow = false,
  });

  /// Glass made to a [recipe].
  KaGlass.recipe(
    KaGlassRecipe recipe, {
    super.key,
    required KaTheme ka,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.tint,
    this.border = true,
    this.shadow = false,
  }) : opacity = recipe.opacity(ka),
       blur = recipe.blur;

  final Widget child;
  final BorderRadius borderRadius;

  /// The glass colour; defaults to the theme's raised surface.
  final Color? tint;
  final double opacity;
  final double blur;
  final bool border;

  /// A soft lift shadow, for floating capsules.
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final base = tint ?? ka.surfaceRaised;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow ? KaShadows.of(ka, KaElevation.floating) : null,
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: CustomPaint(
            foregroundPainter: border
                ? _GlassRimPainter(radius: borderRadius, dark: dark)
                : null,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: base.withValues(alpha: opacity),
                borderRadius: borderRadius,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The glass pane's rim: a hairline stroked with a vertical gradient, lit
/// at the top edge (where light would catch a sheet of glass) and settling
/// into a plain hairline below.
class _GlassRimPainter extends CustomPainter {
  _GlassRimPainter({required this.radius, required this.dark});

  final BorderRadius radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const w = 0.8;
    final rect = (Offset.zero & size).deflate(w / 2);
    final rrect = radius.toRRect(rect);
    final top = dark
        ? Colors.white.withValues(alpha: 0.2)
        : Colors.white.withValues(alpha: 0.95);
    final rest = dark
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.black.withValues(alpha: 0.07);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [top, rest, rest],
        stops: [0, math.min(1, 22 / size.height), 1],
      ).createShader(Offset.zero & size);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_GlassRimPainter old) =>
      old.radius != radius || old.dark != dark;
}

/// A grouped list in the Apple "inset grouped" manner: an optional small
/// caption above a rounded card whose rows are separated by inset
/// hairlines, and an optional footnote below.
class KaGroup extends StatelessWidget {
  const KaGroup({
    super.key,
    this.header,
    this.footer,
    required this.children,
    this.margin = const EdgeInsets.only(top: 22),
    this.dividerIndent = 16,
  });

  final String? header;
  final String? footer;
  final List<Widget> children;
  final EdgeInsets margin;

  /// Where separators start (align them with the row text, past an icon).
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Padding(
            padding: EdgeInsets.only(left: dividerIndent),
            child: Container(height: 0.6, color: ka.hairline),
          ),
        );
      }
    }
    return Padding(
      padding: margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 7),
              child: Text(
                context.upper(header!),
                style: ka
                    .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
                    .copyWith(letterSpacing: 0.6),
              ),
            ),
          ClipRRect(
            borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
            child: ColoredBox(
              color: ka.surface,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          ),
          if (footer != null && footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 7, 16, 0),
              child: Text(
                footer!,
                style: ka
                    .ui(size: 12.5, color: ka.inkMuted)
                    .copyWith(height: 1.35),
              ),
            ),
        ],
      ),
    );
  }
}

/// A coloured rounded-square glyph badge (the settings-row icon).
class KaIconBadge extends StatelessWidget {
  const KaIconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 30,
  });

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.27),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(color, Colors.white, 0.12)!, color],
        ),
      ),
      child: Icon(icon, size: size * 0.6, color: Colors.white),
    );
  }
}

/// One row of a [KaGroup]: optional leading badge, title and subtitle,
/// and a trailing widget (a value, a switch, or a chevron when [onTap]).
class KaListRow extends StatelessWidget {
  const KaListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.value,
    this.onTap,
    this.chevron,
    this.destructive = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  /// A muted trailing value (e.g. "250 wpm").
  final String? value;
  final VoidCallback? onTap;

  /// Show a disclosure chevron; defaults to true when [onTap] is set and no
  /// [trailing] is given.
  final bool? chevron;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final sub = subtitle;
    final showChevron = chevron ?? (onTap != null && trailing == null);
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 50),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: ka.ui(
                      size: 15.5,
                      weight: FontWeight.w500,
                      color: destructive ? ka.accent : ka.ink,
                    ),
                  ),
                  if (sub != null && sub.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        sub,
                        style: ka
                            .ui(size: 12.5, color: ka.inkMuted)
                            .copyWith(height: 1.3),
                      ),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 10),
              Text(value!, style: ka.ui(size: 15, color: ka.inkMuted)),
            ],
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
            if (showChevron) ...[
              const SizedBox(width: 6),
              Icon(
                context.icons.chevronRight,
                size: 16,
                color: ka.inkFaint.withValues(alpha: 0.7),
              ),
            ],
          ],
        ),
      ),
    );
    if (onTap == null) return row;
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: row,
    );
  }
}

/// Opens a modal sheet in the app's style: a rounded raised card with a
/// grabber, sized to its content, blurred dim behind.
Future<T?> showKaSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool scrollControlled = true,
  double maxHeightFraction = 0.9,
  Color? barrierColor,
}) {
  final ka = KaTheme.of(context);
  final reduce = KaMotion.reduced(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollControlled,
    useSafeArea: true,
    showDragHandle: false,
    backgroundColor: ka.surfaceRaised,
    // Sheets rise on the emphasized curve (quick start, long glide) and
    // drop away faster than they came; under reduce motion they appear.
    sheetAnimationStyle: reduce
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: KaMotion.page,
            reverseDuration: KaMotion.base,
            curve: KaMotion.emphasized,
            reverseCurve: KaMotion.exit,
          ),
    barrierColor: barrierColor ?? ka.scrim,
    constraints: BoxConstraints(
      maxWidth: 640,
      maxHeight: MediaQuery.sizeOf(context).height * maxHeightFraction,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(KaTheme.radiusSheet),
      ),
    ),
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const KaGrabber(),
        Flexible(child: builder(context)),
      ],
    ),
  );
}

/// The small pill at the top of a sheet.
class KaGrabber extends StatelessWidget {
  const KaGrabber({super.key});

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 8, bottom: 6),
        width: 36,
        height: 5,
        decoration: BoxDecoration(
          color: ka.inkFaint.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(3),
        ),
      ),
    );
  }
}

/// A sheet's title bar: a centred title and an optional round close /
/// done button on the trailing side.
class KaSheetHeader extends StatelessWidget {
  const KaSheetHeader({
    super.key,
    required this.title,
    this.onClose,
    this.closeTooltip,
    this.trailing,
  });

  final String title;
  final VoidCallback? onClose;
  final String? closeTooltip;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(title, style: ka.ui(size: 19, weight: FontWeight.w700)),
          ),
          ?trailing,
          if (onClose != null)
            KaPressable(
              onTap: onClose,
              pressedScale: 0.88,
              tooltip: closeTooltip,
              semanticLabel: closeTooltip,
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: ka.ink.withValues(alpha: 0.07),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      context.icons.close,
                      size: 15,
                      color: ka.inkMuted,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
