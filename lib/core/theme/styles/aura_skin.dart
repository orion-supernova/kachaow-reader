import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/ka_paper.dart';
import '../app_icons.dart';
import '../ka_skin.dart';
import '../ka_style.dart';
import '../ka_theme.dart';
import '../ka_tokens.dart';
import 'aura/aura_glass.dart';
import 'aura/orb_rail.dart';
import 'base_skin.dart';

/// Aura's faces: glass, frost and light (see `aura.dart` and
/// `docs/app-styles.md` § Aura).
///
/// Signature faces: the orb rail ([navBar]), the aurora behind page titles
/// ([pageBackground]), the stage lit from inside by the book's cover
/// ([heroPanel]), painted-glass cards ([group], [panel], [figureRow]),
/// frosted chrome ([sheet], [pageBar], [band], [popover], [dialogCard]),
/// the glowing capsule ([button]) and lit selections (segmented thumb,
/// switch, choices, progress with a point of light at its head).
class AuraSkin extends KaBaseSkin {
  const AuraSkin();

  // ---- Navigation -------------------------------------------------------------

  static const double _orb = 64;
  static const double _gap = 14;

  double _orbD(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _orb + (scale - 1) * 16;
  }

  @override
  double navBarExtent(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return math.max(0, dockLift(context) + _orbD(context) + KaSpace.s - inset);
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
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: AuraOrbRail(spec: s, orb: _orbD(context), gap: _gap),
        ),
      ),
    );
  }

  // ---- Page -----------------------------------------------------------------------

  @override
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s) {
    final ka = KaTheme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    const glowHeight = 440.0;
    final strength = (ka.isDark ? 0.3 : 0.2) * ka.tokens.depth.lamplight;
    return Stack(
      children: [
        const Positioned.fill(child: KaPaper()),
        if (strength > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: top + glowHeight,
            child: ValueListenableBuilder<double>(
              valueListenable: s.scroll,
              builder: (context, o, child) {
                final d = o.clamp(0.0, glowHeight);
                return Opacity(
                  opacity: 1 - d / glowHeight,
                  child: Transform.translate(
                    offset: Offset(0, -d * 0.3),
                    child: child,
                  ),
                );
              },
              child: AuraAurora(
                tone: s.ambient,
                scroll: s.scroll,
                height: glowHeight,
                strength: strength,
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
          letterSpacing: -0.5 * ka.tokens.type.displayTracking,
          height: 1.05,
        );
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
                padding: EdgeInsets.only(left: 5, bottom: 10),
                child: AuraLightPoint(size: 7),
              ),
            ],
          ),
        ),
        if (s.intro != null && s.intro!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: KaSpace.s, right: KaSpace.s),
            child: Text(
              s.intro!,
              style: ka
                  .ui(size: 15.5, color: ka.inkMuted)
                  .copyWith(height: 1.45),
            ),
          ),
        if (s.rule) const SizedBox(height: KaSpace.l),
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    return AuraFrost(
      tint: AuraGlass.frost(ka, base: ka.canvas, opacity: 0.72),
      rim: false,
      child: const _FrostEdge(
        edge: KaBandEdge.bottom,
        child: SizedBox.expand(),
      ),
    );
  }

  // ---- Structure -----------------------------------------------------------------

  @override
  Widget group(BuildContext context, KaGroupSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: s.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.m,
                0,
                KaSpace.m,
                KaSpace.s,
              ),
              child: Semantics(
                header: true,
                child: Text(context.labelCase(s.header!), style: ka.label()),
              ),
            ),
          if (s.children.isNotEmpty)
            AuraGlassBox(
              radius: ka.tokens.shape.card,
              padding: const EdgeInsets.symmetric(
                horizontal: KaSpace.l + 2,
                vertical: KaSpace.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: s.children,
              ),
            ),
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.m,
                KaSpace.s,
                KaSpace.m,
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
    return SizedBox(
      width: s.size,
      height: s.size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.3, -0.5),
            radius: 0.95,
            colors: [
              s.color.withValues(alpha: ka.isDark ? 0.34 : 0.22),
              s.color.withValues(alpha: ka.isDark ? 0.16 : 0.1),
            ],
          ),
        ),
        child: CustomPaint(
          foregroundPainter: AuraRimPainter(
            dark: ka.isDark,
            radius: s.size / 2,
            circle: true,
          ),
          child: Center(
            child: s.mark != null
                ? s.mark!(s.color, s.size * 0.64)
                : Icon(s.icon, size: s.size * 0.56, color: s.color),
          ),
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
            padding: const EdgeInsets.only(top: KaSpace.l + 2),
            child: Row(
              children: [
                if (choice) ...[
                  _LightRadio(on: chosen, color: accent),
                  const SizedBox(width: KaSpace.s + 2),
                ],
                if (s.eyebrow != null)
                  Expanded(
                    child: Text(
                      context.labelCase(s.eyebrow!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.label(
                        color: chosen || !choice ? ka.ink : ka.inkMuted,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                ?s.mark,
              ],
            ),
          );
    return AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.quick),
      child: AuraGlassBox(
        key: ValueKey(chosen),
        radius: ka.tokens.shape.card,
        tint: chosen ? accent : null,
        tintAmount: chosen ? (ka.isDark ? 0.1 : 0.06) : 0,
        ring: chosen ? accent : null,
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.l + 4),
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
    final raw = s.tone ?? ka.accent;
    final tone = AuraGlass.glowTone(raw, ka);
    final companion = AuraGlass.glowTone(AuraGlass.companion(raw), ka);
    final radius = ka.tokens.shape.card + 4;
    final r = BorderRadius.circular(radius);
    final raised = KaLayerScope.of(context) == KaLayer.raised;
    // An opaque pane (the halo beneath must not show through), lit from
    // inside by the cover's light.
    final base = ka.isDark
        ? Color.alphaBlend(Colors.white.withValues(alpha: 0.05), ka.canvas)
        : Color.alphaBlend(Colors.white.withValues(alpha: 0.7), ka.canvas);
    final depth = ka.tokens.depth.shadow;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        color: base,
        boxShadow: raised
            ? null
            : [
                if (!ka.isDark) ...KaShadows.soft(ka),
                // The book's light, spilling out under the glass.
                BoxShadow(
                  color: tone.withValues(
                    alpha: (ka.isDark ? 0.3 : 0.22) * depth,
                  ),
                  blurRadius: 48,
                  spreadRadius: -6,
                  offset: const Offset(-8, 18),
                ),
                BoxShadow(
                  color: companion.withValues(
                    alpha: (ka.isDark ? 0.22 : 0.16) * depth,
                  ),
                  blurRadius: 48,
                  spreadRadius: -8,
                  offset: const Offset(14, 22),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: r,
        child: CustomPaint(
          painter: AuraLightPainter(
            tone: tone,
            companion: companion,
            strength: ka.isDark ? 0.58 : 0.4,
            a: const Alignment(-0.95, -0.9),
            b: const Alignment(1.05, 0.95),
            reach: 0.78,
          ),
          foregroundPainter: AuraRimPainter(dark: ka.isDark, radius: radius),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KaSpace.xl + 2,
              KaSpace.xl + 2,
              KaSpace.xl + 2,
              KaSpace.xl + 4,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.eyebrow != null) ...[
                  Row(
                    children: [
                      AuraLightPoint(size: 7, color: tone),
                      const SizedBox(width: KaSpace.s + 2),
                      Flexible(
                        child: Text(
                          context.labelCase(s.eyebrow!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.label(color: ka.ink),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: KaSpace.l + 2),
                ],
                s.child,
              ],
            ),
          ),
        ),
      ),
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
              if (i > 0) const SizedBox(width: KaSpace.s + 2),
              Expanded(
                child: AuraGlassBox(
                  radius: ka.tokens.shape.card - 6,
                  padding: const EdgeInsets.all(KaSpace.l),
                  child: f,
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
    final content = _FrostEdge(
      edge: s.edge,
      child: Padding(padding: s.padding, child: s.child),
    );
    // A see-through band means its owner supplies the material (a paper
    // laid under it): keep it as given, just the glass edge.
    if (base.a < 1) {
      return DecoratedBox(
        decoration: BoxDecoration(color: base),
        child: content,
      );
    }
    return AuraFrost(
      tint: base.withValues(alpha: 0.78),
      rim: false,
      child: content,
    );
  }

  // ---- Controls ---------------------------------------------------------------------

  @override
  KaPressFeel tabPress(KaTheme ka) => (scale: 1, opacity: 0.7);

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) => switch (style) {
    // The light dims under the finger; nothing sinks. The primary's glow
    // dims by itself ([KaButtonSpec.pressed], see [button]).
    KaButtonStyle.primary => (scale: 1, opacity: 1),
    KaButtonStyle.ink => (scale: 1, opacity: 0.74),
    KaButtonStyle.tonal => (scale: 1, opacity: 0.68),
    KaButtonStyle.plain => (scale: 1, opacity: 0.55),
  };

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final h = s.large ? 54.0 : 48.0;
    final radius = h / 2;
    final r = BorderRadius.circular(radius);
    final Color fg = switch (s.style) {
      KaButtonStyle.primary => Colors.white,
      KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal ||
      KaButtonStyle.plain => s.destructive ? ka.accent : ka.ink,
    };
    final plain = s.style == KaButtonStyle.plain;
    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: plain
            ? KaSpace.s
            : (s.large ? KaSpace.xxl + 4 : KaSpace.xl + 2),
      ),
      child: Row(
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
                    weight: FontWeight.w600,
                    color: fg,
                  )
                  .copyWith(
                    letterSpacing: 0.15,
                    decoration: TextDecoration.none,
                  ),
            ),
          ),
        ],
      ),
    );
    if (plain) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: KaSpace.huge + KaSpace.xs),
        child: Center(widthFactor: 1, heightFactor: 1, child: content),
      );
    }
    switch (s.style) {
      case KaButtonStyle.primary:
        final glow = AuraGlass.glowTone(ka.accent, ka);
        // Under a finger the glow dims to a quarter; the capsule stays.
        final depth = ka.tokens.depth.shadow * (1 - 0.75 * s.pressed);
        return Container(
          height: h,
          decoration: BoxDecoration(
            borderRadius: r,
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              // Never lighter than accentFill under the words, so white
              // keeps 4.5:1 on the whole capsule.
              colors: [
                ka.accentFill,
                Color.lerp(ka.accentFill, Colors.black, 0.16)!,
              ],
            ),
            boxShadow: s.enabled
                ? [
                    BoxShadow(
                      color: glow.withValues(
                        alpha: (ka.isDark ? 0.55 : 0.42) * depth,
                      ),
                      blurRadius: 26,
                      offset: const Offset(0, 8),
                    ),
                    BoxShadow(
                      color: glow.withValues(alpha: 0.3 * depth),
                      blurRadius: 8,
                      spreadRadius: -2,
                    ),
                  ]
                : null,
          ),
          child: CustomPaint(
            foregroundPainter: _CapsuleSheenPainter(radius: radius),
            child: content,
          ),
        );
      case KaButtonStyle.ink:
        return Container(
          height: h,
          decoration: BoxDecoration(
            borderRadius: r,
            color: ka.ink,
            boxShadow: s.enabled && !ka.isDark ? KaShadows.soft(ka) : null,
          ),
          child: CustomPaint(
            foregroundPainter: AuraRimPainter(dark: true, radius: radius),
            child: content,
          ),
        );
      case KaButtonStyle.tonal:
      case KaButtonStyle.plain:
        return SizedBox(
          height: h,
          child: AuraGlassBox(
            radius: radius,
            tint: s.destructive ? ka.accent : null,
            tintAmount: s.destructive ? 0.1 : 0,
            child: Center(widthFactor: 1, child: content),
          ),
        );
    }
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final fg = s.selected ? ka.accent : (s.color ?? ka.ink);
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    if (s.background == null && !s.selected && !s.filled) {
      return SizedBox(
        width: s.size,
        height: s.size,
        child: Center(child: s.glyph(shown, s.iconSize)),
      );
    }
    final Color disc =
        s.background ??
        (s.selected
            ? ka.accentSoft
            : (s.color ?? ka.ink).withValues(alpha: ka.isDark ? 0.12 : 0.07));
    return Container(
      width: s.size,
      height: s.size,
      decoration: BoxDecoration(color: disc, shape: BoxShape.circle),
      child: CustomPaint(
        foregroundPainter: AuraRimPainter(
          dark: ka.isDark || s.background != null,
          radius: s.size / 2,
          circle: true,
          ring: s.selected ? ka.accent.withValues(alpha: 0.7) : null,
        ),
        child: Center(child: s.glyph(shown, s.iconSize)),
      ),
    );
  }

  @override
  Widget closeButton(BuildContext context, KaCloseButtonSpec s) {
    final ka = KaTheme.of(context);
    final ink = s.color ?? ka.ink;
    final fill = ink.withValues(alpha: ka.isDark ? 0.12 : 0.07);
    final rim = AuraRimPainter(
      dark: ka.isDark,
      radius: 17,
      circle: s.word == null,
    );
    if (s.word != null) {
      return Container(
        height: 34,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(17),
        ),
        child: CustomPaint(
          foregroundPainter: rim,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KaSpace.m + 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  s.word!,
                  maxLines: 1,
                  style: ka.ui(size: 14, weight: FontWeight.w600, color: ink),
                ),
                const SizedBox(width: KaSpace.s),
                s.mark(ink, s.size * 0.8),
              ],
            ),
          ),
        ),
      );
    }
    final d = math.max(32.0, s.size * 2.2);
    return Container(
      width: d,
      height: d,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: CustomPaint(
        foregroundPainter: rim,
        child: Center(child: s.mark(ink, s.size * 0.8)),
      ),
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    final n = s.labels.length;
    final h = s.height + 6;
    const inset = 3.0;
    final full = math.max(h, s.target);
    final (top, bottom) = AuraGlass.wash(
      ka,
      raised: KaLayerScope.of(context) == KaLayer.raised,
    );
    final lens = ka.isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.white;
    return SizedBox(
      height: full,
      child: LayoutBuilder(
        builder: (context, c) {
          final segW = c.maxWidth / n;
          return Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: (full - h) / 2,
                height: h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(h / 2),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [bottom, top],
                    ),
                  ),
                  child: Stack(
                    children: [
                      AnimatedPositioned(
                        duration: KaMotion.duration(context, KaMotion.slow),
                        curve: ka.tokens.motion.glide,
                        left: segW * s.index + inset,
                        top: inset,
                        bottom: inset,
                        width: segW - inset * 2,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: lens,
                            borderRadius: BorderRadius.circular(h / 2),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: ka.isDark ? 0.3 : 0.08,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: CustomPaint(
                            foregroundPainter: AuraRimPainter(
                              dark: ka.isDark,
                              radius: h / 2,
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
          );
        },
      ),
    );
  }

  @override
  Widget switchFace(BuildContext context, KaSwitchSpec s) {
    final ka = KaTheme.of(context);
    const w = 52.0, h = 32.0, pad = 3.0;
    const knob = h - pad * 2;
    final t = s.t.clamp(0.0, 1.0);
    final knobW = knob + (s.held ? 6 : 0);
    final x = pad + (w - pad * 2 - knobW) * s.t;
    final off = ka.ink.withValues(alpha: ka.isDark ? 0.16 : 0.12);
    final glow = AuraGlass.glowTone(ka.accent, ka);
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
                borderRadius: BorderRadius.circular(h / 2),
                boxShadow: t > 0
                    ? [
                        BoxShadow(
                          color: glow.withValues(
                            alpha: (ka.isDark ? 0.5 : 0.35) * t,
                          ),
                          blurRadius: 14,
                        ),
                      ]
                    : null,
              ),
              child: CustomPaint(
                foregroundPainter: AuraRimPainter(
                  dark: ka.isDark || t > 0.5,
                  radius: h / 2,
                ),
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
                borderRadius: BorderRadius.circular(knob / 2),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.white,
                    Color.lerp(Colors.white, Colors.black, 0.05)!,
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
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
                child: AnimatedSwitcher(
                  duration: KaMotion.duration(context, KaMotion.quick),
                  child: AuraGlassBox(
                    key: ValueKey(i == s.index),
                    radius: 19,
                    lift: false,
                    tint: i == s.index ? ka.accent : null,
                    tintAmount: i == s.index ? (ka.isDark ? 0.16 : 0.1) : 0,
                    ring: i == s.index ? ka.accent : null,
                    padding: const EdgeInsets.symmetric(
                      horizontal: KaSpace.l,
                      vertical: KaSpace.s + 1,
                    ),
                    child: Text(
                      label,
                      style: ka.ui(
                        size: 14,
                        weight: i == s.index
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: i == s.index ? ka.ink : ka.inkMuted,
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
    final radius = math.max(8.0, ka.tokens.shape.card - 8);
    final r = BorderRadius.circular(radius);
    final inner = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: ka.isDark ? null : KaShadows.soft(ka),
      ),
      child: ClipRRect(
        borderRadius: r,
        child: CustomPaint(
          foregroundPainter: AuraRimPainter(dark: ka.isDark, radius: radius),
          child: Padding(padding: s.padding, child: s.child),
        ),
      ),
    );
    // Chosen: a lit ring of the accent round the picture (a stroke with
    // its halo, so the light never floods the picture from beneath).
    final frame = CustomPaint(
      foregroundPainter: s.selected
          ? AuraRimPainter(dark: ka.isDark, radius: radius + 4, ring: ka.accent)
          : null,
      child: Padding(padding: const EdgeInsets.all(4), child: inner),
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
          const SizedBox(height: KaSpace.xs + 2),
          // Large text: the name shrinks to fit the tile, never "…".
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              s.label!,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: ka.ui(
                size: 12.5,
                weight: s.selected ? FontWeight.w700 : FontWeight.w500,
                color: s.selected ? ka.ink : ka.inkMuted,
              ),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final size = s.large ? 19.0 : 17.0;
    return AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.quick),
      child: ConstrainedBox(
        key: ValueKey(s.active),
        constraints: BoxConstraints(minHeight: s.minHeight),
        child: AuraGlassBox(
          radius: s.minHeight / 2,
          lift: s.active,
          tint: s.active ? ka.accent : null,
          tintAmount: s.active ? 0.04 : 0,
          padding: const EdgeInsetsDirectional.only(start: KaSpace.l + 2),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.minHeight),
            child: Row(
              children: [
                Icon(
                  context.icons.search,
                  size: s.large ? 22 : 20,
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
          ),
        ),
      ),
    );
  }

  // ---- Overlays ---------------------------------------------------------------------

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final shape = ka.tokens.shape;
    final radius = s.floating
        ? BorderRadius.circular(shape.popover)
        : BorderRadius.vertical(top: Radius.circular(shape.sheet));
    final own = s.color;
    final tint = own != null
        ? own.withValues(alpha: 0.9)
        : AuraGlass.frost(ka, opacity: ka.isDark ? 0.84 : 0.86);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: KaShadows.of(ka, KaElevation.overlay),
      ),
      child: AuraFrost(
        radius: radius,
        tint: tint,
        rimRadius: s.floating ? shape.popover : shape.sheet,
        rimTopOnly: !s.floating,
        child: Stack(
          children: [
            // A little of the room's light caught in the top of the pane.
            if (own == null)
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 220,
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: AuraLightPainter(
                      tone: AuraGlass.glowTone(ka.accent, ka),
                      companion: AuraGlass.glowTone(
                        AuraGlass.companion(ka.accent),
                        ka,
                      ),
                      strength: ka.isDark ? 0.12 : 0.08,
                      a: const Alignment(-1, -1.2),
                      b: const Alignment(1, -1.1),
                      reach: 0.55,
                    ),
                  ),
                ),
              ),
            KaLayerScope(layer: KaLayer.raised, child: s.child),
          ],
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
          width: 40,
          height: 5,
          decoration: BoxDecoration(
            color: ka.ink.withValues(alpha: ka.isDark ? 0.28 : 0.22),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ),
    );
  }

  @override
  Widget popover(BuildContext context, KaPopoverSpec s) {
    final ka = KaTheme.of(context);
    final radius = BorderRadius.circular(ka.tokens.shape.popover);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: KaShadows.of(ka, KaElevation.overlay),
      ),
      child: AuraFrost(
        radius: radius,
        tint: AuraGlass.frost(ka, base: ka.surfaceRaised, opacity: 0.88),
        rimRadius: ka.tokens.shape.popover,
        child: KaLayerScope(
          layer: KaLayer.raised,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(padding: s.padding, child: s.child),
          ),
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) =>
      section ? const SizedBox(height: KaSpace.s) : null;

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    final radius = ka.tokens.shape.popover;
    // Painted glass, not frost: slips can sit inside scrolling content.
    final fill =
        s.color ??
        (ka.isDark
            ? Color.alphaBlend(
                Colors.white.withValues(alpha: 0.07),
                ka.surfaceRaised,
              )
            : ka.surfaceRaised);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: KaShadows.float(ka),
      ),
      child: CustomPaint(
        foregroundPainter: AuraRimPainter(dark: ka.isDark, radius: radius),
        child: Padding(padding: s.padding, child: s.child),
      ),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    final radius = ka.tokens.shape.popover + 6;
    final r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: KaShadows.float(ka),
      ),
      child: AuraFrost(
        radius: r,
        tint: AuraGlass.frost(ka, base: ka.surfaceRaised, opacity: 0.9),
        rimRadius: radius,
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
                  _LightOrb(
                    diameter: 56,
                    child: Icon(s.icon, size: 26, color: ka.accent),
                  ),
                  const SizedBox(height: KaSpace.m + 2),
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
    );
  }

  // ---- Feedback -------------------------------------------------------------------------

  @override
  Widget progress(BuildContext context, KaProgressSpec s) {
    final ka = KaTheme.of(context);
    final fill = s.color ?? (s.onArt ? Colors.white : ka.accent);
    final track =
        s.track ??
        (s.onArt
            ? Colors.black.withValues(alpha: 0.35)
            : ka.ink.withValues(alpha: ka.isDark ? 0.13 : 0.09));
    final h = math.max(4.0, s.thickness * 2.4);
    final head = h + 5;
    return ExcludeSemantics(
      child: SizedBox(
        height: math.max(head, s.dot * 0.8),
        width: double.infinity,
        child: CustomPaint(
          painter: _LightLinePainter(
            value: s.value.clamp(0.0, 1.0),
            fill: fill,
            glow: s.onArt ? Colors.white : AuraGlass.glowTone(fill, ka),
            track: track,
            thickness: h,
            head: head,
            dark: ka.isDark || s.onArt,
            rtl: Directionality.of(context) == TextDirection.rtl,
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
            : _LightOrb(
                diameter: ring,
                child: Icon(
                  s.icon,
                  size: s.compact ? 26 : 32,
                  color: ka.accent,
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
            SizedBox(height: s.compact ? KaSpace.l + 2 : KaSpace.xxl),
          ],
          KaHeading(
            s.title,
            textAlign: TextAlign.center,
            style: ka
                .display(size: s.compact ? 23 : 28, weight: FontWeight.w600)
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
// Aura's small pieces.
// ============================================================================

/// A point of light: Aura's pivot dot, the accent glowing.
class AuraLightPoint extends StatelessWidget {
  const AuraLightPoint({super.key, this.size = 7, this.color});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final c = color ?? AuraGlass.glowTone(ka.accent, ka);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.lerp(c, Colors.white, ka.isDark ? 0.15 : 0)!,
          boxShadow: [
            BoxShadow(
              color: c.withValues(alpha: ka.isDark ? 0.8 : 0.55),
              blurRadius: size * 1.6,
            ),
          ],
        ),
      ),
    );
  }
}

/// A glass orb holding a soft light (empty states, dialogs).
class _LightOrb extends StatelessWidget {
  const _LightOrb({required this.diameter, required this.child});

  final double diameter;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final glow = AuraGlass.glowTone(ka.accent, ka);
    return Container(
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: const Alignment(0, 0.15),
          colors: [
            glow.withValues(alpha: ka.isDark ? 0.34 : 0.2),
            glow.withValues(alpha: ka.isDark ? 0.1 : 0.06),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: glow.withValues(alpha: ka.isDark ? 0.28 : 0.16),
            blurRadius: diameter * 0.5,
          ),
        ],
      ),
      child: CustomPaint(
        foregroundPainter: AuraRimPainter(
          dark: ka.isDark,
          radius: diameter / 2,
          circle: true,
        ),
        child: Center(child: child),
      ),
    );
  }
}

