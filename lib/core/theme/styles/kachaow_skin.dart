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
import 'kachaow/bubble_bar.dart';
import 'kachaow/kachaow_ink.dart';

/// Ka-Chaow!'s faces: the app as a comic book. Every surface is a panel
/// inked with a thick, slightly hand-drawn line and set on a hard,
/// unblurred shadow; labels are lettered in capitals on yellowed caption
/// boxes that overlap the panel they name; titles lean forward in heavy
/// Fraunces with a print-offset shadow in the accent; light is halftone
/// dots, not glow. The tab bar is a row of words where the current one
/// speaks up as a speech bubble. Buttons shove into their shadow.
class KachaowSkin extends KaBaseSkin {
  const KachaowSkin();

  /// The forward lean of titles (a skew, not a rotation).
  static const double lean = -0.12;

  // ---- Helpers ------------------------------------------------------------------

  /// A panel's paper where it sits: the raised paper on the page, the
  /// sheet's own paper (outlined, no shadow) inside a sheet.
  Color _paper(BuildContext context, KaTheme ka) =>
      KaLayerScope.of(context) == KaLayer.raised
      ? Color.lerp(ka.surfaceRaised, ka.ink, ka.isDark ? 0.04 : 0.02)!
      : KcInk.paper(ka);

  Color? _shadowAt(BuildContext context, KaTheme ka) =>
      KaLayerScope.of(context) == KaLayer.raised
      ? KcInk.shadow(ka).withValues(alpha: ka.isDark ? 0.8 : 0.85)
      : KcInk.shadow(ka);

  Offset _offsetAt(BuildContext context) =>
      KaLayerScope.of(context) == KaLayer.raised
      ? const Offset(3, 3)
      : const Offset(4, 4);

  /// A leaning title: skewed forward from its baseline.
  Widget _lean(Widget child, {double amount = lean}) => Transform(
    alignment: AlignmentDirectional.bottomStart.resolve(TextDirection.ltr),
    transform: Matrix4.skewX(amount),
    child: child,
  );

  /// The print offset under display lettering: the accent, unblurred.
  List<Shadow> _offsetPrint(KaTheme ka, double d) => [
    Shadow(color: ka.accent.withValues(alpha: 0.9), offset: Offset(d, d)),
  ];

  TextStyle _caps(
    KaTheme ka, {
    double size = 12,
    Color? color,
    FontWeight weight = FontWeight.w800,
  }) => ka
      .ui(size: size, weight: weight, color: color ?? ka.ink)
      .copyWith(letterSpacing: size * 0.09, height: 1.15);

  int _seed(String s) => s.hashCode & 0xff;

  // ---- Navigation -------------------------------------------------------------------

  static const double _barHeight = 66;

  double _barH(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _barHeight + (scale - 1) * 22;
  }

