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

/// Letterpress: the printed page (the "Ink & Light" language). Structure
/// is drawn with rules — hairlines between rows, a section rule over a
/// block, a double rule under a masthead — labels are true small capitals,
/// the red pivot dot marks every choice, sheets are torn paper and the tab
/// bar is a running foot of words.
class LetterpressSkin extends KaBaseSkin {
  const LetterpressSkin();

  // ---- Navigation -------------------------------------------------------------

  static const double _barHeight = 58;

  double _barH(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _barHeight + (scale - 1) * 18;
  }

  @override
  double navBarExtent(BuildContext context) => _barH(context);

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) {
    final ka = KaTheme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: ka.ink.withValues(alpha: ka.isDark ? 0.4 : 0.6),
            width: KaRules.rule,
          ),
        ),
      ),
      child: KaPaper(
        vignette: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: SizedBox(
            height: _barH(context),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final slot = c.maxWidth / s.items.length;
                    return Stack(
                      children: [
                        // The pivot dot, gliding between words.
                        AnimatedPositioned(
                          duration: KaMotion.duration(context, KaMotion.slow),
                          curve: ka.tokens.motion.glide,
                          left:
                              slot * s.selectedIndex +
                              slot / 2 -
                              KaRules.dot / 2,
                          top: KaSpace.s + 2,
                          width: KaRules.dot,
                          height: KaRules.dot,
                          child: const KaPivotDot(),
                        ),
                        Row(
                          children: [
                            for (final (i, item) in s.items.indexed)
                              Expanded(
                                child: s.tab(
                                  i,
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: KaSpace.l + 2,
                                      left: KaSpace.xs,
                                      right: KaSpace.xs,
                                    ),
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: AnimatedDefaultTextStyle(
                                          duration: KaMotion.duration(
                                            context,
                                            KaMotion.quick,
                                          ),
                                          style: ka.smallCaps(
                                            size: 15,
                                            weight: i == s.selectedIndex
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: i == s.selectedIndex
                                                ? ka.ink
                                                : ka.inkMuted,
                                          ),
                                          child: Text(
                                            context.labelCase(item.label),
                                            maxLines: 1,
                                            textScaler: s.textScale,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---- Page -----------------------------------------------------------------------

  @override
  Widget pageTitle(BuildContext context, KaPageTitleSpec s) {
    final ka = KaTheme.of(context);
    final style = ka
        .display(size: 38, weight: FontWeight.w500)
        .copyWith(letterSpacing: -0.9, height: 1.05);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Text(s.title, style: style),
              const Padding(
                padding: EdgeInsets.only(left: 3, bottom: 10),
                child: KaPivotDot(size: 8),
              ),
            ],
          ),
        ),
        if (s.intro != null && s.intro!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: KaSpace.s, right: KaSpace.s),
            child: Text(
              s.intro!,
              style: ka.serif(
                size: 15.5,
                color: ka.inkMuted,
                style: FontStyle.italic,
              ),
            ),
          ),
        if (s.rule)
          const Padding(
            padding: EdgeInsets.only(top: KaSpace.l, bottom: KaSpace.xs),
            child: KaRule.double(),
          ),
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    // The bar is the page itself, cut off by a rule: paper (or ink) with
    // its grain, not frosted glass.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: ka.hairline, width: KaRules.rule),
        ),
      ),
      child: const KaPaper(vignette: false, child: SizedBox.expand()),
    );
  }

  @override
  Widget sectionHeader(BuildContext context, KaSectionHeaderSpec s) {
    final ka = KaTheme.of(context);
    final action = s.action;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          flex: 6,
          child: KaHeading(
            s.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ka
                .display(size: 22, weight: FontWeight.w500)
                .copyWith(height: 1.15),
          ),
        ),
        const SizedBox(width: KaSpace.m),
        const Expanded(flex: 2, child: KaRule.hairline()),
        if (s.detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(s.detail!, style: ka.tabular(ka.marginNote)),
        ],
        if (action != null && s.actionLabel != null) ...[
          const SizedBox(width: KaSpace.s),
          action(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const KaPivotDot(size: 6),
                  const SizedBox(width: KaSpace.xs + 2),
                  Text(
                    context.labelCase(s.actionLabel!),
                    style: ka.smallCaps(size: 13, color: ka.ink),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  // ---- Structure -----------------------------------------------------------------

  @override
  Widget rule(BuildContext context, KaRuleSpec s) {
    final ka = KaTheme.of(context);
    final isDouble = s.kind == KaRuleKind.double;
    final isDot = s.kind == KaRuleKind.dotted;
    final weight =
        s.weight ??
        switch (s.kind) {
          KaRuleKind.section => KaRules.rule,
          KaRuleKind.double => KaRules.heavy,
          _ => KaRules.hairline,
        };
    final c =
        s.color ??
        (weight >= KaRules.rule ? ka.ink.withValues(alpha: 0.85) : ka.hairline);
    final height = isDouble
        ? weight + KaRules.doubleGap + KaRules.hairline
        : isDot
        ? KaRules.dot
        : weight;
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: s.indent, end: s.endIndent),
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _RulePainter(
              color: c,
              weight: weight,
              isDouble: isDouble,
              dot: isDot ? ka.accent : null,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget group(BuildContext context, KaGroupSpec s) {
    final ka = KaTheme.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < s.children.length; i++) {
      rows.add(s.children[i]);
      if (i < s.children.length - 1) {
        rows.add(KaRule.hairline(indent: s.dividerIndent));
      }
    }
    return Padding(
      padding: s.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.header != null)
            Padding(
              padding: const EdgeInsets.only(bottom: KaSpace.s),
              child: KaSmallCaps(s.header!, header: true, color: ka.inkMuted),
            ),
          KaRule.section(
            color: ka.ink.withValues(alpha: ka.isDark ? 0.5 : 0.7),
          ),
          ...rows,
          const KaRule.hairline(),
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: KaSpace.s),
              child: Text(
                s.footer!,
                style: ka.marginNote.copyWith(fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget listRow(BuildContext context, KaListRowSpec s) {
    final ka = KaTheme.of(context);
    final sub = s.subtitle;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KaSpace.m - 1),
        child: Row(
          children: [
            if (s.leading != null) ...[
              s.leading!,
              const SizedBox(width: KaSpace.l),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.title,
                    style: ka.ui(
                      size: 16,
                      weight: FontWeight.w500,
                      color: s.destructive ? ka.accent : ka.ink,
                    ),
                  ),
                  if (sub != null && sub.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: KaSpace.xxs),
                      child: Text(
                        sub,
                        style: ka
                            .ui(size: 13, color: ka.inkMuted)
                            .copyWith(height: 1.35),
                      ),
                    ),
                ],
              ),
            ),
            if (s.value != null) ...[
              const SizedBox(width: KaSpace.m),
              Text(
                s.value!,
                style: ka.serif(
                  size: 15,
                  color: ka.inkMuted,
                  style: FontStyle.italic,
                ),
              ),
            ],
            if (s.trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              s.trailing!,
            ],
            if (s.chevron) ...[
              const SizedBox(width: KaSpace.s),
              Icon(context.icons.chevronRight, size: 14, color: ka.inkMuted),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s) {
    // A plain glyph in ink, its category colour kept as a small pigment
    // dot at its foot: a list reads like a table of contents.
    final ka = KaTheme.of(context);
    return SizedBox.square(
      dimension: s.size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (s.mark != null)
            s.mark!(ka.ink, s.size * 0.74)
          else
            Icon(s.icon, size: s.size * 0.7, color: ka.ink),
          Positioned(
            right: s.size * 0.02,
            bottom: s.size * 0.04,
            child: KaPivotDot(size: s.size * 0.2, color: s.color),
          ),
        ],
      ),
    );
  }

  @override
  Widget panel(BuildContext context, KaPanelSpec s) {
    final ka = KaTheme.of(context);
    final chosen = s.selected ?? false;
    final choice = s.selected != null;
    final ink = ka.ink.withValues(alpha: ka.isDark ? 0.55 : 0.75);
    final top = choice && !chosen
        ? KaRule.hairline(color: ka.hairline)
        : chosen
        ? KaRule.double(color: ka.ink)
        : KaRule.section(color: ink);
    final head = s.eyebrow == null && s.mark == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.m),
            child: Row(
              children: [
                if (choice) ...[
                  KaPivotDot(
                    size: KaRules.dot,
                    hollow: !chosen,
                    color: chosen ? (s.accent ?? ka.accent) : ka.inkFaint,
                  ),
                  const SizedBox(width: KaSpace.s),
                ],
                if (s.eyebrow != null)
                  Expanded(
                    child: KaSmallCaps(
                      s.eyebrow!,
                      color: chosen || !choice ? ka.ink : ka.inkMuted,
                      maxLines: 1,
                    ),
                  )
                else
                  const Spacer(),
                ?s.mark,
              ],
            ),
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        ?head,
        Padding(padding: s.padding, child: s.child),
        const KaRule.hairline(),
      ],
    );
  }

  @override
  Widget heroPanel(BuildContext context, KaHeroPanelSpec s) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.eyebrow != null) ...[
          KaSmallCaps(s.eyebrow!, dot: true, color: ka.ink),
          const SizedBox(height: KaSpace.m),
          const KaRule.section(),
          const SizedBox(height: KaSpace.xl + 2),
        ],
        s.child,
      ],
    );
  }

  @override
  Widget figureRow(BuildContext context, KaFigureRowSpec s) {
    final ka = KaTheme.of(context);
    final children = <Widget>[];
    for (final (i, f) in s.figures.indexed) {
      if (i > 0) {
        children.add(
          Container(
            width: KaRules.hairline,
            margin: const EdgeInsets.symmetric(horizontal: KaSpace.m),
            color: ka.hairline,
          ),
        );
      }
      children.add(Expanded(child: f));
    }
    return Padding(
      padding: s.padding,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget band(BuildContext context, KaBandSpec s) {
    final ka = KaTheme.of(context);
    final side = BorderSide(
      color: s.ruleColor ?? ka.ink.withValues(alpha: ka.isDark ? 0.28 : 0.32),
      width: KaRules.hairline,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.color ?? ka.canvas,
        border: s.edge == KaBandEdge.top
            ? Border(top: side)
            : Border(bottom: side),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  // ---- Controls ---------------------------------------------------------------------

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) =>
      style == KaButtonStyle.primary || style == KaButtonStyle.ink
      ? (scale: 0.97, opacity: 0.88)
      : (scale: 0.98, opacity: 0.6);

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final Color fg = switch (s.style) {
      KaButtonStyle.primary || KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal ||
      KaButtonStyle.plain => s.destructive ? ka.accent : ka.ink,
    };
    final h = s.large ? 54.0 : 46.0;
    final leading = s.leading?.call(fg, s.large ? 19 : 17);
    final dotFirst =
        s.style == KaButtonStyle.primary || s.style == KaButtonStyle.plain;
    final content = Row(
      mainAxisSize: s.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (dotFirst && leading == null) ...[
          KaPivotDot(
            size: 7,
            hollow: s.style == KaButtonStyle.plain && !s.destructive,
          ),
          const SizedBox(width: KaSpace.s + 2),
        ],
        if (leading != null) ...[leading, const SizedBox(width: KaSpace.s + 1)],
        Flexible(
          child: Text(
            s.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka
                .ui(
                  size: s.large ? 16.5 : 15,
                  weight: FontWeight.w600,
                  color: fg,
                )
                .copyWith(letterSpacing: 0.15, decoration: TextDecoration.none),
          ),
        ),
      ],
    );
    final Decoration? decoration = switch (s.style) {
      KaButtonStyle.primary || KaButtonStyle.ink => BoxDecoration(
        color: ka.ink,
        borderRadius: BorderRadius.circular(KaRadius.button),
      ),
      KaButtonStyle.tonal => BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(
          color: s.destructive ? ka.accent : ka.ink.withValues(alpha: 0.75),
          width: KaRules.rule,
        ),
      ),
      KaButtonStyle.plain => null,
    };
    final plain = s.style == KaButtonStyle.plain;
    return Container(
      height: plain ? null : h,
      constraints: plain ? const BoxConstraints(minHeight: 44) : null,
      padding: EdgeInsets.symmetric(
        horizontal: plain
            ? KaSpace.xs
            : (s.large ? KaSpace.xxl + 2 : KaSpace.xl),
      ),
      decoration: decoration,
      child: content,
    );
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final fg = s.color ?? ka.ink;
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    return SizedBox(
      width: s.target,
      height: s.target,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: s.size,
            height: s.size,
            decoration: BoxDecoration(
              color: s.background,
              shape: BoxShape.circle,
              border: s.filled && s.background == null
                  ? Border.all(
                      color: ka.ink.withValues(alpha: 0.28),
                      width: KaRules.hairline,
                    )
                  : null,
            ),
            alignment: Alignment.center,
            child: s.glyph(shown, s.iconSize),
          ),
          if (s.selected)
            Positioned(
              bottom: (s.target - s.size) / 2 - 1,
              child: const KaPivotDot(size: 5),
            ),
        ],
      ),
    );
  }

  @override
  Widget closeButton(BuildContext context, KaCloseButtonSpec s) {
    final ka = KaTheme.of(context);
    final ink = s.color ?? ka.ink;
    return Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (s.word != null) ...[
          const SizedBox(width: KaSpace.s),
          KaSmallCaps(s.word!, color: ink, maxLines: 1),
          const SizedBox(width: KaSpace.s),
        ],
        s.mark(ink, s.size),
        if (s.word != null) const SizedBox(width: KaSpace.s),
      ],
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final segW = c.maxWidth / s.labels.length;
        return SizedBox(
          height: s.target + KaRules.dot,
          child: Stack(
            children: [
              const Positioned(
                left: 0,
                right: 0,
                bottom: KaRules.dot / 2,
                child: KaRule.hairline(),
              ),
              AnimatedPositioned(
                duration: KaMotion.duration(context, KaMotion.slow),
                curve: ka.tokens.motion.glide,
                left: segW * s.index + segW / 2 - KaRules.dot / 2,
                bottom: 0,
                width: KaRules.dot,
                height: KaRules.dot,
                child: const KaPivotDot(),
              ),
              Positioned.fill(
                bottom: KaRules.dot,
                child: Row(
                  children: [
                    for (final (i, label) in s.labels.indexed)
                      Expanded(
                        child: s.segment(
                          i,
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: KaSpace.xs + 2,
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
                                        ? FontWeight.w700
                                        : FontWeight.w500,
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
          ),
        );
      },
    );
  }

  @override
  Widget switchFace(BuildContext context, KaSwitchSpec s) {
    final ka = KaTheme.of(context);
    final t = s.t.clamp(0.0, 1.0);
    const w = 48.0, h = 28.0, pad = 5.0;
    const knob = h - pad * 2;
    final knobW = knob + (s.held ? 5 : 0);
    final x = pad + (w - pad * 2 - knobW) * s.t;
    final fill = Color.lerp(ka.ink.withValues(alpha: 0), ka.ink, t)!;
    final edge = Color.lerp(ka.inkMuted, ka.ink, t)!;
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                border: Border.all(color: edge, width: KaRules.rule * 1.2),
                borderRadius: BorderRadius.circular(h / 2),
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
                color: t > 0.5 ? ka.accent : null,
                border: t > 0.5
                    ? null
                    : Border.all(color: ka.inkMuted, width: 1.4),
                borderRadius: BorderRadius.circular(knob / 2),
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
      spacing: KaSpace.l,
      children: [
        for (final (i, label) in s.labels.indexed)
          s.option(
            i,
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.target),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  KaPivotDot(
                    size: KaRules.dot - 1,
                    hollow: i != s.index,
                    color: i == s.index ? ka.accent : ka.inkFaint,
                  ),
                  const SizedBox(width: KaSpace.s),
                  Text(
                    context.labelCase(label),
                    style: ka.smallCaps(
                      size: 13,
                      color: i == s.index ? ka.ink : ka.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget choiceFrame(BuildContext context, KaChoiceFrameSpec s) {
    final ka = KaTheme.of(context);
    final frame = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(
          color: s.selected ? ka.ink : ka.hairline,
          width: s.selected ? KaRules.rule + 0.4 : KaRules.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KaRadius.button),
        child: Padding(padding: s.padding, child: s.child),
      ),
    );
    final framed = s.badge == null
        ? frame
        : Stack(
            fit: StackFit.passthrough,
            children: [
              frame,
              Positioned(top: KaSpace.xs, right: KaSpace.xs, child: s.badge!),
            ],
          );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        framed,
        if (s.label != null) ...[
          const SizedBox(height: KaSpace.xs + 1),
          // Large text: the name shrinks to fit the tile, never "…".
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              s.label!,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: ka.ui(
                size: 12,
                weight: s.selected ? FontWeight.w700 : FontWeight.w500,
                color: s.selected ? ka.ink : ka.inkMuted,
              ),
            ),
          ),
        ],
        const SizedBox(height: KaSpace.xxs + 1),
        Center(
          child: KaPivotDot(
            size: 5,
            color: s.selected ? null : Colors.transparent,
          ),
        ),
      ],
    );
  }

  @override
  Widget tag(BuildContext context, KaTagSpec s) {
    final ka = KaTheme.of(context);
    final (Color bg, Color fg) = switch (s.tone) {
      KaTagTone.accent => (Colors.transparent, ka.accent),
      KaTagTone.neutral => (Colors.transparent, ka.inkMuted),
      KaTagTone.onArt => (ka.accentFill, Colors.white),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.55),
        Colors.white,
      ),
    };
    final onArt = s.tone == KaTagTone.onArt || s.tone == KaTagTone.onArtQuiet;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: onArt ? 6 : 0, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KaRadius.button / 1.5),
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
              style: ka.smallCaps(size: 12, color: fg, weight: FontWeight.w700),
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const KaPivotDot(size: KaRules.dot - 1),
          const SizedBox(width: KaSpace.xs + 2),
          Text(
            context.labelCase(s.label),
            style: ka.smallCaps(size: 13, color: s.color ?? ka.ink),
          ),
        ],
      ),
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final size = s.large ? 20.0 : 17.0;
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      constraints: BoxConstraints(minHeight: s.minHeight),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: s.active ? ka.ink : ka.hairline,
            width: s.active ? KaRules.rule : KaRules.rule * 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: KaMotion.duration(context, KaMotion.quick),
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: KaPivotDot(
              key: ValueKey(s.active),
              size: s.large ? 9 : 8,
              hollow: !s.active,
              color: s.active ? ka.accent : ka.inkMuted,
            ),
          ),
          const SizedBox(width: KaSpace.m),
          Expanded(
            child: s.input(
              ka.serif(size: size),
              ka.serif(size: size, color: ka.inkMuted, style: FontStyle.italic),
            ),
          ),
          s.trailing,
        ],
      ),
    );
  }

  @override
  InputDecoration fieldDecoration(KaTheme ka, KaFieldSpec s) {
    UnderlineInputBorder line(Color c, double w) => UnderlineInputBorder(
      borderRadius: BorderRadius.zero,
      borderSide: BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: s.hint,
      hintMaxLines: s.hintMaxLines,
      hintStyle: ka.serif(
        size: 16,
        color: ka.inkFaint,
        style: FontStyle.italic,
      ),
      prefixText: s.prefixText,
      prefixStyle: ka.serif(size: 16, color: ka.inkMuted),
      suffixIcon: s.suffix,
      errorText: s.errorText,
      errorStyle: ka.marginNote.copyWith(color: ka.accent, fontSize: 13),
      counterText: s.counterText,
      counterStyle: ka.tabular(ka.marginNoteSmall),
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: KaSpace.m),
      border: line(ka.hairline, KaRules.hairline),
      enabledBorder: line(ka.inkFaint.withValues(alpha: 0.6), KaRules.hairline),
      focusedBorder: line(ka.ink, KaRules.rule),
      errorBorder: line(ka.accent, KaRules.hairline),
      focusedErrorBorder: line(ka.accent, KaRules.rule),
    );
  }

  @override
  TextStyle fieldText(KaTheme ka) => ka.serif(size: 16.5);

  // ---- Overlays ---------------------------------------------------------------------

  /// How far the deckle reaches into the sheet.
  static const double deckleDepth = 3;

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final paper = s.color ?? ka.surfaceRaised;
    final body = KaPaper(
      color: paper,
      vignette: false,
      child: KaLayerScope(layer: KaLayer.raised, child: s.child),
    );
    if (s.floating) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(KaRadius.xs),
        child: body,
      );
    }
    return CustomPaint(
      painter: _DeckleShadowPainter(dark: ka.isDark),
      child: ClipPath(clipper: const _DeckleClipper(), child: body),
    );
  }

  @override
  Widget grabber(BuildContext context) {
    final ka = KaTheme.of(context);
    final c = ka.inkFaint.withValues(alpha: 0.75);
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(top: KaSpace.m + 2, bottom: KaSpace.s),
        child: SizedBox(
          width: 34,
          child: Column(
            children: [
              Container(height: 1, color: c),
              const SizedBox(height: 2.5),
              Container(height: 1, color: c),
            ],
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
                        padding: const EdgeInsets.only(bottom: KaSpace.xs),
                        child: KaSmallCaps(s.eyebrow!, size: 12, maxLines: 1),
                      ),
                    KaHeading(
                      s.title,
                      style: ka
                          .display(size: 23, weight: FontWeight.w500)
                          .copyWith(height: 1.15),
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
              KaSpace.m,
              s.padding.left,
              KaSpace.xs,
            ),
            child: const KaRule.section(),
          ),
      ],
    );
  }

  @override
  Widget popover(BuildContext context, KaPopoverSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.xs),
        boxShadow: KaShadows.of(ka, KaElevation.overlay),
      ),
      child: sheet(
        context,
        KaSheetSpec(
          floating: true,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(padding: s.padding, child: s.child),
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
            SizedBox(
              width: KaSpace.l,
              child: s.selected
                  ? const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: KaPivotDot(size: KaRules.dot - 1),
                    )
                  : null,
            ),
            Expanded(
              child: Text(
                s.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ka
                    .serif(size: 16, color: color)
                    .copyWith(
                      fontWeight: s.selected
                          ? FontWeight.w600
                          : FontWeight.w400,
                      height: 1.25,
                    ),
              ),
            ),
            if (s.trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              s.trailing!,
            ] else if (s.icon != null) ...[
              const SizedBox(width: KaSpace.m),
              Icon(
                s.icon,
                size: 18,
                color: s.destructive ? color : ka.inkMuted,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) => section
      ? const Padding(
          padding: EdgeInsets.symmetric(
            horizontal: KaSpace.l,
            vertical: KaSpace.xs,
          ),
          child: KaRule.section(),
        )
      : const KaRule.hairline(indent: KaSpace.l, endIndent: KaSpace.l);

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.color ?? ka.surfaceRaised,
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(color: ka.hairline, width: KaRules.hairline),
        boxShadow: KaShadows.float(ka),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.xs),
        boxShadow: KaShadows.float(ka),
      ),
      child: sheet(
        context,
        KaSheetSpec(
          floating: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KaSpace.xxl,
              KaSpace.l,
              KaSpace.xxl,
              KaSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.icon != null) ...[
                  Icon(s.icon, size: 26, color: ka.accent),
                  const SizedBox(height: KaSpace.m),
                ],
                KaHeading(
                  s.title,
                  textAlign: TextAlign.center,
                  style: ka.display(size: 22).copyWith(height: 1.2),
                ),
                const SizedBox(height: KaSpace.m),
                const KaRule.hairline(),
                const SizedBox(height: KaSpace.m),
                s.body,
                const SizedBox(height: 22),
                s.actions,
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Feedback -------------------------------------------------------------------------

  @override
  Widget progress(BuildContext context, KaProgressSpec s) {
    final ka = KaTheme.of(context);
    final line =
        s.color ?? (s.onArt ? Colors.white.withValues(alpha: 0.92) : ka.ink);
    final t =
        s.track ??
        (s.onArt ? Colors.black.withValues(alpha: 0.38) : ka.hairline);
    return ExcludeSemantics(
      child: SizedBox(
        height: s.dot,
        width: double.infinity,
        child: CustomPaint(
          painter: _DotProgressPainter(
            value: s.value.clamp(0.0, 1.0),
            line: line,
            track: t,
            dotColor: ka.accent,
            thickness: s.thickness,
            dot: s.dot,
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
        ),
      ),
    );
  }

  @override
  Widget emptyState(BuildContext context, KaEmptyStateSpec s) {
    final ka = KaTheme.of(context);
    final ring = s.compact ? 52.0 : 68.0;
    final Widget? top =
        s.art ??
        (s.icon == null
            ? null
            : SizedBox(
                width: ring + KaSpace.s,
                height: ring,
                child: Stack(
                  children: [
                    Container(
                      width: ring,
                      height: ring,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ka.ink.withValues(alpha: 0.6),
                          width: KaRules.rule,
                        ),
                      ),
                      child: Icon(
                        s.icon,
                        size: s.compact ? 22 : 28,
                        color: ka.ink,
                      ),
                    ),
                    const Positioned(
                      right: 0,
                      bottom: KaSpace.xs,
                      child: KaPivotDot(size: 9),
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
            style: s.compact
                ? ka
                      .display(size: 22, weight: FontWeight.w500)
                      .copyWith(height: 1.2)
                : ka
                      .display(size: 28, weight: FontWeight.w500)
                      .copyWith(height: 1.12),
          ),
          if (s.message != null && s.message!.trim().isNotEmpty) ...[
            const SizedBox(height: KaSpace.s + 2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                s.message!,
                textAlign: TextAlign.center,
                style: ka.serif(
                  size: 16,
                  color: ka.inkMuted,
                  style: FontStyle.italic,
                ),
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

class _RulePainter extends CustomPainter {
  _RulePainter({
    required this.color,
    required this.weight,
    required this.isDouble,
    required this.dot,
    required this.rtl,
  });

  final Color color;
  final double weight;
  final bool isDouble;
  final Color? dot;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    if (dot != null) {
      final r = KaRules.dot / 2;
      final y = size.height / 2;
      final end = rtl ? r : size.width - r;
      canvas.drawRect(
        Rect.fromLTRB(
          rtl ? r * 2 + 3 : 0,
          y - weight / 2,
          rtl ? size.width : size.width - r * 2 - 3,
          y + weight / 2,
        ),
        p,
      );
      canvas.drawCircle(Offset(end, y), r, Paint()..color = dot!);
      return;
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, weight), p);
    if (isDouble) {
      canvas.drawRect(
        Rect.fromLTWH(
          0,
          weight + KaRules.doubleGap,
          size.width,
          KaRules.hairline,
        ),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_RulePainter old) =>
      old.color != color ||
      old.weight != weight ||
      old.isDouble != isDouble ||
      old.dot != dot ||
      old.rtl != rtl;
}

class _DotProgressPainter extends CustomPainter {
  _DotProgressPainter({
    required this.value,
    required this.line,
    required this.track,
    required this.dotColor,
    required this.thickness,
    required this.dot,
    required this.rtl,
  });

  final double value;
  final Color line;
  final Color track;
  final Color dotColor;
  final double thickness;
  final double dot;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final r = dot / 2;
    final y = size.height / 2;
    final usable = math.max(0.0, size.width - dot);
    double x(double f) => rtl ? size.width - r - usable * f : r + usable * f;
    final half = thickness / 2;
    canvas.drawRect(
      Rect.fromLTRB(0, y - half * 0.6, size.width, y + half * 0.6),
      Paint()..color = track,
    );
    final at = x(value);
    canvas.drawRect(
      Rect.fromLTRB(
        math.min(x(0) - r, at),
        y - half,
        math.max(x(0) - r, at),
        y + half,
      ),
      Paint()..color = line,
    );
    canvas.drawCircle(Offset(at, y), r, Paint()..color = dotColor);
  }

  @override
  bool shouldRepaint(_DotProgressPainter old) =>
      old.value != value ||
      old.line != line ||
      old.track != track ||
      old.dotColor != dotColor ||
      old.thickness != thickness ||
      old.dot != dot ||
      old.rtl != rtl;
}

/// A torn (deckled) top edge: an uneven line a few points deep, the same
/// for every sheet (a fixed seed), with square shoulders.
class _DeckleClipper extends CustomClipper<Path> {
  const _DeckleClipper();

  static List<double>? _profile;

  /// The edge's offsets for each 3pt step, made once.
  static List<double> get profile => _profile ??= () {
    var seed = 20261212;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    final out = <double>[];
    var v = 0.5;
    for (var i = 0; i < 600; i++) {
      // A wandering walk, pulled back toward the middle: fibres, not teeth.
      v = (v * 0.6 + next() * 0.4).clamp(0.0, 1.0);
      out.add(v);
    }
    return out;
  }();

  @override
  Path getClip(Size size) {
    const step = 3.0;
    const depth = LetterpressSkin.deckleDepth;
    final p = profile;
    final path = Path()..moveTo(0, size.height);
    path.lineTo(0, depth * p[0]);
    var i = 1;
    for (var x = step; x < size.width; x += step, i++) {
      path.lineTo(x, depth * p[i % p.length]);
    }
    path
      ..lineTo(size.width, depth * p[i % p.length])
      ..lineTo(size.width, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(_DeckleClipper oldClipper) => false;
}

/// A soft shadow along the sheet's top edge, so the paper lifts off the
/// dimmed page.
class _DeckleShadowPainter extends CustomPainter {
  _DeckleShadowPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, LetterpressSkin.deckleDepth, size.width, 24);
    canvas.drawRect(
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.5 : 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
  }

  @override
  bool shouldRepaint(_DeckleShadowPainter old) => old.dark != dark;
}