/// A radio for choice panels: a glass ring that fills with a point of
/// light when chosen.
class _LightRadio extends StatelessWidget {
  const _LightRadio({required this.on, required this.color});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? color : Colors.transparent,
        border: Border.all(
          color: on ? color : ka.inkFaint,
          width: on ? 0 : 1.5,
        ),
        boxShadow: on
            ? [
                BoxShadow(
                  color: color.withValues(alpha: ka.isDark ? 0.55 : 0.35),
                  blurRadius: 10,
                ),
              ]
            : null,
      ),
      child: on
          ? const Center(
              child: SizedBox(
                width: 7,
                height: 7,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

/// A frosted strip's edge toward the page: a faint band of light that
/// fades out at both ends (glass catching the light, not a rule).
class _FrostEdge extends StatelessWidget {
  const _FrostEdge({required this.edge, required this.child});

  final KaBandEdge edge;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final c = ka.isDark
        ? Colors.white.withValues(alpha: 0.09)
        : Colors.white.withValues(alpha: 0.9);
    final line = IgnorePointer(
      child: SizedBox(
        height: 1,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [c.withValues(alpha: 0), c, c, c.withValues(alpha: 0)],
              stops: const [0, 0.2, 0.8, 1],
            ),
          ),
        ),
      ),
    );
    return Stack(
      children: [
        child,
        Positioned(
          left: 0,
          right: 0,
          top: edge == KaBandEdge.top ? 0 : null,
          bottom: edge == KaBandEdge.bottom ? 0 : null,
          child: line,
        ),
      ],
    );
  }
}