  @override
  double navBarExtent(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return math.max(
      0,
      dockLift(context) + _barH(context) + KaSpace.s + 4 - inset,
    );
  }

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) {
    final pad = MediaQuery.paddingOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        KaSpace.l + pad.left,
        0,
        KaSpace.l + pad.right + 4,
        dockLift(context) + 4,
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: BubbleBar(spec: s, height: _barH(context)),
        ),
      ),
    );
  }

  // ---- Page -----------------------------------------------------------------------------

  @override
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s) {
    final ka = KaTheme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    const fieldHeight = 340.0;
    final alpha = (ka.isDark ? 0.3 : 0.2) * ka.tokens.depth.lamplight;
    return Stack(
      children: [
        const Positioned.fill(child: KaPaper()),
        if (alpha > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + fieldHeight,
            child: ValueListenableBuilder<double>(
              valueListenable: s.scroll,
              builder: (context, o, child) {
                final d = o.clamp(0.0, fieldHeight);
                return Opacity(
                  opacity: 1 - d / fieldHeight,
                  child: Transform.translate(
                    offset: Offset(0, -d * 0.5),
                    child: child,
                  ),
                );
              },
              // The light of a comic: dots of the book's colour, thick in
              // the corner and thinning out toward the title.
              child: HalftoneField(
                halftone: Halftone(
                  color: s.ambient.withValues(alpha: alpha),
                  origin: const AlignmentDirectional(
                    1.05,
                    -1,
                  ).resolve(Directionality.of(context)),
                  spacing: 10,
                  dot: 4.4,
                  reach: 0.82,
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget pageTitle(BuildContext context, KaPageTitleSpec s) {
    final ka = KaTheme.of(context);
    final style = ka
        .display(size: 38, weight: FontWeight.w600)
        .copyWith(
          letterSpacing: -0.9,
          height: 1.02,
          shadows: _offsetPrint(ka, 3),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: _lean(
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                Text(s.title, style: style),
                const Padding(
                  padding: EdgeInsets.only(left: 4, bottom: 9),
                  child: KaPivotDot(size: 9),
                ),
              ],
            ),
          ),
        ),
        if (s.intro != null && s.intro!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(
              top: KaSpace.s + 2,
              right: KaSpace.s,
            ),
            child: Text(
              s.intro!,
              style: ka
                  .ui(size: 15.5, weight: FontWeight.w500, color: ka.inkMuted)
                  .copyWith(height: 1.4),
            ),
          ),
        if (s.rule) ...[
          const SizedBox(height: KaSpace.m),
          BrushStroke(color: KcInk.line(ka), weight: 3, height: 8),
          const SizedBox(height: KaSpace.s),
        ],
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ka.canvas,
        border: Border(bottom: BorderSide(color: KcInk.line(ka), width: 2.5)),
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget sectionHeader(BuildContext context, KaSectionHeaderSpec s) {
    final ka = KaTheme.of(context);
    final action = s.action;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _lean(
              KaHeading(
                s.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ka
                    .display(size: 23, weight: FontWeight.w600)
                    .copyWith(
                      height: 1.12,
                      letterSpacing: -0.4,
                      shadows: _offsetPrint(ka, 1.8),
                    ),
              ),
            ),
          ),
        ),
        if (s.detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(
            s.detail!,
            style: ka.tabular(
              ka.ui(size: 14, weight: FontWeight.w600, color: ka.inkMuted),
            ),
          ),
        ],
        if (action != null && s.actionLabel != null) ...[
          const SizedBox(width: KaSpace.m),
          action(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
              child: InkPanel(
                fill: KcInk.paper(ka),
                line: KcInk.line(ka),
                shadow: KcInk.shadow(ka),
                lineWidth: 2,
                offset: const Offset(2.5, 2.5),
                radius: 8,
                wobble: 0.6,
                padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        context.labelCase(s.actionLabel!),
                        maxLines: 1,
                        style: _caps(ka, size: 11.5),
                      ),
                    ),
                    const SizedBox(width: KaSpace.xxs),
                    Icon(context.icons.chevronRight, size: 13, color: ka.ink),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ---- Structure -----------------------------------------------------------------------

  @override
  Widget rule(BuildContext context, KaRuleSpec s) {
    final ka = KaTheme.of(context);
    final pad = EdgeInsetsDirectional.only(start: s.indent, end: s.endIndent);
    final line = s.color ?? KcInk.line(ka);
    final Widget face = switch (s.kind) {
      KaRuleKind.dotted => const SizedBox(
        height: KaRules.dot + 4,
        child: Center(child: KaPivotDot(size: 6)),
      ),
      KaRuleKind.hairline || KaRuleKind.plain => BrushStroke(
        color: line.withValues(alpha: s.color == null ? 0.28 : 1),
        weight: s.weight ?? 1.6,
      ),
      KaRuleKind.section => SizedBox(
        height: 10,
        child: Center(
          child: Container(height: s.weight ?? 3, color: line),
        ),
      ),
      KaRuleKind.double => SizedBox(
        height: 12,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(height: 3, color: line),
            const SizedBox(height: 2.5),
            Container(height: 1.2, color: line),
          ],
        ),
      ),
    };
    return ExcludeSemantics(
      child: Padding(padding: pad, child: face),
    );
  }

  @override
  Widget group(BuildContext context, KaGroupSpec s) {
    final ka = KaTheme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < s.children.length; i++) {
      rows.add(s.children[i]);
      if (i < s.children.length - 1) {
        rows.add(
          Padding(
            padding: EdgeInsetsDirectional.only(start: s.dividerIndent),
            child: BrushStroke(
              color: KcInk.line(ka).withValues(alpha: 0.26),
              weight: 1.6,
            ),
          ),
        );
      }
    }
    final header = s.header;
    // Laid out bottom-up so the caption paints over the panel it names,
    // overlapping its top edge like a comic caption.
    return Padding(
      padding: s.margin,
      child: Column(
        verticalDirection: VerticalDirection.up,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xs,
                KaSpace.s + 4,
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
          if (rows.isNotEmpty)
            InkPanel(
              fill: _paper(context, ka),
              line: KcInk.line(ka),
              shadow: _shadowAt(context, ka),
              offset: _offsetAt(context),
              radius: ka.tokens.shape.card,
              seed: _seed(header ?? '${rows.length}'),
              padding: EdgeInsets.fromLTRB(
                KaSpace.l,
                header != null ? KaSpace.s : KaSpace.xxs,
                KaSpace.l,
                KaSpace.xxs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              ),
            ),
          if (header != null)
            Transform.translate(
              offset: const Offset(0, 12),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: KaSpace.m),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Semantics(
                    header: true,
                    child: CaptionBox(
                      child: Text(
                        context.labelCase(header),
                        style: _caps(ka, size: 11.5),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s) {
    final ka = KaTheme.of(context);
    return SizedBox(
      width: s.size,
      height: s.size,
      child: InkPanel(
        fill: Color.lerp(KcInk.paper(ka), s.color, ka.isDark ? 0.3 : 0.24)!,
        line: KcInk.line(ka),
        lineWidth: 1.8,
        radius: s.size * 0.28,
        wobble: 0.5,
        seed: s.color.hashCode & 0xff,
        child: Center(
          child: s.mark != null
              ? s.mark!(s.color, s.size * 0.62)
              : Icon(s.icon, size: s.size * 0.54, color: ka.ink),
        ),
      ),
    );
  }

  @override
  Widget panel(BuildContext context, KaPanelSpec s) {
    final ka = KaTheme.of(context);
    final choice = s.selected != null;
    final chosen = s.selected ?? false;
    final accent = s.accent ?? ka.accent;
    final head = s.eyebrow == null && s.mark == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.l),
            child: Row(
              children: [
                if (choice) ...[
                  _InkRadio(on: chosen, color: accent),
                  const SizedBox(width: KaSpace.s + 2),
                ],
                if (s.eyebrow != null)
                  Flexible(
                    child: Text(
                      context.labelCase(s.eyebrow!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _caps(
                        ka,
                        size: 12,
                        color: chosen || !choice ? ka.ink : ka.inkMuted,
                      ),
                    ),
                  ),
                const Spacer(),
                ?s.mark,
              ],
            ),
          );
    return AnimatedScale(
      duration: KaMotion.duration(context, KaMotion.quick),
      curve: KaMotion.pop,
      scale: chosen ? 1 : 0.995,
      child: InkPanel(
        fill: _paper(context, ka),
        line: chosen ? accent : KcInk.line(ka),
        lineWidth: chosen ? 3 : 2.5,
        shadow: chosen ? accent : _shadowAt(context, ka),
        offset: chosen ? const Offset(5, 5) : _offsetAt(context),
        radius: ka.tokens.shape.card,
        seed: _seed(s.eyebrow ?? 'panel'),
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.l + 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ?head,
            Padding(padding: s.padding, child: s.child),
          ],
        ),
      ),
    );
  }

  @override
  Widget heroPanel(BuildContext context, KaHeroPanelSpec s) {
    final ka = KaTheme.of(context);
    final tone = s.tone ?? ka.accent;
    final paper = _paper(context, ka);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final panel = InkPanel(
      fill: Color.lerp(paper, tone, ka.isDark ? 0.1 : 0.05)!,
      line: KcInk.line(ka),
      shadow: _shadowAt(context, ka),
      lineWidth: 3,
      offset: const Offset(5, 5),
      radius: ka.tokens.shape.card + 2,
      seed: 11,
      // The book's colour, printed as dots bursting out from behind the
      // object on stage (top start), gone before the text.
      halftone: Halftone(
        // Lifted a little on dark paper, where a deep cover tone would
        // sink into the canvas.
        color: (ka.isDark ? Color.lerp(tone, Colors.white, 0.22)! : tone)
            .withValues(alpha: ka.isDark ? 0.42 : 0.32),
        origin: rtl
            ? const Alignment(0.75, -0.8)
            : const Alignment(-0.75, -0.8),
        spacing: 9,
        dot: 4.2,
        reach: 0.52,
      ),
      padding: EdgeInsets.fromLTRB(
        KaSpace.xl,
        s.eyebrow != null ? KaSpace.xxl + 6 : KaSpace.xl,
        KaSpace.xl,
        KaSpace.xl + 2,
      ),
      child: s.child,
    );
    if (s.eyebrow == null) return panel;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Padding(padding: const EdgeInsets.only(top: 14), child: panel),
        PositionedDirectional(
          top: 0,
          start: KaSpace.m,
          end: KaSpace.huge,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: CaptionBox(
              angle: -0.035,
              lineWidth: 2.5,
              offset: const Offset(3, 3),
              padding: const EdgeInsets.symmetric(
                horizontal: KaSpace.m,
                vertical: KaSpace.xs + 1,
              ),
              child: Text(
                context.labelCase(s.eyebrow!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _caps(ka, size: 12.5),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget figureRow(BuildContext context, KaFigureRowSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: s.padding,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, f) in s.figures.indexed) ...[
              if (i > 0) const SizedBox(width: KaSpace.m),
              Expanded(
                // Panels on a comic page never quite line up.
                child: Transform.rotate(
                  angle: i.isEven ? -0.012 : 0.012,
                  child: InkPanel(
                    fill: i == 0 ? KcInk.stock(ka) : _paper(context, ka),
                    line: KcInk.line(ka),
                    shadow: _shadowAt(context, ka),
                    lineWidth: 2.2,
                    offset: const Offset(3, 3),
                    radius: math.max(4, ka.tokens.shape.card - 2),
                    seed: 20 + i,
                    padding: const EdgeInsets.all(KaSpace.l - 2),
                    child: f,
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
    final base = s.color ?? ka.canvas;
    final line = s.ruleColor ?? KcInk.line(ka);
    final top = s.edge == KaBandEdge.bottom;
    // The reader's title line is a caption strip: the page's paper
    // yellowed a little, inked off from the page. The foot is the page's
    // own paper under a thick ink line. Both are static.
    final solid = base.a > 0.99;
    final paper = top && solid
        ? Color.lerp(
            base,
            KcInk.stockFor(ka.accent, dark: base.computeLuminance() < 0.25),
            0.5,
          )!
        : base;
    final edge = BorderSide(color: line, width: 2.5);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        border: top ? Border(bottom: edge) : Border(top: edge),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  // ---- Controls ---------------------------------------------------------------------------

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) =>
      style == KaButtonStyle.plain
      ? (scale: 0.95, opacity: 0.6)
      // Block buttons shove into their shadow instead (see button()).
      : (scale: 1, opacity: 1);

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final h = s.large ? 54.0 : 48.0;
    final Color fg = switch (s.style) {
      KaButtonStyle.primary => Colors.white,
      KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal => s.destructive ? ka.accent : ka.ink,
      KaButtonStyle.plain => s.destructive ? ka.accent : ka.ink,
    };
    final label = Text(
      context.labelCase(s.label),
      maxLines: 1,
      style: _caps(
        ka,
        size: s.large ? 15.5 : 14.5,
        color: fg,
        weight: FontWeight.w800,
      ).copyWith(decoration: TextDecoration.none),
    );
    final content = Row(
      mainAxisSize: s.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (s.leading != null) ...[
          s.leading!(fg, s.large ? 20 : 18),
          const SizedBox(width: KaSpace.s),
        ],
        // Capitals run wide: a long word shrinks a little, never clips.
        Flexible(
          child: FittedBox(fit: BoxFit.scaleDown, child: label),
        ),
      ],
    );
    if (s.style == KaButtonStyle.plain) {
      return Container(
        constraints: const BoxConstraints(minHeight: KaSpace.huge + KaSpace.xs),
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
        child: content,
      );
    }
    final (Color fill, Color shadow) = switch (s.style) {
      KaButtonStyle.primary => (ka.accentFill, KcInk.shadow(ka)),
      KaButtonStyle.ink => (ka.ink, ka.accentFill),
      _ => (s.destructive ? ka.accentSoft : KcInk.stock(ka), KcInk.shadow(ka)),
    };
    return _ShoveFace(
      enabled: s.enabled,
      height: h,
      fill: fill,
      line: KcInk.line(ka),
      shadow: shadow,
      padding: EdgeInsets.symmetric(
        horizontal: s.large ? KaSpace.xxl : KaSpace.l + 2,
      ),
      child: content,
    );
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final boxed = s.selected || s.filled || s.background != null;
    final fg = s.selected ? Colors.white : (s.color ?? ka.ink);
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    if (!boxed) {
      return SizedBox(
        width: s.size,
        height: s.size,
        child: Center(child: s.glyph(shown, s.iconSize)),
      );
    }
    final fill = s.background ?? (s.selected ? ka.accentFill : KcInk.paper(ka));
    final d = math.min(s.size, s.target - 4);
    return SizedBox(
      width: s.size,
      height: s.size,
      child: Center(
        child: SizedBox(
          width: d,
          height: d,
          child: CustomPaint(
            painter: _DiscPainter(
              fill: fill,
              line: s.background != null && !s.filled ? null : KcInk.line(ka),
              shadow: s.background != null ? null : KcInk.shadow(ka),
            ),
            child: Center(child: s.glyph(shown, s.iconSize)),
          ),
        ),
      ),
    );
  }

  @override
  Widget closeButton(BuildContext context, KaCloseButtonSpec s) {
    final ka = KaTheme.of(context);
    final ink = s.color ?? ka.ink;
    if (s.word != null) {
      return InkPanel(
        fill: KcInk.paper(ka),
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        lineWidth: 2,
        offset: const Offset(2.5, 2.5),
        radius: 8,
        wobble: 0.5,
        padding: const EdgeInsets.symmetric(
          horizontal: KaSpace.m,
          vertical: KaSpace.xs + 2,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.labelCase(s.word!),
              maxLines: 1,
              style: _caps(ka, size: 12, color: ink),
            ),
            const SizedBox(width: KaSpace.s),
            s.mark(ink, s.size * 0.75),
          ],
        ),
      );
    }
    final d = math.max(32.0, s.size * 2.2);
    return SizedBox(
      width: d + 2.5,
      height: d + 2.5,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: d,
          height: d,
          child: CustomPaint(
            painter: _DiscPainter(
              fill: KcInk.paper(ka),
              line: KcInk.line(ka),
              shadow: KcInk.shadow(ka),
              offset: 2.5,
            ),
            child: Center(child: s.mark(ink, s.size * 0.8)),
          ),
        ),
      ),
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    final n = s.labels.length;
    final h = math.max(48.0, s.height + 8);
    const inset = 5.0;
    final full = math.max(h, s.target);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      height: full + 4,
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth - 4;
          final segW = (w - inset * 2) / n;
          final at = rtl ? n - 1 - s.index : s.index;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                width: w,
                top: (full - h) / 2,
                height: h,
                child: InkPanel(
                  fill: _paper(context, ka),
                  line: KcInk.line(ka),
                  shadow: _shadowAt(context, ka),
                  offset: const Offset(3, 3),
                  radius: ka.tokens.shape.control + 2,
                  wobble: 0.8,
                  seed: 5,
                  child: const SizedBox.expand(),
                ),
              ),
              // The chosen segment: a block of the accent that springs
              // across with an overshoot.
              AnimatedPositioned(
                duration: KaMotion.duration(context, KaMotion.slow),
                curve: ka.tokens.motion.glide,
                left: inset + segW * at,
                width: segW,
                top: (full - h) / 2 + inset,
                height: h - inset * 2,
                child: InkPanel(
                  fill: s.enabled ? ka.accentFill : ka.inkMuted,
                  line: KcInk.line(ka),
                  lineWidth: 2,
                  radius: ka.tokens.shape.control - 2,
                  wobble: 0.6,
                  seed: 6,
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned(
                left: inset,
                width: w - inset * 2,
                top: 0,
                height: full,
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
                                  style: _caps(
                                    ka,
                                    size: 13,
                                    color: i == s.index
                                        ? Colors.white
                                        : ka.inkMuted,
                                    weight: i == s.index
                                        ? FontWeight.w800
                                        : FontWeight.w700,
                                  ),
                                  child: Text(
                                    context.labelCase(label),
                                    maxLines: 1,
                                  ),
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
    const w = 54.0, h = 32.0, pad = 5.0;
    const knob = h - pad * 2;
    final t = s.t.clamp(0.0, 1.0);
    final knobW = knob + (s.held ? 5 : 0);
    final x = pad + (w - pad * 2 - knobW) * s.t;
    final off = Color.lerp(KcInk.paper(ka), ka.ink, ka.isDark ? 0.14 : 0.1)!;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(off, ka.accentFill, t),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: KcInk.line(ka), width: 2.2),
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
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: KcInk.line(ka), width: 2),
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
    return Wrap(
      spacing: KaSpace.s + 2,
      runSpacing: KaSpace.xxs,
      children: [
        for (final (i, label) in s.labels.indexed)
          s.option(
            i,
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.target),
              child: Center(
                widthFactor: 1,
                child: Padding(
                  padding: const EdgeInsets.only(right: 3, bottom: 3),
                  child: InkPanel(
                    fill: i == s.index ? ka.accentFill : _paper(context, ka),
                    line: KcInk.line(ka),
                    shadow: i == s.index ? KcInk.shadow(ka) : null,
                    lineWidth: 2,
                    offset: const Offset(3, 3),
                    radius: 8,
                    wobble: 0.6,
                    seed: i,
                    padding: const EdgeInsets.symmetric(
                      horizontal: KaSpace.m + 2,
                      vertical: KaSpace.s,
                    ),
                    child: Text(
                      label,
                      style: ka.ui(
                        size: 14,
                        weight: i == s.index
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: i == s.index ? Colors.white : ka.ink,
                      ),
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
    final r = math.max(4.0, ka.tokens.shape.card - 4);
    final frame = AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      curve: KaMotion.pop,
      margin: const EdgeInsets.only(right: 4, bottom: 4),
      decoration: BoxDecoration(
        color: _paper(context, ka),
        borderRadius: BorderRadius.circular(r),
        border: Border.all(
          color: s.selected ? ka.accent : KcInk.line(ka),
          width: s.selected ? 3 : 2,
        ),
        boxShadow: [
          BoxShadow(
            color: s.selected ? ka.accent : KcInk.shadow(ka),
            offset: s.selected ? const Offset(4, 4) : const Offset(2, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r - 2),
        child: Padding(padding: s.padding, child: s.child),
      ),
    );
    final framed = s.badge == null
        ? frame
        : Stack(
            fit: StackFit.passthrough,
            children: [
              frame,
              Positioned(top: KaSpace.s, right: KaSpace.m, child: s.badge!),
            ],
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        framed,
        if (s.label != null) ...[
          const SizedBox(height: KaSpace.xs + 2),
          Text(
            context.labelCase(s.label!),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: _caps(
              ka,
              size: 11,
              color: s.selected ? ka.ink : ka.inkMuted,
              weight: s.selected ? FontWeight.w800 : FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget tag(BuildContext context, KaTagSpec s) {
    final ka = KaTheme.of(context);
    final (Color bg, Color fg, Color? line) = switch (s.tone) {
      KaTagTone.accent => (ka.accentFill, Colors.white, KcInk.line(ka)),
      KaTagTone.neutral => (KcInk.stock(ka), ka.ink, KcInk.line(ka)),
      KaTagTone.onArt => (ka.accentFill, Colors.white, Colors.black),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.62),
        Colors.white,
        null,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ka.tokens.shape.chip),
        border: line == null ? null : Border.all(color: line, width: 1.5),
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
              style: _caps(ka, size: 10.5, color: fg),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget textAction(BuildContext context, KaTextActionSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
      child: Text(
        context.labelCase(s.label),
        style: _caps(ka, size: 13.5, color: s.color ?? ka.accent),
      ),
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final size = s.large ? 19.0 : 17.0;
    return Padding(
      padding: const EdgeInsets.only(right: 4, bottom: 4),
      child: InkPanel(
        fill: KcInk.paper(ka),
        line: s.active ? ka.accent : KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        offset: s.active ? const Offset(4, 4) : const Offset(3, 3),
        radius: ka.tokens.shape.control + 2,
        wobble: 0.8,
        seed: 9,
        padding: const EdgeInsetsDirectional.only(start: KaSpace.l - 2),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: s.minHeight - 4),
          child: Row(
            children: [
              Icon(
                context.icons.search,
                size: s.large ? 21 : 19,
                color: ka.ink,
              ),
              const SizedBox(width: KaSpace.s + 2),
              Expanded(
                child: s.input(
                  ka.ui(size: size, weight: FontWeight.w500),
                  ka.ui(size: size, color: ka.inkMuted),
                ),
              ),
              s.trailing,
            ],
          ),
        ),
      ),
    );
  }

  @override
  InputDecoration fieldDecoration(KaTheme ka, KaFieldSpec s) {
    final r = BorderRadius.circular(ka.tokens.shape.control);
    OutlineInputBorder edge(Color c, double w) => OutlineInputBorder(
      borderRadius: r,
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: s.hint,
      hintMaxLines: s.hintMaxLines,
      hintStyle: ka.ui(size: 16, color: ka.inkFaint),
      prefixText: s.prefixText,
      prefixStyle: ka.ui(size: 16, color: ka.inkMuted),
      suffixIcon: s.suffix,
      errorText: s.errorText,
      errorStyle: ka.ui(size: 13, weight: FontWeight.w600, color: ka.accent),
      counterText: s.counterText,
      counterStyle: ka.tabular(ka.ui(size: 12, color: ka.inkMuted)),
      filled: true,
      fillColor: KcInk.paper(ka),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: KaSpace.l - 2,
        vertical: KaSpace.m + 1,
      ),
      border: edge(KcInk.line(ka), 2),
      enabledBorder: edge(KcInk.line(ka), 2),
      focusedBorder: edge(ka.accent, 2.5),
      errorBorder: edge(ka.accent, 2),
      focusedErrorBorder: edge(ka.accent, 2.5),
    );
  }

  @override
  TextStyle fieldText(KaTheme ka) => ka.ui(size: 16.5, weight: FontWeight.w500);

  // ---- Overlays ---------------------------------------------------------------------------

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final paper = s.color ?? ka.surfaceRaised;
    final shape = ka.tokens.shape;
    if (s.floating) {
      return InkPanel(
        fill: paper,
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        lineWidth: 3,
        offset: const Offset(6, 6),
        radius: shape.popover,
        seed: 13,
        lineOnTop: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(shape.popover - 2),
          child: KaLayerScope(layer: KaLayer.raised, child: s.child),
        ),
      );
    }
    final radius = BorderRadius.vertical(top: Radius.circular(shape.sheet));
    return DecoratedBox(
      // A thick ink line over the top and down the shoulders: the sheet
      // is the next panel sliding up onto the page.
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border(
          top: BorderSide(color: KcInk.line(ka), width: 3),
          left: BorderSide(color: KcInk.line(ka), width: 3),
          right: BorderSide(color: KcInk.line(ka), width: 3),
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: KcInk.shadow(ka).withValues(alpha: ka.isDark ? 1 : 0.9),
              offset: const Offset(0, -5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: KaPaper(
            color: paper,
            vignette: false,
            child: KaLayerScope(layer: KaLayer.raised, child: s.child),
          ),
        ),
      ),
    );
  }

  @override
  Widget grabber(BuildContext context) {
    final ka = KaTheme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: KaSpace.s + 2, bottom: KaSpace.s),
        child: Container(
          width: 44,
          height: 6,
          decoration: BoxDecoration(
            color: KcInk.line(ka),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  @override
  Widget sheetHeader(BuildContext context, KaSheetHeaderSpec s) {
    final ka = KaTheme.of(context);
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
                        child: CaptionBox(
                          child: Text(
                            context.labelCase(s.eyebrow!),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _caps(ka, size: 11),
                          ),
                        ),
                      ),
                    _lean(
                      amount: lean * 0.5,
                      KaHeading(
                        s.title,
                        style: ka
                            .display(size: 25, weight: FontWeight.w600)
                            .copyWith(
                              height: 1.12,
                              letterSpacing: -0.4,
                              shadows: _offsetPrint(ka, 2),
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              ?s.trailing,
              ?s.close,
            ],
          ),
        ),
        if (s.rule)
          Padding(
            padding: EdgeInsets.fromLTRB(
              s.padding.left,
              KaSpace.s,
              s.padding.right,
              KaSpace.s,
            ),
            child: BrushStroke(color: KcInk.line(ka), weight: 2.6, height: 7),
          ),
      ],
    );
  }

  @override
  Widget popover(BuildContext context, KaPopoverSpec s) {
    final ka = KaTheme.of(context);
    final r = ka.tokens.shape.popover;
    return Padding(
      padding: const EdgeInsets.only(right: 4, bottom: 4),
      child: InkPanel(
        fill: ka.surfaceRaised,
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        radius: r,
        seed: 17,
        lineOnTop: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(r - 2),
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
  Widget menuRow(BuildContext context, KaMenuRowSpec s) {
    final ka = KaTheme.of(context);
    final color = s.destructive ? ka.accent : ka.ink;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KaSpace.l,
          vertical: KaSpace.s,
        ),
        child: Row(
          children: [
            if (s.selected) ...[
              const KaPivotDot(size: 8),
              const SizedBox(width: KaSpace.s + 2),
            ],
            Expanded(
              child: Text(
                s.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ka
                    .ui(
                      size: 16,
                      weight: s.selected ? FontWeight.w800 : FontWeight.w500,
                      color: color,
                    )
                    .copyWith(height: 1.25),
              ),
            ),
            if (s.trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              s.trailing!,
            ] else if (s.icon != null) ...[
              const SizedBox(width: KaSpace.m),
              Icon(s.icon, size: 18, color: s.destructive ? color : ka.ink),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
      child: section
          ? Container(
              height: 2.5,
              margin: const EdgeInsets.symmetric(vertical: KaSpace.xs),
              color: KcInk.line(ka),
            )
          : BrushStroke(
              color: KcInk.line(ka).withValues(alpha: 0.24),
              weight: 1.4,
            ),
    );
  }

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 4, bottom: 4),
      child: InkPanel(
        fill: s.color ?? KcInk.stock(ka),
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        radius: ka.tokens.shape.popover - 4,
        seed: 19,
        padding: s.padding,
        child: s.child,
      ),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(right: 6, bottom: 6),
      child: InkPanel(
        fill: ka.surfaceRaised,
        line: KcInk.line(ka),
        shadow: KcInk.shadow(ka),
        lineWidth: 3,
        offset: const Offset(6, 6),
        radius: ka.tokens.shape.popover + 2,
        seed: 23,
        halftone: Halftone(
          color: ka.accent.withValues(alpha: ka.isDark ? 0.22 : 0.14),
          origin: Alignment.topRight,
          spacing: 9,
          dot: 3,
          reach: 0.5,
        ),
        padding: const EdgeInsets.fromLTRB(
          KaSpace.xxl,
          KaSpace.xxl,
          KaSpace.xxl,
          KaSpace.xl,
        ),
        child: KaLayerScope(
          layer: KaLayer.raised,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (s.icon != null) ...[
                _DotDisc(
                  size: 56,
                  child: Icon(s.icon, size: 26, color: ka.ink),
                ),
                const SizedBox(height: KaSpace.m + 2),
              ],
              _lean(
                KaHeading(
                  s.title,
                  textAlign: TextAlign.center,
                  style: ka
                      .display(size: 23)
                      .copyWith(height: 1.2, shadows: _offsetPrint(ka, 1.8)),
                ),
                amount: lean * 0.6,
              ),
              const SizedBox(height: KaSpace.m),
              s.body,
              const SizedBox(height: KaSpace.xxl - 2),
              s.actions,
            ],
          ),
        ),
      ),
    );
  }

  // ---- Feedback -------------------------------------------------------------------------------

  @override
  Widget progress(BuildContext context, KaProgressSpec s) {
    if (s.onArt) return super.progress(context, s);
    final ka = KaTheme.of(context);
    final fill = s.color ?? ka.accentFill;
    final track = s.track ?? KcInk.paper(ka);
    final h = math.max(9.0, s.thickness * 3 + 3);
    return ExcludeSemantics(
      child: SizedBox(
        height: math.max(h, s.dot * 0.8),
        width: double.infinity,
        child: Center(
          child: SizedBox(
            height: h,
            child: CustomPaint(
              painter: _InkProgressPainter(
                value: s.value.clamp(0.0, 1.0),
                fill: fill,
                track: track,
                line: KcInk.line(ka),
                dots: ka.ink.withValues(alpha: ka.isDark ? 0.2 : 0.14),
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
    final ring = s.compact ? 64.0 : 84.0;
    final Widget? top =
        s.art ??
        (s.icon == null
            ? null
            : _DotDisc(
                size: ring,
                child: Icon(s.icon, size: s.compact ? 26 : 32, color: ka.ink),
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
          _lean(
            KaHeading(
              s.title,
              textAlign: TextAlign.center,
              style: ka
                  .display(size: s.compact ? 23 : 28, weight: FontWeight.w600)
                  .copyWith(height: 1.15, shadows: _offsetPrint(ka, 2)),
            ),
            amount: lean * 0.6,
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

/// A block button's face that shoves down into its hard shadow while a
/// finger is on it (the pointer is only watched, never claimed: the
/// component's own gesture does the work).
class _ShoveFace extends StatefulWidget {
  const _ShoveFace({
    required this.enabled,
    required this.height,
    required this.fill,
    required this.line,
    required this.shadow,
    required this.padding,
    required this.child,
  });

  final bool enabled;
  final double height;
  final Color fill;
  final Color line;
  final Color shadow;
  final EdgeInsetsGeometry padding;
  final Widget child;

  static const Offset depth = Offset(4, 4);

  @override
  State<_ShoveFace> createState() => _ShoveFaceState();
}

class _ShoveFaceState extends State<_ShoveFace> {
  bool _down = false;

  void _set(bool v) {
    if (!widget.enabled) v = false;
    if (v != _down) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final shove = _down ? _ShoveFace.depth : Offset.zero;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: Padding(
        padding: const EdgeInsets.only(right: 4, bottom: 4),
        // Grows with large text: the height is a floor, not a cap.
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: widget.height),
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.passthrough,
            children: [
              // The shadow stays put; the block travels onto it.
              if (widget.enabled)
                Positioned.fill(
                  left: _ShoveFace.depth.dx,
                  top: _ShoveFace.depth.dy,
                  right: -_ShoveFace.depth.dx,
                  bottom: -_ShoveFace.depth.dy,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.shadow,
                      borderRadius: BorderRadius.circular(
                        ka.tokens.shape.control,
                      ),
                    ),
                  ),
                ),
              TweenAnimationBuilder<Offset>(
                tween: Tween(end: shove),
                duration: KaMotion.duration(context, KaMotion.instant),
                curve: KaMotion.standard,
                builder: (context, o, child) =>
                    Transform.translate(offset: o, child: child),
                child: Container(
                  constraints: BoxConstraints(minHeight: widget.height),
                  padding: widget.padding.add(
                    const EdgeInsets.symmetric(vertical: KaSpace.xs),
                  ),
                  decoration: BoxDecoration(
                    color: widget.fill,
                    borderRadius: BorderRadius.circular(
                      ka.tokens.shape.control,
                    ),
                    border: Border.all(color: widget.line, width: 2.5),
                  ),
                  child: widget.child,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A disc with an ink line and a hard shadow (icon buttons, close).
class _DiscPainter extends CustomPainter {
  _DiscPainter({
    required this.fill,
    required this.line,
    required this.shadow,
    this.offset = 2,
  });

  final Color fill;
  final Color? line;
  final Color? shadow;
  final double offset;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    if (shadow != null) {
      canvas.drawCircle(
        c + Offset(offset, offset),
        r - 1,
        Paint()..color = shadow!,
      );
    }
    canvas.drawCircle(c, r - 1, Paint()..color = fill);
    if (line != null) {
      canvas.drawCircle(
        c,
        r - 1.9,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = line!,
      );
    }
  }

  @override
  bool shouldRepaint(_DiscPainter old) =>
      old.fill != fill ||
      old.line != line ||
      old.shadow != shadow ||
      old.offset != offset;
}

/// A round stage for an empty state's or a dialog's glyph: the stock
/// colour inked round, a field of accent dots across it.
class _DotDisc extends StatelessWidget {
  const _DotDisc({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return SizedBox(
      width: size + 4,
      height: size + 4,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _DotDiscPainter(
              fill: KcInk.stock(ka),
              line: KcInk.line(ka),
              shadow: KcInk.shadow(ka),
              dots: ka.accent.withValues(alpha: ka.isDark ? 0.55 : 0.4),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class _DotDiscPainter extends CustomPainter {
  _DotDiscPainter({
    required this.fill,
    required this.line,
    required this.shadow,
    required this.dots,
  });

  final Color fill;
  final Color line;
  final Color shadow;
  final Color dots;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    canvas.drawCircle(c + const Offset(4, 4), r - 1.5, Paint()..color = shadow);
    canvas.drawCircle(c, r - 1.5, Paint()..color = fill);
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: c, radius: r - 1.5)),
    );
    Halftone(
      color: dots,
      origin: Alignment.bottomRight,
      spacing: 7,
      dot: 2.6,
      reach: 0.9,
    ).paint(canvas, size);
    canvas.restore();
    canvas.drawCircle(
      c,
      r - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(_DotDiscPainter old) =>
      old.fill != fill ||
      old.line != line ||
      old.shadow != shadow ||
      old.dots != dots;
}

/// A radio for panels that are choices: an inked ring, a solid accent
/// centre when chosen.
class _InkRadio extends StatelessWidget {
  const _InkRadio({required this.on, required this.color});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      curve: KaMotion.pop,
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? color : KcInk.paper(ka),
        border: Border.all(color: KcInk.line(ka), width: 2.2),
      ),
      child: on
          ? const Center(
              child: SizedBox(
                width: 6,
                height: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

/// A chunky inked bar: the track's paper with a few halftone dots, the
/// filled part a block of the accent.
class _InkProgressPainter extends CustomPainter {
  _InkProgressPainter({
    required this.value,
    required this.fill,
    required this.track,
    required this.line,
    required this.dots,
    required this.rtl,
  });

  final double value;
  final Color fill;
  final Color track;
  final Color line;
  final Color dots;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    const lw = 2.0;
    final rect = (Offset.zero & size).deflate(lw / 2);
    final r = Radius.circular(math.min(4, rect.height / 2));
    final rr = RRect.fromRectAndRadius(rect, r);
    canvas.drawRRect(rr, Paint()..color = track);
    canvas.save();
    canvas.clipRRect(rr);
    // Dots in the empty stretch: newsprint, not a void.
    final dot = Paint()..color = dots;
    for (var x = 3.0; x < size.width; x += 6) {
      canvas.drawCircle(Offset(x, size.height / 2), 1.1, dot);
    }
    if (value > 0) {
      final w = rect.width * value;
      final filled = rtl
          ? Rect.fromLTWH(rect.right - w, rect.top, w, rect.height)
          : Rect.fromLTWH(rect.left, rect.top, w, rect.height);
      canvas.drawRect(filled, Paint()..color = fill);
      // The edge of the fill inked too.
      final x = rtl ? filled.left : filled.right;
      if (value < 1) {
        canvas.drawLine(
          Offset(x, rect.top),
          Offset(x, rect.bottom),
          Paint()
            ..color = line
            ..strokeWidth = 1.6,
        );
      }
    }
    canvas.restore();
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lw
        ..color = line,
    );
  }

  @override
  bool shouldRepaint(_InkProgressPainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.track != track ||
      old.line != line ||
      old.dots != dots ||
      old.rtl != rtl;
}
