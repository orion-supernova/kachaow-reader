import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/ka_ink.dart';
import '../../ui/ka_paper.dart';
import '../app_icons.dart';
import '../ka_skin.dart';
import '../ka_style.dart';
import '../ka_theme.dart';
import '../ka_tokens.dart';
import 'base_skin.dart';
import 'cut_paper/paper.dart';
import 'cut_paper/tab_strip.dart';

/// Cut Paper's faces: everything is a sheet of coloured stock, cut with
/// scissors and laid on another. See `docs/app-styles.md` § Cut Paper.
///
/// The vocabulary, used everywhere:
///  * a **card** is stock with small round corners and a hard shadow at
///    (0, 3), unblurred, a shade darker than what it lies on;
///  * a **ticket** is a card with one corner cut off (the main button, the
///    resume spread, dialogs);
///  * a **stack** is a card on two more set slightly askew (groups, the
///    hero, dialogs), so the colour of the box of paper peeks out;
///  * a **tag** is a little slip of stock carrying a label in tracked
///    capitals, set at a slight angle;
///  * a **recess** is a slot cut into the paper (tracks, search), its top
///    edge in shade;
///  * a **hand-cut edge** is a few long, slightly crooked scissor strokes
///    (sheets, the page's masthead paper, the reader's bands).
class CutPaperSkin extends KaBaseSkin {
  const CutPaperSkin();

  static PaperStocks _paper(KaTheme ka) => PaperStocks(ka);

  // ---- Helpers ----------------------------------------------------------------

  @override
  Color cardColor(BuildContext context, KaTheme ka) {
    final paper = _paper(ka);
    return KaLayerScope.of(context) == KaLayer.raised
        ? paper.slate
        : paper.card;
  }

  @override
  Color wellColor(KaTheme ka) => _paper(ka).recess;

  @override
  List<BoxShadow>? cardShadow(BuildContext context, KaTheme ka) {
    final paper = _paper(ka);
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    return PaperStocks.hard(
      paper.shadowOn(raised ? ka.surfaceRaised : ka.canvas),
      Offset(0, raised ? 2 : 3),
    );
  }