/// The primary capsule's sheen: a soft wash of light across its upper
/// third and a bright edge along the top.
class _CapsuleSheenPainter extends CustomPainter {
  _CapsuleSheenPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.34],
        ).createShader(rect),
    );
    canvas.restore();
    canvas.drawRRect(
      rr.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.4),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.5],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_CapsuleSheenPainter old) => old.radius != radius;
}

/// A line of light: the track, the filled part glowing, and a bright
/// point at its head (Aura's pivot dot).
class _LightLinePainter extends CustomPainter {
  _LightLinePainter({
    required this.value,
    required this.fill,
    required this.glow,
    required this.track,
    required this.thickness,
    required this.head,
    required this.dark,
    required this.rtl,
  });

  final double value;
  final Color fill;
  final Color glow;
  final Color track;
  final double thickness;
  final double head;
  final bool dark;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final cy = size.height / 2;
    final r = Radius.circular(thickness / 2);
    final trackRect = Rect.fromLTWH(
      0,
      cy - thickness / 2,
      size.width,
      thickness,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(trackRect, r),
      Paint()..color = track,
    );
    if (value <= 0) return;
    final pad = head / 2;
    final x = pad + (size.width - pad * 2) * value;
    final hx = rtl ? size.width - x : x;
    final rect = rtl
        ? Rect.fromLTRB(hx, trackRect.top, size.width, trackRect.bottom)
        : Rect.fromLTRB(0, trackRect.top, hx, trackRect.bottom);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.inflate(1.5), r),
      Paint()
        ..color = glow.withValues(alpha: dark ? 0.35 : 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, r),
      Paint()
        ..shader = LinearGradient(
          begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: [fill.withValues(alpha: 0.55), fill],
        ).createShader(rect),
    );
    final c = Offset(hx, cy);
    canvas.drawCircle(
      c,
      head / 2 + 2,
      Paint()
        ..color = glow.withValues(alpha: dark ? 0.6 : 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(c, head / 2, Paint()..color = fill);
    canvas.drawCircle(
      c,
      head / 2 - 2.2,
      Paint()..color = Color.lerp(fill, Colors.white, 0.55)!,
    );
  }

  @override
  bool shouldRepaint(_LightLinePainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.glow != glow ||
      old.track != track ||
      old.thickness != thickness ||
      old.head != head ||
      old.dark != dark ||
      old.rtl != rtl;
}
