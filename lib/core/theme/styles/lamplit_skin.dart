import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ka_skin.dart';
import '../ka_theme.dart';
import '../ka_tokens.dart';
import 'base_skin.dart';

/// Lamplit's faces. Most come from the soft baseline ([KaBaseSkin]),
/// which Lamplit's tokens shape (capsule controls, cushions and wells,
/// soft dividers, Fraunces SOFT). Its signature is the tab bar: the
/// ribbon dock.
class LamplitSkin extends KaBaseSkin {
  const LamplitSkin();

  /// How far the ribbon stands out of the dock.
  static const double ribbonRise = 15;

  static const double _dockHeight = 64;

  double _dockH(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _dockHeight + (scale - 1) * 18;
  }

  @override
  double navBarExtent(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return math.max(
      0,
      dockLift(context) + _dockH(context) + ribbonRise + KaSpace.xs - inset,
    );
  }

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) {
    final pad = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        KaSpace.l + pad.left,
        0,
        KaSpace.l + pad.right,
        dockLift(context),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: RibbonDock(spec: s, height: _dockH(context)),
        ),
      ),
    );
  }
}

/// The ribbon dock: the tab bar as a floating, softly lit capsule — a
/// closed book seen from its head — with a red ribbon bookmark standing
/// out of its top edge over the place you are. Change tabs and the ribbon
/// tucks into the pages, travels and rises again over the new one,
/// swaying a little as it goes. Under reduce motion it simply moves.
class RibbonDock extends StatefulWidget {
  const RibbonDock({super.key, required this.spec, required this.height});

  final KaNavBarSpec spec;
  final double height;

  @override
  State<RibbonDock> createState() => _RibbonDockState();
}

class _RibbonDockState extends State<RibbonDock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _travel = AnimationController(
    vsync: this,
    value: 1,
  );
  late double _from = widget.spec.selectedIndex.toDouble();
  late double _to = _from;

  @override
  void didUpdateWidget(RibbonDock old) {
    super.didUpdateWidget(old);
    final next = widget.spec.selectedIndex.toDouble();
    if (next == _to) return;
    // Start from wherever the ribbon is now (a quick second tap mid-way).
    _from = _position;
    _to = next;
    final d = KaMotion.duration(context, KaMotion.page);
    if (d == Duration.zero) {
      _travel.value = 1;
    } else {
      _travel
        ..duration = d
        ..forward(from: 0);
    }
  }

  double get _t => KaMotion.emphasized.transform(_travel.value);

  double get _position => _from + (_to - _from) * _t;

  @override
  void dispose() {
    _travel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final s = widget.spec;
    final h = widget.height;
    const rise = LamplitSkin.ribbonRise;
    const ribbonW = 13.0;
    final dock = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(h / 2),
        boxShadow: [...KaShadows.float(ka), ...KaShadows.soft(ka)],
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(ka.surfaceRaised, Colors.white, ka.isDark ? 0.05 : 0.5)!,
            ka.surfaceRaised,
          ],
        ),
      ),
      child: CustomPaint(
        // The edge of the pages catching the lamp along the top.
        foregroundPainter: _RimPainter(dark: ka.isDark, radius: h / 2),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.xs),
          child: Row(
            children: [
              for (final (i, item) in s.items.indexed)
                Expanded(
                  child: s.tab(
                    i,
                    _DockTab(
                      item: item,
                      selected: i == s.selectedIndex,
                      textScale: s.textScale,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      height: h + rise,
      child: LayoutBuilder(
        builder: (context, c) {
          final inner = c.maxWidth - KaSpace.xs * 2;
          final slot = inner / s.items.length;
          return AnimatedBuilder(
            animation: _travel,
            builder: (context, child) {
              final t = _t;
              final moving = _travel.isAnimating;
              // Tucked into the pages while it travels, standing out again
              // over the new place.
              final dip = moving ? math.sin(math.pi * t) : 0.0;
              final up = rise * (1 - 0.7 * dip);
              final dir = (_to - _from).sign;
              final sway = moving ? dir * -0.16 * math.sin(math.pi * t) : 0.0;
              final x = KaSpace.xs + slot * (_position + 0.5) - ribbonW / 2;
              final rtl = Directionality.of(context) == TextDirection.rtl;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: rtl ? null : x,
                    right: rtl ? x : null,
                    top: rise - up,
                    width: ribbonW,
                    height: up + h * 0.5,
                    child: Transform.rotate(
                      angle: sway,
                      alignment: Alignment.bottomCenter,
                      child: ExcludeSemantics(
                        child: CustomPaint(
                          painter: _RibbonPainter(color: ka.accent),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: rise,
                    height: h,
                    child: child!,
                  ),
                ],
              );
            },
            child: dock,
          );
        },
      ),
    );
  }
}

/// A tab in the dock: the glyph over its name, in ink when chosen (the
/// glyph filled) and muted otherwise.
class _DockTab extends StatelessWidget {
  const _DockTab({
    required this.item,
    required this.selected,
    required this.textScale,
  });

  final KaNavItem item;
  final bool selected;
  final TextScaler textScale;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = selected ? ka.ink : ka.inkMuted;
    return Padding(
      padding: const EdgeInsets.only(top: KaSpace.xs + 2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedSwitcher(
            duration: KaMotion.duration(context, KaMotion.quick),
            child: Icon(
              selected ? item.activeIcon : item.icon,
              key: ValueKey(selected),
              size: 23,
              color: color,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: KaMotion.duration(context, KaMotion.quick),
              style: ka.ui(
                size: 11.5,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
              child: Text(item.label, maxLines: 1, textScaler: textScale),
            ),
          ),
        ],
      ),
    );
  }
}

/// The ribbon: a strip of red grosgrain with a swallowtail cut at its
/// free end, a lighter stripe down its middle where the fabric catches
/// the light.
class _RibbonPainter extends CustomPainter {
  _RibbonPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final notch = w * 0.42;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(w / 2, notch)
      ..lineTo(w, 0)
      ..lineTo(w, size.height)
      ..lineTo(0, size.height)
      ..close();
    final hsl = HSLColor.fromColor(color);
    final deep = hsl.withLightness((hsl.lightness - 0.1).clamp(0, 1)).toColor();
    final lit = hsl.withLightness((hsl.lightness + 0.08).clamp(0, 1)).toColor();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          colors: [deep, lit, color, deep],
          stops: const [0, 0.38, 0.62, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter old) => old.color != color;
}

/// A fine highlight along the dock's top edge, fading toward its ends.
class _RimPainter extends CustomPainter {
  _RimPainter({required this.dark, required this.radius});

  final bool dark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      Radius.circular(radius),
    );
    final top = Colors.white.withValues(alpha: dark ? 0.12 : 0.9);
    final rest = (dark ? Colors.white : Colors.black).withValues(
      alpha: dark ? 0.04 : 0.05,
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, rest, rest],
          stops: const [0, 0.4, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) =>
      old.dark != dark || old.radius != radius;
}