  /// A little slip of stock carrying [text] in the label voice, set at a
  /// slight [angle].
  Widget paperTag(
    BuildContext context,
    String text, {
    Color? background,
    Color? foreground,
    Color? shadow,
    double angle = -0.026,
    double size = 11.5,
    Widget? lead,
  }) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final bg = background ?? paper.slate;
    return Transform.rotate(
      angle: angle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 3.5, 8, 3),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(2.5),
          boxShadow: PaperStocks.hard(
            shadow ?? paper.shadowOn(ka.canvas),
            const Offset(1.5, 1.5),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (lead != null) ...[lead, const SizedBox(width: 5)],
            Flexible(
              child: Text(
                context.labelCase(text),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.label(size: size, color: foreground ?? ka.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Two sheets set askew under a card: the stack's colour peeking out.
  Widget _underSheets(
    KaTheme ka, {
    required Color a,
    required Color b,
    double turn = 0.012,
    double radius = 6,
  }) {
    final paper = _paper(ka);
    Widget sheet(Color c, double angle, Offset o) => Positioned.fill(
      child: Transform.translate(
        offset: o,
        child: Transform.rotate(
          angle: angle,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(radius),
              boxShadow: PaperStocks.hard(
                paper.shadowOn(ka.canvas),
                const Offset(0, 2),
              ),
            ),
          ),
        ),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        sheet(b, turn, const Offset(2, 6)),
        sheet(a, -turn * 0.9, const Offset(-2, 3)),
      ],
    );
  }

  // ---- Navigation -------------------------------------------------------------

  @override
  double navBarExtent(BuildContext context) => paperTabStripHeight(context);

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) =>
      PaperTabStrip(spec: s, height: paperTabStripHeight(context));

  // ---- Page -----------------------------------------------------------------------

  @override
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final top = MediaQuery.paddingOf(context).top;
    const reach = 200.0;
    final front = Color.lerp(ka.canvas, s.ambient, ka.isDark ? 0.16 : 0.12)!;
    final back = paper.slate;
    return Stack(
      children: [
        const Positioned.fill(child: KaPaper()),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: top + reach + 20,
          child: IgnorePointer(
            child: ValueListenableBuilder<double>(
              valueListenable: s.scroll,
              builder: (context, o, child) {
                final d = o.clamp(0.0, reach);
                return Opacity(
                  opacity: 1 - d / reach,
                  child: Transform.translate(
                    offset: Offset(0, -d * 0.5),
                    child: child,
                  ),
                );
              },
              child: CustomPaint(
                painter: _MastheadPainter(
                  front: front,
                  frontEdge: paper.shadowOn(ka.canvas),
                  back: back,
                  backEdge: paper.edgeOf(back),
                  top: top,
                  reach: reach,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    return CustomPaint(
      painter: HandCutPainter(
        color: ka.canvas,
        edge: paper.shadowOn(ka.canvas),
        seed: 5,
        top: false,
        depth: 3,
        edgeWidth: 2.5,
        stroke: 100,
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget sectionHeader(BuildContext context, KaSectionHeaderSpec s) {
    final ka = KaTheme.of(context);
    final action = s.action;
    final hasTail =
        s.detail != null || (action != null && s.actionLabel != null);
    return LayoutBuilder(
      builder: (context, c) => Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: KaHeading(
              s.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka
                  .display(size: 22, weight: FontWeight.w600)
                  .copyWith(height: 1.15, letterSpacing: -0.2),
            ),
          ),
          if (hasTail)
            // The detail and the action take what they need, up to half
            // the row, and shrink (never clip) at large text.
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * 0.5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.detail != null) ...[
                    const SizedBox(width: KaSpace.s),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          s.detail!,
                          maxLines: 1,
                          style: ka.tabular(
                            ka.ui(
                              size: 14,
                              weight: FontWeight.w600,
                              color: ka.inkMuted,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (action != null && s.actionLabel != null) ...[
                    const SizedBox(width: KaSpace.s),
                    Flexible(
                      child: action(
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: KaSpace.s,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: paperTag(
                              context,
                              s.actionLabel!,
                              angle: 0.03,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ---- Structure -----------------------------------------------------------------

  @override
  Widget group(BuildContext context, KaGroupSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    final body = DecoratedBox(
      decoration: BoxDecoration(
        color: cardColor(context, ka),
        borderRadius: BorderRadius.circular(ka.tokens.shape.card),
        boxShadow: raised ? cardShadow(context, ka) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KaSpace.l,
          vertical: KaSpace.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: s.children,
        ),
      ),
    );
    return Padding(
      padding: s.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xxs,
                0,
                KaSpace.xs,
                KaSpace.m,
              ),
              child: Semantics(
                header: true,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: paperTag(context, s.header!),
                ),
              ),
            ),
          if (s.children.isNotEmpty)
            raised
                ? body
                : Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: _underSheets(ka, a: paper.slate, b: paper.blush),
                      ),
                      body,
                    ],
                  ),
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                KaSpace.xs,
                raised ? KaSpace.s : KaSpace.m,
                KaSpace.xs,
                0,
              ),
              child: Text(
                s.footer!,
                style: ka
                    .ui(size: 13, color: ka.inkMuted)
                    .copyWith(height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final stock = Color.lerp(paper.card, s.color, ka.isDark ? 0.3 : 0.2)!;
    return Transform.rotate(
      angle: -0.05,
      child: Container(
        width: s.size,
        height: s.size,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: stock,
          shape: CutCornerBorder(radius: 3, cut: s.size * 0.24),
          shadows: PaperStocks.hard(
            Color.lerp(stock, s.color, 0.55)!,
            const Offset(1.5, 1.5),
          ),
        ),
        child: Transform.rotate(
          angle: 0.05,
          child: s.mark != null
              ? s.mark!(s.color, s.size * 0.66)
              : Icon(s.icon, size: s.size * 0.56, color: s.color),
        ),
      ),
    );
  }

  @override
  Widget panel(BuildContext context, KaPanelSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final choice = s.selected != null;
    final chosen = s.selected ?? false;
    final accent = s.accent ?? ka.accent;
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    final under = raised ? ka.surfaceRaised : ka.canvas;
    final head = s.eyebrow == null && s.mark == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.l),
            child: Row(
              children: [
                if (choice) ...[
                  _PaperCheck(on: chosen, color: accent),
                  const SizedBox(width: KaSpace.s + 2),
                ],
                if (s.eyebrow != null)
                  Flexible(
                    child: paperTag(
                      context,
                      s.eyebrow!,
                      background: chosen
                          ? Color.lerp(paper.card, accent, 0.2)
                          : paper.slate,
                      foreground: chosen || !choice ? ka.ink : ka.inkMuted,
                      angle: -0.02,
                    ),
                  ),
                const Spacer(),
                ?s.mark,
              ],
            ),
          );
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      transform: Matrix4.translationValues(0, chosen ? -2 : 0, 0),
      decoration: BoxDecoration(
        color: cardColor(context, ka),
        borderRadius: BorderRadius.circular(ka.tokens.shape.card),
        boxShadow: chosen
            ? PaperStocks.hard(ka.accentFill, const Offset(0, 5))
            : PaperStocks.hard(
                paper.shadowOn(under),
                Offset(0, raised ? 2 : 3),
              ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: KaSpace.l + 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?head,
          Padding(padding: s.padding, child: s.child),
        ],
      ),
    );
  }

  @override
  Widget heroPanel(BuildContext context, KaHeroPanelSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final tone = s.tone ?? ka.accent;
    final face = Color.lerp(paper.card, tone, ka.isDark ? 0.07 : 0.035)!;
    final backing = paper.toned(tone, amount: 0.5);
    const shape = CutCornerBorder(radius: 6, cut: 26);
    return PaperSettle(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The stack under the spread: a sheet in the book's own colour,
          // and one of the accent's, both a little askew.
          Positioned.fill(
            child: Transform.translate(
              offset: const Offset(4, 7),
              child: Transform.rotate(
                angle: 0.016,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: paper.blush,
                    shape: shape,
                    shadows: PaperStocks.hard(paper.shadowOn(ka.canvas)),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Transform.translate(
              offset: const Offset(-3, 3),
              child: Transform.rotate(
                angle: -0.022,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: backing,
                    shape: shape,
                    shadows: PaperStocks.hard(paper.edgeOf(backing)),
                  ),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: face,
              shape: shape,
              shadows: PaperStocks.hard(paper.edgeOf(backing)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xl,
                KaSpace.xl,
                KaSpace.xl,
                KaSpace.xl + 2,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (s.eyebrow != null) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: paperTag(
                        context,
                        s.eyebrow!,
                        background: ka.accentFill,
                        foreground: Colors.white,
                        shadow: paper.shadowOfFill(ka.accentFill),
                        angle: -0.035,
                        size: 12,
                      ),
                    ),
                    const SizedBox(height: KaSpace.l + 2),
                  ],
                  s.child,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget figureRow(BuildContext context, KaFigureRowSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    final stocks = raised
        ? [paper.slate, paper.blush, paper.slate]
        : [paper.blush, paper.slate, paper.card];
    final under = raised ? ka.surfaceRaised : ka.canvas;
    const tilts = [-0.012, 0.01, -0.008, 0.012];
    return Padding(
      padding: s.padding,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, f) in s.figures.indexed) ...[
              if (i > 0) const SizedBox(width: KaSpace.s + 2),
              Expanded(
                child: Transform.rotate(
                  angle: tilts[i % tilts.length],
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: stocks[i % stocks.length],
                      borderRadius: BorderRadius.circular(ka.tokens.shape.card),
                      boxShadow: PaperStocks.hard(
                        paper.shadowOn(under),
                        Offset(0, raised ? 2 : 3),
                      ),
                    ),
                    child: Transform.rotate(
                      angle: -tilts[i % tilts.length],
                      child: Padding(
                        padding: const EdgeInsets.all(KaSpace.l - 2),
                        child: f,
                      ),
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

  @override
  Widget band(BuildContext context, KaBandSpec s) {
    final ka = KaTheme.of(context);
    // A see-through band colour is laid over the page's own stock, so the
    // band is always solid paper.
    final base = Color.alphaBlend(s.color ?? ka.canvas, ka.canvas);
    final dark = base.computeLuminance() < 0.2;
    // A darker stock than the page it frames, its page-facing edge cut by
    // hand. Static: the reader never animates.
    final stock = dark
        ? Color.lerp(base, Colors.white, 0.045)!
        : Color.lerp(base, Colors.black, 0.045)!;
    final edge = dark
        ? Color.lerp(base, Colors.black, 0.55)!
        : Color.lerp(base, Colors.black, 0.16)!;
    // [KaBandSpec.edge] is the edge that faces the page.
    final pageBelow = s.edge == KaBandEdge.bottom;
    return CustomPaint(
      painter: _BandPainter(stock: stock, edge: edge, pageBelow: pageBelow),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  // ---- Controls ---------------------------------------------------------------------

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) =>
      style == KaButtonStyle.plain
      ? (scale: 0.97, opacity: 0.6)
      // Block buttons drop onto their shadow instead (see [button]).
      : (scale: 1, opacity: 1);

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final h = s.large ? 54.0 : 48.0;
    final Color fg = switch (s.style) {
      KaButtonStyle.primary => Colors.white,
      KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal ||
      KaButtonStyle.plain => s.destructive ? ka.accent : ka.ink,
    };
    final plain = s.style == KaButtonStyle.plain;
    final content = Row(
      mainAxisSize: s.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (s.leading != null) ...[
          s.leading!(fg, s.large ? 20 : 18),
          const SizedBox(width: KaSpace.s),
        ],
        Flexible(
          child: Text(
            s.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka
                .ui(
                  size: s.large ? 16.5 : 15.5,
                  weight: FontWeight.w700,
                  color: fg,
                )
                .copyWith(letterSpacing: 0.15, decoration: TextDecoration.none),
          ),
        ),
      ],
    );
    if (plain) {
      return Container(
        constraints: const BoxConstraints(minHeight: KaSpace.huge + KaSpace.xs),
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
        child: content,
      );
    }
    final (Color fill, Color shadow, ShapeBorder shape) = switch (s.style) {
      KaButtonStyle.primary => (
        ka.accentFill,
        paper.shadowOfFill(ka.accentFill),
        CutCornerBorder(radius: 6, cut: s.large ? 13 : 11),
      ),
      KaButtonStyle.ink => (
        ka.ink,
        ka.isDark
            ? paper.shadowOfFill(ka.ink)
            : Color.lerp(ka.ink, ka.canvas, 0.45)!,
        CutCornerBorder(radius: 6, cut: s.large ? 13 : 11),
      ),
      _ => (
        s.destructive ? paper.blush : paper.slate,
        paper.shadowOn(ka.canvas),
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    };
    return _DropTicket(
      enabled: s.enabled,
      depth: s.style == KaButtonStyle.tonal ? 2 : 3,
      builder: (down, depth) => Container(
        height: h,
        padding: EdgeInsets.symmetric(
          horizontal: s.large ? KaSpace.xxl + 4 : KaSpace.xl + 2,
        ),
        decoration: ShapeDecoration(
          color: fill,
          shape: shape,
          shadows: s.enabled && !down
              ? PaperStocks.hard(shadow, Offset(0, depth))
              : null,
        ),
        child: content,
      ),
    );
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final fg = s.selected ? ka.accent : (s.color ?? ka.ink);
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    final Color? disc =
        s.background ??
        (s.selected
            ? ka.accentSoft
            : s.filled
            ? paper.card
            : null);
    return Container(
      width: s.size,
      height: s.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: disc,
        borderRadius: BorderRadius.circular(math.min(9, s.size * 0.28)),
        boxShadow: s.filled && s.background == null && !s.selected
            ? PaperStocks.hard(paper.shadowOn(ka.canvas), const Offset(0, 2))
            : null,
      ),
      child: s.glyph(shown, s.iconSize),
    );
  }

  @override
  Widget closeButton(BuildContext context, KaCloseButtonSpec s) {
    final ka = KaTheme.of(context);
    final ink = s.color ?? ka.ink;
    final fill = ink.withValues(alpha: ka.isDark ? 0.12 : 0.08);
    if (s.word != null) {
      return Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              s.word!,
              maxLines: 1,
              style: ka.ui(size: 14, weight: FontWeight.w700, color: ink),
            ),
            const SizedBox(width: KaSpace.s),
            s.mark(ink, s.size * 0.8),
          ],
        ),
      );
    }
    final d = math.max(30.0, s.size * 2.1);
    return Container(
      width: d,
      height: d,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
      ),
      child: s.mark(ink, s.size * 0.8),
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final n = s.labels.length;
    final h = s.height + 6;
    const inset = 4.0;
    final full = math.max(h, s.target);
    return SizedBox(
      height: full,
      child: LayoutBuilder(
        builder: (context, c) {
          final segW = c.maxWidth / n;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: (full - h) / 2,
                height: h,
                child: _Recess(
                  radius: 6,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedPositioned(
                        duration: KaMotion.duration(context, KaMotion.slow),
                        curve: ka.tokens.motion.glide,
                        left: segW * s.index + inset,
                        top: inset - 1,
                        bottom: inset + 1,
                        width: segW - inset * 2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: paper.card,
                            borderRadius: BorderRadius.circular(4),
                            boxShadow: PaperStocks.hard(
                              paper.recessEdge,
                              const Offset(0, 2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: Row(
                  children: [
                    for (final (i, label) in s.labels.indexed)
                      Expanded(
                        child: s.segment(
                          i,
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: KaSpace.s,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: AnimatedDefaultTextStyle(
                                  duration: KaMotion.duration(
                                    context,
                                    KaMotion.quick,
                                  ),
                                  style: ka.ui(
                                    size: 14,
                                    weight: i == s.index
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: i == s.index ? ka.ink : ka.inkMuted,
                                  ),
                                  child: Text(label, maxLines: 1),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget switchFace(BuildContext context, KaSwitchSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    const w = 50.0, h = 30.0, pad = 3.0;
    const knob = h - pad * 2 - 1;
    final t = s.t.clamp(0.0, 1.0);
    final knobW = knob + (s.held ? 5 : 0);
    final x = pad + (w - pad * 2 - knobW) * s.t;
    final track = Color.lerp(paper.recess, ka.accentFill, t)!;
    final edge = Color.lerp(
      paper.recessEdge,
      paper.shadowOfFill(ka.accentFill),
      t,
    )!;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: track,
                borderRadius: BorderRadius.circular(6),
                // The slot's top edge in shade.
                border: Border(top: BorderSide(color: edge, width: 2)),
              ),
            ),
          ),
          Positioned(
            left: x,
            top: pad,
            width: knobW,
            height: knob,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: ka.isDark ? paper.card : Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: PaperStocks.hard(edge, const Offset(0, 2)),
              ),
              child: Center(
                child: Opacity(
                  opacity: t,
                  child: KaPivotDot(size: 6 * t + 0.01),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget choiceWords(BuildContext context, KaChoiceWordsSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    return Wrap(
      spacing: KaSpace.s,
      runSpacing: KaSpace.xxs,
      children: [
        for (final (i, label) in s.labels.indexed)
          s.option(
            i,
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.target),
              child: Center(
                widthFactor: 1,
                child: AnimatedContainer(
                  duration: KaMotion.duration(context, KaMotion.quick),
                  transform: Matrix4.translationValues(
                    0,
                    i == s.index ? -2 : 0,
                    0,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: KaSpace.m + 2,
                    vertical: KaSpace.s,
                  ),
                  decoration: BoxDecoration(
                    color: i == s.index ? ka.accentFill : paper.slate,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: PaperStocks.hard(
                      i == s.index
                          ? paper.shadowOfFill(ka.accentFill)
                          : paper.shadowOn(ka.canvas),
                      Offset(0, i == s.index ? 3 : 1.5),
                    ),
                  ),
                  child: Text(
                    label,
                    style: ka.ui(
                      size: 14,
                      weight: i == s.index ? FontWeight.w700 : FontWeight.w600,
                      color: i == s.index ? Colors.white : ka.ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget choiceFrame(BuildContext context, KaChoiceFrameSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    const r = BorderRadius.all(Radius.circular(5));
    final frame = AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      transform: Matrix4.translationValues(0, s.selected ? -3 : 0, 0),
      decoration: BoxDecoration(
        color: paper.card,
        borderRadius: r,
        border: Border.all(
          color: s.selected ? ka.accentFill : Colors.transparent,
          width: 2,
        ),
        boxShadow: PaperStocks.hard(
          s.selected ? ka.accentFill : paper.shadowOn(ka.canvas),
          Offset(0, s.selected ? 5 : 2.5),
        ),
      ),
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(3.5)),
        child: Padding(padding: s.padding, child: s.child),
      ),
    );
    final framed = s.badge == null
        ? frame
        : Stack(
            fit: StackFit.passthrough,
            children: [
              frame,
              Positioned(top: KaSpace.s, right: KaSpace.s, child: s.badge!),
            ],
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        framed,
        if (s.label != null) ...[
          const SizedBox(height: KaSpace.s),
          Text(
            s.label!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: ka.ui(
              size: 12.5,
              weight: s.selected ? FontWeight.w800 : FontWeight.w500,
              color: s.selected ? ka.ink : ka.inkMuted,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget tag(BuildContext context, KaTagSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final (Color bg, Color fg, Color? shadow) = switch (s.tone) {
      KaTagTone.accent => (
        ka.accentFill,
        Colors.white,
        paper.shadowOfFill(ka.accentFill),
      ),
      KaTagTone.neutral => (paper.slate, ka.ink, null),
      KaTagTone.onArt => (
        ka.accentFill,
        Colors.white,
        paper.shadowOfFill(ka.accentFill),
      ),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.6),
        Colors.white,
        null,
      ),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 3, 6.5, 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ka.tokens.shape.chip),
        boxShadow: shadow == null
            ? null
            : PaperStocks.hard(shadow, const Offset(1, 1.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.icon != null) ...[
            Icon(s.icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              context.labelCase(s.label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.label(size: 11.5, color: fg),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final size = s.large ? 19.0 : 17.0;
    final row = Padding(
      padding: const EdgeInsetsDirectional.only(start: KaSpace.l - 2),
      child: Row(
        children: [
          Icon(
            context.icons.search,
            size: s.large ? 21 : 19,
            color: s.active ? ka.ink : ka.inkMuted,
          ),
          const SizedBox(width: KaSpace.s + 2),
          Expanded(
            child: s.input(
              ka.ui(size: size),
              ka.ui(size: size, color: ka.inkMuted),
            ),
          ),
          s.trailing,
        ],
      ),
    );
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      constraints: BoxConstraints(minHeight: s.minHeight),
      decoration: BoxDecoration(
        color: s.active ? paper.card : paper.recess,
        borderRadius: BorderRadius.circular(6),
        border: Border(
          top: BorderSide(
            color: s.active ? paper.card : paper.recessEdge,
            width: 2.5,
          ),
        ),
        boxShadow: s.active
            ? PaperStocks.hard(paper.shadowOn(ka.canvas))
            : null,
      ),
      child: row,
    );
  }

  @override
  InputDecoration fieldDecoration(KaTheme ka, KaFieldSpec s) {
    final base = super.fieldDecoration(ka, s);
    final r = BorderRadius.circular(6);
    OutlineInputBorder edge(Color c, double w) => OutlineInputBorder(
      borderRadius: r,
      borderSide: w == 0 ? BorderSide.none : BorderSide(color: c, width: w),
    );
    return base.copyWith(
      fillColor: _paper(ka).recess,
      hintStyle: ka.ui(size: 16, color: ka.inkMuted),
      focusedBorder: edge(ka.accentFill, 2),
      errorBorder: edge(ka.accent, 1.5),
      focusedErrorBorder: edge(ka.accent, 2),
    );
  }

  // ---- Overlays ---------------------------------------------------------------------

  /// How much of the coloured sheet behind shows above a sheet's cut.
  static const double sheetPeek = 9;

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final stock = s.color ?? ka.surfaceRaised;
    final body = KaPaper(
      color: stock,
      vignette: false,
      child: KaLayerScope(layer: KaLayer.raised, child: s.child),
    );
    if (s.floating) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          boxShadow: PaperStocks.hard(
            Colors.black.withValues(alpha: ka.isDark ? 0.6 : 0.28),
            const Offset(0, 5),
          ),
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(6), child: body),
      );
    }
    final back = Color.lerp(stock, ka.accent, ka.isDark ? 0.4 : 0.42)!;
    return Stack(
      children: [
        // The coloured sheet behind, its own cut showing above.
        Positioned.fill(
          child: CustomPaint(
            painter: HandCutPainter(
              color: back,
              edge: paper.edgeOf(back),
              seed: 41,
              depth: 4,
              stroke: 60,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: sheetPeek),
          child: CustomPaint(
            painter: HandCutPainter(
              color: paper.edgeOf(back),
              edge: paper.edgeOf(back),
              seed: 7,
              depth: 3.5,
              stroke: 85,
            ),
            child: ClipPath(
              clipper: const HandCutClipper(seed: 7, depth: 3.5, stroke: 85),
              child: body,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget grabber(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: KaSpace.s + 2, bottom: KaSpace.s),
        child: Transform.rotate(
          angle: -0.05,
          child: Container(
            width: 34,
            height: 6,
            decoration: BoxDecoration(
              color: paper.recess,
              borderRadius: BorderRadius.circular(1.5),
              border: Border(
                top: BorderSide(color: paper.recessEdge, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget sheetHeader(BuildContext context, KaSheetHeaderSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: s.padding,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (s.eyebrow != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: KaSpace.s),
                        child: paperTag(
                          context,
                          s.eyebrow!,
                          background: paper.blush,
                          shadow: paper.shadowOn(ka.surfaceRaised),
                          size: 11,
                        ),
                      ),
                    KaHeading(
                      s.title,
                      style: ka
                          .display(size: 23, weight: FontWeight.w600)
                          .copyWith(height: 1.15, letterSpacing: -0.2),
                    ),
                  ],
                ),
              ),
              ?s.trailing,
              ?s.close,
            ],
          ),
        ),
        if (s.rule) const SizedBox(height: KaSpace.m),
      ],
    );
  }

  @override
  Widget popover(BuildContext context, KaPopoverSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    const radius = BorderRadius.all(Radius.circular(6));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: PaperStocks.hard(
          paper.shadowOn(ka.isDark ? ka.canvas : ka.surface),
          const Offset(3, 4),
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: paper.card,
          child: KaLayerScope(
            layer: KaLayer.raised,
            child: Material(
              type: MaterialType.transparency,
              child: Padding(padding: s.padding, child: s.child),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) {
    if (!section) return null;
    final ka = KaTheme.of(context);
    // A strip of another stock between parts of the menu, not a line.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: KaSpace.xs),
      child: SizedBox(
        height: 5,
        width: double.infinity,
        child: ColoredBox(color: _paper(ka).slate),
      ),
    );
  }

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final stock = s.color ?? paper.card;
    return Transform.rotate(
      angle: -0.008,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: stock,
          shape: const CutCornerBorder(radius: 6, cut: 12),
          shadows: PaperStocks.hard(
            ka.isDark
                ? Colors.black.withValues(alpha: 0.7)
                : paper.shadowOn(ka.canvas),
            const Offset(2, 4),
          ),
        ),
        child: Padding(padding: s.padding, child: s.child),
      ),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    const shape = CutCornerBorder(radius: 6, cut: 22);
    return PaperSettle(
      turn: -0.03,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Transform.translate(
              offset: const Offset(5, 6),
              child: Transform.rotate(
                angle: 0.025,
                child: DecoratedBox(
                  decoration: ShapeDecoration(color: paper.deep, shape: shape),
                ),
              ),
            ),
          ),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: ka.surfaceRaised,
              shape: shape,
              shadows: PaperStocks.hard(paper.edgeOf(paper.deep)),
            ),
            child: KaLayerScope(
              layer: KaLayer.raised,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  KaSpace.xxl,
                  KaSpace.xxl,
                  KaSpace.xxl,
                  KaSpace.xl,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (s.icon != null) ...[
                      Transform.rotate(
                        angle: -0.06,
                        child: Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: ShapeDecoration(
                            color: ka.accentFill,
                            shape: const CutCornerBorder(radius: 5, cut: 12),
                            shadows: PaperStocks.hard(
                              paper.shadowOfFill(ka.accentFill),
                            ),
                          ),
                          child: Transform.rotate(
                            angle: 0.06,
                            child: Icon(s.icon, size: 26, color: Colors.white),
                          ),
                        ),
                      ),
                      const SizedBox(height: KaSpace.l),
                    ],
                    KaHeading(
                      s.title,
                      textAlign: TextAlign.center,
                      style: ka.display(size: 23).copyWith(height: 1.2),
                    ),
                    const SizedBox(height: KaSpace.m),
                    s.body,
                    const SizedBox(height: KaSpace.xxl - 2),
                    s.actions,
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- Feedback -------------------------------------------------------------------------

  @override
  Widget progress(BuildContext context, KaProgressSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final fill = s.color ?? (s.onArt ? Colors.white : ka.accentFill);
    final track =
        s.track ??
        (s.onArt ? Colors.black.withValues(alpha: 0.35) : paper.recess);
    final h = math.max(5.0, s.thickness * 3);
    return ExcludeSemantics(
      child: SizedBox(
        height: math.max(h + 2, s.dot * 0.8),
        width: double.infinity,
        child: Center(
          child: SizedBox(
            height: h,
            child: CustomPaint(
              painter: _StripProgressPainter(
                value: s.value.clamp(0.0, 1.0),
                fill: fill,
                track: track,
                edge: s.onArt || s.track != null ? null : paper.recessEdge,
                rtl: Directionality.of(context) == TextDirection.rtl,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget emptyState(BuildContext context, KaEmptyStateSpec s) {
    final ka = KaTheme.of(context);
    final paper = _paper(ka);
    final d = s.compact ? 58.0 : 72.0;
    final Widget? top =
        s.art ??
        (s.icon == null
            ? null
            : SizedBox(
                width: d + 16,
                height: d + 12,
                child: Stack(
                  alignment: Alignment.center,
                  clipBehavior: Clip.none,
                  children: [
                    Transform.translate(
                      offset: const Offset(7, 4),
                      child: Transform.rotate(
                        angle: 0.14,
                        child: Container(
                          width: d,
                          height: d,
                          decoration: BoxDecoration(
                            color: paper.deep,
                            borderRadius: BorderRadius.circular(5),
                          ),
                        ),
                      ),
                    ),
                    Transform.rotate(
                      angle: -0.07,
                      child: Container(
                        width: d,
                        height: d,
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: paper.card,
                          shape: CutCornerBorder(radius: 5, cut: d * 0.22),
                          shadows: PaperStocks.hard(paper.shadowOn(ka.canvas)),
                        ),
                        child: Icon(
                          s.icon,
                          size: s.compact ? 24 : 30,
                          color: ka.accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ));
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: KaSpace.xxxl,
        vertical: s.compact ? KaSpace.huge : KaSpace.xxxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (top != null) ...[
            ExcludeSemantics(child: top),
            SizedBox(height: s.compact ? KaSpace.l : KaSpace.xxl),
          ],
          KaHeading(
            s.title,
            textAlign: TextAlign.center,
            style: ka
                .display(size: s.compact ? 22 : 27, weight: FontWeight.w600)
                .copyWith(height: 1.15),
          ),
          if (s.message != null && s.message!.trim().isNotEmpty) ...[
            const SizedBox(height: KaSpace.s + 2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                s.message!,
                textAlign: TextAlign.center,
                style: ka
                    .ui(size: 16, color: ka.inkMuted)
                    .copyWith(height: 1.45),
              ),
            ),
          ],
          if (s.action != null) ...[
            const SizedBox(height: KaSpace.xxl),
            s.action!,
          ],
        ],
      ),
    );
  }
}

// ============================================================================
// Private faces and painters.
// ============================================================================

/// A block button's face that drops onto its own shadow while a finger is
/// on it (translate, no scale). It only listens to pointers to paint the
/// press; the button component owns the tap.
class _DropTicket extends StatefulWidget {
  const _DropTicket({
    required this.enabled,
    required this.depth,
    required this.builder,
  });

  final bool enabled;
  final double depth;
  final Widget Function(bool down, double depth) builder;

  @override
  State<_DropTicket> createState() => _DropTicketState();
}

class _DropTicketState extends State<_DropTicket> {
  bool _down = false;

  void _set(bool v) {
    if (!widget.enabled || v == _down) return;
    setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.depth;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: _down ? d : 0),
        duration: KaMotion.duration(context, KaMotion.press),
        curve: KaMotion.standard,
        builder: (context, y, child) =>
            Transform.translate(offset: Offset(0, y), child: child),
        child: widget.builder(_down, d),
      ),
    );
  }
}

/// A slot cut into the paper: a recess with its top edge in shade.
class _Recess extends StatelessWidget {
  const _Recess({required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final paper = PaperStocks(KaTheme.of(context));
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper.recess,
        borderRadius: BorderRadius.circular(radius),
        border: Border(top: BorderSide(color: paper.recessEdge, width: 2.5)),
      ),
      child: child,
    );
  }
}

/// A choice's mark on a panel: a little square of paper, filled with the
/// accent stock and ticked when chosen.
class _PaperCheck extends StatelessWidget {
  const _PaperCheck({required this.on, required this.color});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = PaperStocks(ka);
    final fill = KaTheme.accentFillFor(color);
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? fill : paper.recess,
        borderRadius: BorderRadius.circular(4),
        border: on
            ? null
            : Border(top: BorderSide(color: paper.recessEdge, width: 2)),
        boxShadow: on
            ? PaperStocks.hard(paper.shadowOfFill(fill), const Offset(0, 2))
            : null,
      ),
      child: on
          ? Icon(context.icons.check, size: 13, color: Colors.white)
          : null,
    );
  }
}

/// The paper behind a page's title: a big piece of the ambient colour cut
/// with a few straight, slightly crooked strokes, over a smaller piece of
/// grey kraft. Each casts a hard shadow.
class _MastheadPainter extends CustomPainter {
  _MastheadPainter({
    required this.front,
    required this.frontEdge,
    required this.back,
    required this.backEdge,
    required this.top,
    required this.reach,
  });

  final Color front;
  final Color frontEdge;
  final Color back;
  final Color backEdge;
  final double top;
  final double reach;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = top + reach;
    // The kraft piece, to the right, lower than the coloured one.
    final b = Path()
      ..moveTo(w * 0.56, -4)
      ..lineTo(w + 4, -4)
      ..lineTo(w + 4, h - 54)
      ..lineTo(w * 0.9, h - 44)
      ..lineTo(w * 0.72, h - 66)
      ..close();
    canvas.drawPath(b.shift(const Offset(0, 3)), Paint()..color = backEdge);
    canvas.drawPath(b, Paint()..color = back);
    // The coloured piece: scissor strokes down from the left.
    final a = Path()
      ..moveTo(-4, -4)
      ..lineTo(w * 0.84, -4)
      ..lineTo(w * 0.8, h * 0.38)
      ..lineTo(w * 0.83, h - 70)
      ..lineTo(w * 0.62, h - 58)
      ..lineTo(w * 0.27, h - 50)
      ..lineTo(-4, h - 40)
      ..close();
    canvas.drawPath(a.shift(const Offset(2, 3.5)), Paint()..color = frontEdge);
    canvas.drawPath(a, Paint()..color = front);
  }

  @override
  bool shouldRepaint(_MastheadPainter old) =>
      old.front != front ||
      old.frontEdge != frontEdge ||
      old.back != back ||
      old.backEdge != backEdge ||
      old.top != top ||
      old.reach != reach;
}

/// A band of chrome in a darker stock, its page-facing edge cut by hand
/// with the cut's thickness showing.
class _BandPainter extends CustomPainter {
  _BandPainter({
    required this.stock,
    required this.edge,
    required this.pageBelow,
  });

  final Color stock;
  final Color edge;

  /// The page is below the band (a top band): the bottom edge is cut.
  final bool pageBelow;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    const depth = 4.5;
    final cut = HandCut.rect(
      size,
      seed: pageBelow ? 13 : 17,
      top: !pageBelow,
      depth: depth,
      stroke: 95,
    );
    final shift = pageBelow ? const Offset(0, 2.5) : const Offset(0, -2.5);
    canvas.drawPath(cut.shift(shift), Paint()..color = edge);
    canvas.drawPath(cut, Paint()..color = stock);
  }

  @override
  bool shouldRepaint(_BandPainter old) =>
      old.stock != stock || old.edge != edge || old.pageBelow != pageBelow;
}

/// Progress as a strip of accent paper laid in a cut slot, its end cut on
/// the diagonal.
class _StripProgressPainter extends CustomPainter {
  _StripProgressPainter({
    required this.value,
    required this.fill,
    required this.track,
    required this.edge,
    required this.rtl,
  });

  final double value;
  final Color fill;
  final Color track;
  final Color? edge;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(math.min(2, size.height / 2));
    final rect = Offset.zero & size;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, r), Paint()..color = track);
    if (edge != null) {
      canvas.save();
      canvas.clipRRect(RRect.fromRectAndRadius(rect, r));
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, math.min(1.5, size.height / 3)),
        Paint()..color = edge!,
      );
      canvas.restore();
    }
    if (value <= 0) return;
    final slant = size.height * 0.9;
    final w = math.max(slant + 2, size.width * value);
    final h = size.height;
    final p = Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..lineTo(w - slant, h)
      ..lineTo(0, h)
      ..close();
    if (rtl) {
      canvas.save();
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    canvas.drawPath(p, Paint()..color = fill);
    if (rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_StripProgressPainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.track != track ||
      old.edge != edge ||
      old.rtl != rtl;
}
