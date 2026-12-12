import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ka_skin.dart';
import '../../ka_theme.dart';
import '../../ka_tokens.dart';
import 'paper.dart';

/// The Cut Paper tab bar: a pocket of index cards.
///
/// Three layers of paper at the bottom of the screen: a back board with a
/// hand-cut top edge, one card per destination standing in front of it
/// (each its own stock, set a little askew), and a pocket of darker kraft
/// across the bottom that holds them. The chosen card is pulled up out of
/// the pocket, straightened, and its corner dog-eared in red: the reader's
/// own way of marking a place. Changing tabs, the old card drops back into
/// the pocket first and the new one rises after it.
class PaperTabStrip extends StatelessWidget {
  const PaperTabStrip({super.key, required this.spec, required this.height});

  final KaNavBarSpec spec;

  /// The strip's height above the system inset.
  final double height;

  /// How far below the strip's top the back board starts.
  static const double boardTop = 14;

  /// Where a resting card's top sits.
  static const double restTop = 22;

  /// How far the chosen card is pulled up.
  static const double lift = 10;

  /// The pocket's height above the system inset.
  static const double pocket = 15;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = PaperStocks(ka);
    final pad = MediaQuery.paddingOf(context);
    final pocketColor = ka.isDark
        ? Color.lerp(ka.canvas, Colors.black, 0.38)!
        : Color.lerp(ka.canvas, ka.ink, 0.12)!;
    final stocks = [paper.blush, paper.slate, paper.card];
    return SizedBox(
      height: height + pad.bottom,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: boardTop,
            bottom: 0,
            child: CustomPaint(
              painter: HandCutPainter(
                color: paper.board,
                edge: paper.edgeOf(paper.board),
                seed: 11,
                depth: 3.5,
                stroke: 90,
              ),
            ),
          ),
          Positioned(
            left: KaSpace.m + pad.left,
            right: KaSpace.m + pad.right,
            top: 0,
            bottom: 0,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Row(
                  children: [
                    for (final (i, item) in spec.items.indexed)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: spec.tab(
                            i,
                            _PaperTab(
                              item: item,
                              index: i,
                              selected: i == spec.selectedIndex,
                              stock: stocks[i % stocks.length],
                              under: paper.board,
                              textScale: spec.textScale,
                              visible: height - pocket - restTop,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: pocket + pad.bottom,
            child: IgnorePointer(
              child: CustomPaint(
                painter: HandCutPainter(
                  color: pocketColor,
                  edge: paper.edgeOf(pocketColor),
                  seed: 29,
                  depth: 2.5,
                  stroke: 110,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One index card in the pocket.
class _PaperTab extends StatefulWidget {
  const _PaperTab({
    required this.item,
    required this.index,
    required this.selected,
    required this.stock,
    required this.under,
    required this.textScale,
    required this.visible,
  });

  final KaNavItem item;
  final int index;
  final bool selected;
  final Color stock;
  final Color under;
  final TextScaler textScale;

  /// How much of a resting card shows above the pocket.
  final double visible;

  @override
  State<_PaperTab> createState() => _PaperTabState();
}

class _PaperTabState extends State<_PaperTab>
    with SingleTickerProviderStateMixin {
  // Unbounded, so the glide's small overshoot shows: the card comes up a
  // touch too far and settles.
  late final AnimationController _up = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );

  /// The lean of each card at rest, by position: never twice the same.
  static const _tilts = [-0.03, 0.024, -0.018, 0.028, -0.022];

  @override
  void didUpdateWidget(_PaperTab old) {
    super.didUpdateWidget(old);
    if (old.selected == widget.selected) return;
    final d = KaMotion.duration(context, KaMotion.slow);
    final target = widget.selected ? 1.0 : 0.0;
    if (d == Duration.zero) {
      _up.value = target;
      return;
    }
    final glide = KaTheme.of(context).tokens.motion.glide;
    // Two staggered moves: the old card drops first, the new one follows.
    _up.animateTo(
      target,
      duration: d + const Duration(milliseconds: 60),
      curve: widget.selected
          ? Interval(0.3, 1, curve: glide)
          : const Interval(0, 0.62, curve: Curves.easeInCubic),
    );
  }

  @override
  void dispose() {
    _up.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = PaperStocks(ka);
    final item = widget.item;
    final tilt = _tilts[widget.index % _tilts.length];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final face = AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.quick),
      child: Row(
        key: ValueKey(widget.selected),
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            widget.selected ? item.activeIcon : item.icon,
            size: 20,
            color: widget.selected ? ka.ink : ka.inkMuted,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                item.label,
                maxLines: 1,
                textScaler: widget.textScale,
                style: ka
                    .ui(
                      size: 13,
                      weight: widget.selected
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: widget.selected ? ka.ink : ka.inkMuted,
                    )
                    .copyWith(letterSpacing: 0.1),
              ),
            ),
          ),
        ],
      ),
    );
    return AnimatedBuilder(
      animation: _up,
      child: face,
      builder: (context, face) {
        final t = _up.value;
        final top = PaperTabStrip.restTop - PaperTabStrip.lift * t;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: top,
              // Down into the pocket, which hides the foot.
              bottom: 0,
              child: Transform.rotate(
                angle: tilt * (1 - t.clamp(0.0, 1.0)),
                alignment: Alignment.bottomCenter,
                child: CustomPaint(
                  painter: _CardPainter(
                    stock: widget.stock,
                    shadow: paper.shadowOn(widget.under),
                    fold: ka.accentFill,
                    foldBack: paper.shadowOfFill(ka.accentFill),
                    t: t,
                    rtl: rtl,
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      height: widget.visible,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          KaSpace.s,
                          KaSpace.xxs,
                          KaSpace.s,
                          0,
                        ),
                        child: face,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// An index card: round top corners, a hard shadow at its side, and —
/// while chosen — its top corner dog-eared in red ([t] 0 … 1).
class _CardPainter extends CustomPainter {
  _CardPainter({
    required this.stock,
    required this.shadow,
    required this.fold,
    required this.foldBack,
    required this.t,
    required this.rtl,
  });

  final Color stock;
  final Color shadow;
  final Color fold;
  final Color foldBack;
  final double t;
  final bool rtl;

  static const double _r = 6;
  static const double _ear = 15;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final s = t.clamp(0.0, 1.2);
    final k = _ear * s.clamp(0.0, 1.0);
    final w = size.width;
    if (rtl) {
      // The ear folds at the leading corner, mirrored.
      canvas
        ..save()
        ..translate(w, 0)
        ..scale(-1, 1);
    }
    Path card(Offset o) {
      final p = Path()..moveTo(o.dx, o.dy + size.height);
      p.lineTo(o.dx, o.dy + _r);
      p.arcToPoint(Offset(o.dx + _r, o.dy), radius: const Radius.circular(_r));
      if (k > 0.5) {
        p.lineTo(o.dx + w - k, o.dy);
        p.lineTo(o.dx + w, o.dy + k);
      } else {
        p.lineTo(o.dx + w - _r, o.dy);
        p.arcToPoint(
          Offset(o.dx + w, o.dy + _r),
          radius: const Radius.circular(_r),
        );
      }
      p
        ..lineTo(o.dx + w, o.dy + size.height)
        ..close();
      return p;
    }

    final off = 1.5 + 1.5 * s;
    canvas.drawPath(card(Offset(off, off * 0.6)), Paint()..color = shadow);
    canvas.drawPath(card(Offset.zero), Paint()..color = stock);
    if (k > 0.5) {
      // The folded flap: the red back of the paper, with a sliver of
      // shadow where it lies on the card.
      final flap = Path()
        ..moveTo(w - k, 0)
        ..lineTo(w - k, k)
        ..lineTo(w, k)
        ..close();
      canvas.drawPath(
        flap.shift(const Offset(-1.2, 1.2)),
        Paint()..color = foldBack.withValues(alpha: 0.55),
      );
      canvas.drawPath(flap, Paint()..color = fold);
    }
    if (rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_CardPainter old) =>
      old.stock != stock ||
      old.shadow != shadow ||
      old.fold != fold ||
      old.foldBack != foldBack ||
      old.t != t ||
      old.rtl != rtl;
}

/// The strip's height at the current text size (labels clamp at 160%).
double paperTabStripHeight(BuildContext context) {
  final scale = MediaQuery.textScalerOf(
    context,
  ).clamp(maxScaleFactor: 1.6).scale(1);
  return 72 + math.max(0, scale - 1) * 20;
}
