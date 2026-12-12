import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/ka_ambient.dart';
import '../../ui/ka_ink.dart';
import '../../ui/ka_paper.dart';
import '../app_icons.dart';
import '../ka_skin.dart';
import '../ka_style.dart';
import '../ka_theme.dart';
import '../ka_tokens.dart';

/// The token-driven baseline skin: every face drawn from the style's
/// tokens (radii, depth, line mode, type voice, tempo). It is soft by
/// nature — surfaces lift off the page on light and shadow rather than
/// sit inside rules — and it is what a style gets for any face it does
/// not override.
///
/// A new style extends this (or another style's skin) and overrides the
/// faces that make it itself: usually the tab bar, the sheet, buttons and
/// panels. See `docs/app-styles.md`.
class KaBaseSkin extends KaSkin {
  const KaBaseSkin();

  // ---- Shared helpers (available to subclasses) ----------------------------

  /// A card's colour where it sits: lifted on the page, a soft well on a
  /// sheet or popover.
  Color cardColor(BuildContext context, KaTheme ka) {
    if (KaLayerScope.of(context) == KaLayer.raised) return wellColor(ka);
    return ka.isDark
        ? Color.lerp(ka.surface, ka.surfaceRaised, 0.55)!
        : ka.surfaceRaised;
  }

  /// A recessed fill: tracks, wells, idle fields.
  Color wellColor(KaTheme ka) =>
      ka.ink.withValues(alpha: ka.isDark ? 0.075 : 0.055);

  /// The shadow under a card where it sits (none in a well).
  List<BoxShadow>? cardShadow(BuildContext context, KaTheme ka) =>
      KaLayerScope.of(context) == KaLayer.raised ? null : KaShadows.soft(ka);

  /// A control's radius at height [h].
  double controlRadius(KaTheme ka, double h) =>
      ka.tokens.shape.capsuleControls ? h / 2 : ka.tokens.shape.control;

  /// A soft divider: a faint line that fades out at both ends.
  Widget softDivider(KaTheme ka, {Color? color, double indent = 0}) {
    final c = (color ?? ka.hairline).withValues(alpha: ka.isDark ? 0.7 : 0.8);
    return Padding(
      padding: EdgeInsetsDirectional.only(start: indent),
      child: SizedBox(
        height: 1,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [c.withValues(alpha: 0), c, c, c.withValues(alpha: 0)],
              stops: const [0, 0.08, 0.92, 1],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Navigation -------------------------------------------------------------

  static const double _dockHeight = 62;

  double _dockH(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _dockHeight + (scale - 1) * 18;
  }

  /// Distance from the screen's bottom edge to the floating bar.
  double dockLift(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return inset > 0 ? math.max(10, inset - 8) : KaSpace.m;
  }

  @override
  double navBarExtent(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return math.max(0, dockLift(context) + _dockH(context) + KaSpace.s - inset);
  }

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) {
    final ka = KaTheme.of(context);
    final h = _dockH(context);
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
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            height: h,
            decoration: BoxDecoration(
              color: ka.surfaceRaised,
              borderRadius: BorderRadius.circular(
                controlRadius(ka, h).clamp(0, h / 2),
              ),
              boxShadow: KaShadows.float(ka),
            ),
            padding: const EdgeInsets.all(KaSpace.xs + 1),
            child: Row(
              children: [
                for (final (i, item) in s.items.indexed)
                  Expanded(
                    child: s.tab(
                      i,
                      _BaseNavTab(
                        item: item,
                        selected: i == s.selectedIndex,
                        textScale: s.textScale,
                        radius: controlRadius(ka, h - 10),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Page -----------------------------------------------------------------------

  @override
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s) {
    if (s.home) return homeBackground(context, s);
    final ka = KaTheme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    const glowHeight = 380.0;
    final intensity = (ka.isDark ? 0.42 : 0.3) * ka.tokens.depth.lamplight;
    return Stack(
      children: [
        const Positioned.fill(child: KaPaper()),
        if (intensity > 0)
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
                    offset: Offset(0, -d * 0.35),
                    child: child,
                  ),
                );
              },
              child: KaLamplight(
                tone: s.ambient,
                intensity: intensity,
                focus: const Alignment(-0.8, -0.6),
              ),
            ),
          ),
      ],
    );
  }

  /// The library home's stage light: the top of the screen glows in the
  /// colour of the book you are reading (its cover's tone, warmed toward
  /// a bulb's), pooling behind the "You left off here" stage and
  /// dissolving into the page further down, so opening the app feels like
  /// walking back into that book's room. With no book under way it is a
  /// faint wash of the accent. The light drifts up and fades a little
  /// faster than the page scrolls, and is gone by the time the shelves
  /// arrive.
  Widget homeBackground(BuildContext context, KaPageBackgroundSpec s) {
    final ka = KaTheme.of(context);
    final height = MediaQuery.paddingOf(context).top + 560;
    return Stack(
      children: [
        const Positioned.fill(child: KaPaper()),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: s.scroll,
            builder: (context, offset, child) {
              final o = offset.clamp(0.0, height);
              if (o >= height) return const SizedBox.shrink();
              return Transform.translate(
                offset: Offset(0, -o * 0.35),
                child: Opacity(opacity: 1 - o / height, child: child),
              );
            },
            child: SizedBox(
              height: height,
              // Behind the hero no faint-tier text lives in the book's
              // light (title, search, hero and shelf titles are ink, muted
              // or accent), so it may glow as far as muted text allows.
              // The accent's wash over an empty library stays guarded.
              child: KaAmbientGlow(
                color: KaAmbientGlow.lightFor(
                  s.cover ? KaLamplight.warm(s.ambient) : s.ambient,
                  ka,
                ),
                intensity: s.cover ? 1 : 0.35,
                focus: const Alignment(-0.75, 0.05),
                guardFaint: !s.cover,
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
        .display(size: 36, weight: FontWeight.w600)
        .copyWith(
          letterSpacing: -0.6 * ka.tokens.type.displayTracking,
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
                padding: EdgeInsets.only(left: 3, bottom: 9),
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
              style: ka
                  .ui(size: 15.5, color: ka.inkMuted)
                  .copyWith(height: 1.4),
            ),
          ),
        if (s.rule) const SizedBox(height: KaSpace.l),
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ka.canvas,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: (ka.isDark ? 0.4 : 0.07) * ka.tokens.depth.shadow,
            ),
            blurRadius: 14,
            offset: const Offset(0, 2),
          ),
        ],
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
          child: KaHeading(
            s.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ka
                .display(size: 21, weight: FontWeight.w600)
                .copyWith(height: 1.15),
          ),
        ),
        if (s.detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(
            s.detail!,
            style: ka.tabular(ka.ui(size: 14, color: ka.inkMuted)),
          ),
        ],
        if (action != null && s.actionLabel != null) ...[
          const SizedBox(width: KaSpace.s),
          action(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    s.actionLabel!,
                    style: ka.ui(
                      size: 15,
                      weight: FontWeight.w600,
                      color: ka.accent,
                    ),
                  ),
                  const SizedBox(width: KaSpace.xxs),
                  Icon(context.icons.chevronRight, size: 14, color: ka.accent),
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
    final mode = ka.tokens.lines.mode;
    final pad = EdgeInsetsDirectional.only(start: s.indent, end: s.endIndent);
    if (s.kind == KaRuleKind.dotted) {
      // The close of a passage: the dot alone, centred, like an ornament.
      return const ExcludeSemantics(
        child: SizedBox(
          height: KaRules.dot,
          child: Center(child: KaPivotDot(size: 5)),
        ),
      );
    }
    final structural =
        s.kind == KaRuleKind.section || s.kind == KaRuleKind.double;
    if (mode == KaLineMode.none || (mode == KaLineMode.soft && structural)) {
      // Sections part by space, not by a line.
      return SizedBox(height: structural ? KaSpace.s : 1);
    }
    return ExcludeSemantics(
      child: Padding(
        padding: pad,
        child: softDivider(ka, color: s.color),
      ),
    );
  }

  @override
  Widget group(BuildContext context, KaGroupSpec s) {
    final ka = KaTheme.of(context);
    final mode = ka.tokens.lines.mode;
    final rows = <Widget>[];
    for (var i = 0; i < s.children.length; i++) {
      rows.add(s.children[i]);
      if (i < s.children.length - 1 && mode != KaLineMode.none) {
        rows.add(softDivider(ka, indent: s.dividerIndent));
      }
    }
    return Padding(
      padding: s.margin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.header != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xs,
                0,
                KaSpace.xs,
                KaSpace.s,
              ),
              child: Semantics(
                header: true,
                child: Text(context.labelCase(s.header!), style: ka.label()),
              ),
            ),
          if (rows.isNotEmpty)
            DecoratedBox(
              decoration: BoxDecoration(
                color: cardColor(context, ka),
                borderRadius: BorderRadius.circular(ka.tokens.shape.card),
                boxShadow: cardShadow(context, ka),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KaSpace.l,
                  vertical: KaSpace.xxs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: rows,
                ),
              ),
            ),
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xs,
                KaSpace.s,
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
              const SizedBox(width: KaSpace.m + 2),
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
              Text(s.value!, style: ka.ui(size: 15, color: ka.inkMuted)),
            ],
            if (s.trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              s.trailing!,
            ],
            if (s.chevron) ...[
              const SizedBox(width: KaSpace.s),
              Icon(context.icons.chevronRight, size: 15, color: ka.inkFaint),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s) {
    final ka = KaTheme.of(context);
    return Container(
      width: s.size,
      height: s.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: s.color.withValues(alpha: ka.isDark ? 0.22 : 0.15),
        borderRadius: BorderRadius.circular(s.size * 0.32),
      ),
      child: s.mark != null
          ? s.mark!(s.color, s.size * 0.66)
          : Icon(s.icon, size: s.size * 0.58, color: s.color),
    );
  }

  @override
  Widget panel(BuildContext context, KaPanelSpec s) {
    final ka = KaTheme.of(context);
    final choice = s.selected != null;
    final chosen = s.selected ?? false;
    final accent = s.accent ?? ka.accent;
    final radius = BorderRadius.circular(ka.tokens.shape.card);
    final head = s.eyebrow == null && s.mark == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.l),
            child: Row(
              children: [
                if (choice) ...[
                  _Radio(on: chosen, color: accent),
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
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      decoration: BoxDecoration(
        color: cardColor(context, ka),
        borderRadius: radius,
        boxShadow: cardShadow(context, ka),
        border: chosen
            ? Border.all(color: accent, width: 2)
            : Border.all(color: Colors.transparent, width: 2),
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
    final tone = s.tone ?? ka.accent;
    final base = cardColor(context, ka);
    final tinted = Color.lerp(base, tone, ka.isDark ? 0.14 : 0.07)!;
    final radius = BorderRadius.circular(ka.tokens.shape.card + 6);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tinted,
        borderRadius: radius,
        boxShadow: [
          ...?cardShadow(context, ka),
          // The book's own light, pooled under the card.
          BoxShadow(
            color: tone.withValues(
              alpha: (ka.isDark ? 0.18 : 0.14) * ka.tokens.depth.shadow,
            ),
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            // A lamp over the object: the cover's colour, strongest at
            // the book's corner and gone before the text.
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.9, -0.85),
                      radius: 1.1,
                      colors: [
                        tone.withValues(alpha: ka.isDark ? 0.26 : 0.16),
                        tone.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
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
                    Row(
                      children: [
                        const KaPivotDot(size: 7),
                        const SizedBox(width: KaSpace.s),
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
          ],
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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: wellColor(ka),
                    borderRadius: BorderRadius.circular(
                      math.max(0, ka.tokens.shape.card - 6),
                    ),
                  ),
                  child: Padding(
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
    final toward = s.edge == KaBandEdge.top ? -1.0 : 1.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.color ?? ka.canvas,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: (ka.isDark ? 0.35 : 0.07) * ka.tokens.depth.shadow,
            ),
            blurRadius: 16,
            offset: Offset(0, 3 * toward),
          ),
        ],
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  // ---- Controls ---------------------------------------------------------------------

  @override
  KaPressFeel tabPress(KaTheme ka) => (scale: 0.94, opacity: 0.7);

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) =>
      style == KaButtonStyle.plain
      ? (scale: 0.97, opacity: 0.6)
      : (scale: ka.tokens.motion.press, opacity: 0.9);

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final h = s.large ? 54.0 : 48.0;
    final radius = BorderRadius.circular(controlRadius(ka, h));
    final Color fg = switch (s.style) {
      KaButtonStyle.primary => Colors.white,
      KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal ||
      KaButtonStyle.plain => s.destructive ? ka.accent : ka.ink,
    };
    final Decoration? decoration = switch (s.style) {
      KaButtonStyle.primary => BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          // From the AA fill down a shade: never lighter than accentFill,
          // so white text keeps 4.5:1 everywhere on the pill.
          colors: [
            ka.accentFill,
            Color.lerp(ka.accentFill, Colors.black, 0.14)!,
          ],
        ),
        boxShadow: s.enabled
            ? KaShadows.glow(ka.accent, strength: 0.75 * ka.tokens.depth.shadow)
            : null,
      ),
      KaButtonStyle.ink => BoxDecoration(
        borderRadius: radius,
        color: ka.ink,
        boxShadow: s.enabled ? KaShadows.soft(ka) : null,
      ),
      KaButtonStyle.tonal => BoxDecoration(
        borderRadius: radius,
        color: s.destructive ? ka.accentSoft : wellColor(ka),
      ),
      KaButtonStyle.plain => null,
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
                  weight: FontWeight.w600,
                  color: fg,
                )
                .copyWith(letterSpacing: 0.1, decoration: TextDecoration.none),
          ),
        ),
      ],
    );
    return Container(
      height: plain ? null : h,
      constraints: plain
          ? BoxConstraints(minHeight: KaSpace.huge + KaSpace.xs)
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: plain
            ? KaSpace.s
            : (s.large ? KaSpace.xxl + 4 : KaSpace.xl + 2),
      ),
      decoration: decoration,
      child: content,
    );
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final fg = s.selected ? ka.accent : (s.color ?? ka.ink);
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    final Color? disc =
        s.background ??
        (s.selected
            ? ka.accentSoft
            : s.filled
            ? (s.color ?? ka.ink).withValues(alpha: ka.isDark ? 0.12 : 0.07)
            : null);
    return Container(
      width: s.size,
      height: s.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: disc, shape: BoxShape.circle),
      child: s.glyph(shown, s.iconSize),
    );
  }

  @override
  Widget closeButton(BuildContext context, KaCloseButtonSpec s) {
    final ka = KaTheme.of(context);
    final ink = s.color ?? ka.ink;
    final fill = ink.withValues(alpha: ka.isDark ? 0.12 : 0.07);
    if (s.word != null) {
      return Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.m + 2),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(17),
        ),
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
      );
    }
    final d = math.max(30.0, s.size * 2.1);
    return Container(
      width: d,
      height: d,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: s.mark(ink, s.size * 0.8),
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    final n = s.labels.length;
    final h = s.height + 4;
    const inset = 3.0;
    final thumb = ka.isDark
        ? Color.lerp(ka.surfaceRaised, ka.ink, 0.13)!
        : ka.surfaceRaised;
    final full = math.max(h, s.target);
    return SizedBox(
      height: full,
      child: LayoutBuilder(
        builder: (context, c) {
          final segW = c.maxWidth / n;
          return Stack(
            children: [
              // The track and its thumb, drawn at the control's height…
              Positioned(
                left: 0,
                right: 0,
                top: (full - h) / 2,
                height: h,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: wellColor(ka),
                    borderRadius: BorderRadius.circular(controlRadius(ka, h)),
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
                            color: thumb,
                            borderRadius: BorderRadius.circular(
                              controlRadius(ka, h - inset * 2),
                            ),
                            boxShadow: KaShadows.soft(ka),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // …the segments' targets spanning the full minimum height.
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
    const w = 50.0, h = 30.0, pad = 2.5;
    const knob = h - pad * 2;
    final t = s.t.clamp(0.0, 1.0);
    final knobW = knob + (s.held ? 6 : 0);
    final x = pad + (w - pad * 2 - knobW) * s.t;
    final off = ka.ink.withValues(alpha: ka.isDark ? 0.2 : 0.13);
    return SizedBox(
      width: w,
      height: h,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(off, ka.accentFill, t),
                borderRadius: BorderRadius.circular(controlRadius(ka, h)),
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
                borderRadius: BorderRadius.circular(controlRadius(ka, knob)),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              // The pivot dot rides the knob once it is on.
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
      spacing: KaSpace.s,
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: KaSpace.l - 2,
                    vertical: KaSpace.s,
                  ),
                  decoration: BoxDecoration(
                    color: i == s.index ? ka.accentSoft : wellColor(ka),
                    borderRadius: BorderRadius.circular(controlRadius(ka, 36)),
                  ),
                  child: Text(
                    label,
                    style: ka.ui(
                      size: 14,
                      weight: i == s.index ? FontWeight.w700 : FontWeight.w500,
                      color: i == s.index ? ka.accent : ka.inkMuted,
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
    final r = BorderRadius.circular(math.max(4, ka.tokens.shape.card - 6));
    final frame = AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        borderRadius: r + const BorderRadius.all(Radius.circular(3)),
        border: Border.all(
          color: s.selected ? ka.accent : Colors.transparent,
          width: 2,
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: r,
          boxShadow: KaShadows.soft(ka),
        ),
        child: ClipRRect(
          borderRadius: r,
          child: Padding(padding: s.padding, child: s.child),
        ),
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
  Widget tag(BuildContext context, KaTagSpec s) {
    final ka = KaTheme.of(context);
    final (Color bg, Color fg) = switch (s.tone) {
      KaTagTone.accent => (ka.accentSoft, ka.accent),
      KaTagTone.neutral => (wellColor(ka), ka.inkMuted),
      KaTagTone.onArt => (ka.accentFill, Colors.white),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.55),
        Colors.white,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(ka.tokens.shape.chip),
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
              s.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.ui(size: 11.5, weight: FontWeight.w700, color: fg),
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
        s.label,
        style: ka.ui(
          size: 15,
          weight: FontWeight.w700,
          color: s.color ?? ka.accent,
        ),
      ),
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final size = s.large ? 19.0 : 17.0;
    final lifted = ka.isDark
        ? Color.lerp(ka.surface, ka.surfaceRaised, 0.7)!
        : ka.surfaceRaised;
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      constraints: BoxConstraints(minHeight: s.minHeight),
      padding: const EdgeInsetsDirectional.only(start: KaSpace.l - 2),
      decoration: BoxDecoration(
        color: s.active ? lifted : wellColor(ka),
        borderRadius: BorderRadius.circular(
          ka.tokens.shape.capsuleControls
              ? s.minHeight / 2
              : ka.tokens.shape.control,
        ),
        boxShadow: s.active ? KaShadows.soft(ka) : null,
      ),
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
  }

  @override
  InputDecoration fieldDecoration(KaTheme ka, KaFieldSpec s) {
    final r = BorderRadius.circular(ka.tokens.shape.control);
    OutlineInputBorder edge(Color c, double w) => OutlineInputBorder(
      borderRadius: r,
      borderSide: w == 0 ? BorderSide.none : BorderSide(color: c, width: w),
    );
    return InputDecoration(
      hintText: s.hint,
      hintMaxLines: s.hintMaxLines,
      hintStyle: ka.ui(size: 16, color: ka.inkFaint),
      prefixText: s.prefixText,
      prefixStyle: ka.ui(size: 16, color: ka.inkMuted),
      suffixIcon: s.suffix,
      errorText: s.errorText,
      errorStyle: ka.ui(size: 13, color: ka.accent),
      counterText: s.counterText,
      counterStyle: ka.tabular(ka.ui(size: 12, color: ka.inkMuted)),
      filled: true,
      fillColor: wellColor(ka),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: KaSpace.l - 2,
        vertical: KaSpace.m + 1,
      ),
      border: edge(ka.hairline, 0),
      enabledBorder: edge(ka.hairline, 0),
      focusedBorder: edge(ka.accent.withValues(alpha: 0.7), 1.5),
      errorBorder: edge(ka.accent, 1),
      focusedErrorBorder: edge(ka.accent, 1.5),
    );
  }

  @override
  TextStyle fieldText(KaTheme ka) => ka.ui(size: 16.5);

  // ---- Overlays ---------------------------------------------------------------------

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final paper = s.color ?? ka.surfaceRaised;
    final shape = ka.tokens.shape;
    final radius = s.floating
        ? BorderRadius.circular(shape.popover)
        : BorderRadius.vertical(top: Radius.circular(shape.sheet));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: KaShadows.of(ka, KaElevation.overlay),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: KaPaper(
          color: paper,
          vignette: false,
          child: KaLayerScope(layer: KaLayer.raised, child: s.child),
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
          width: 38,
          height: 5,
          decoration: BoxDecoration(
            color: ka.inkFaint.withValues(alpha: 0.4),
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
                        padding: const EdgeInsets.only(bottom: KaSpace.xxs),
                        child: Text(
                          context.labelCase(s.eyebrow!),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.label(size: 12),
                        ),
                      ),
                    KaHeading(
                      s.title,
                      style: ka
                          .display(size: 22, weight: FontWeight.w600)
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
        if (s.rule) const SizedBox(height: KaSpace.m),
      ],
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
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: ka.surfaceRaised,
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
            Expanded(
              child: Text(
                s.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ka
                    .ui(
                      size: 16,
                      weight: s.selected ? FontWeight.w600 : FontWeight.w400,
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
              Icon(
                s.icon,
                size: 18,
                color: s.destructive ? color : ka.inkMuted,
              ),
            ],
            if (s.selected) ...[
              const SizedBox(width: KaSpace.m),
              Icon(context.icons.check, size: 17, color: ka.accent),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) {
    if (!section) return null;
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: KaSpace.l,
        vertical: KaSpace.xs,
      ),
      child: softDivider(ka),
    );
  }

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.color ?? ka.surfaceRaised,
        borderRadius: BorderRadius.circular(ka.tokens.shape.popover),
        boxShadow: KaShadows.float(ka),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    final radius = BorderRadius.circular(ka.tokens.shape.popover + 6);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: KaShadows.float(ka),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: KaPaper(
          color: ka.surfaceRaised,
          vignette: false,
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
                    Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ka.accentSoft,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(s.icon, size: 26, color: ka.accent),
                    ),
                    const SizedBox(height: KaSpace.m + 2),
                  ],
                  KaHeading(
                    s.title,
                    textAlign: TextAlign.center,
                    style: ka.display(size: 22).copyWith(height: 1.2),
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
            : ka.ink.withValues(alpha: ka.isDark ? 0.14 : 0.1));
    final h = math.max(3.5, s.thickness * 2.6);
    return ExcludeSemantics(
      child: SizedBox(
        height: math.max(h, s.dot * 0.8),
        width: double.infinity,
        child: Center(
          child: SizedBox(
            height: h,
            child: CustomPaint(
              painter: _CapsuleProgressPainter(
                value: s.value.clamp(0.0, 1.0),
                fill: fill,
                track: track,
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
    final ring = s.compact ? 58.0 : 76.0;
    final Widget? top =
        s.art ??
        (s.icon == null
            ? null
            : Container(
                width: ring,
                height: ring,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      ka.accent.withValues(alpha: ka.isDark ? 0.3 : 0.18),
                      ka.accent.withValues(alpha: ka.isDark ? 0.12 : 0.07),
                    ],
                  ),
                ),
                child: Icon(
                  s.icon,
                  size: s.compact ? 24 : 30,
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

/// A radio for panels that are choices: a ring, filled with the accent
/// when chosen.
class _Radio extends StatelessWidget {
  const _Radio({required this.on, required this.color});

  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: on ? color : ka.inkFaint,
          width: on ? 5 : 1.5,
        ),
      ),
    );
  }
}

class _CapsuleProgressPainter extends CustomPainter {
  _CapsuleProgressPainter({
    required this.value,
    required this.fill,
    required this.track,
    required this.rtl,
  });

  final double value;
  final Color fill;
  final Color track;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    if (value <= 0) return;
    final w = math.max(size.height, size.width * value);
    final rect = rtl
        ? Rect.fromLTWH(size.width - w, 0, w, size.height)
        : Rect.fromLTWH(0, 0, w, size.height);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, r), Paint()..color = fill);
  }

  @override
  bool shouldRepaint(_CapsuleProgressPainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.track != track ||
      old.rtl != rtl;
}

/// The baseline tab: the glyph over its name; the chosen one sits in a
/// soft pill in ink, the others rest muted.
class _BaseNavTab extends StatelessWidget {
  const _BaseNavTab({
    required this.item,
    required this.selected,
    required this.textScale,
    required this.radius,
  });

  final KaNavItem item;
  final bool selected;
  final TextScaler textScale;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = selected ? ka.ink : ka.inkMuted;
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.base),
      curve: KaMotion.standard,
      decoration: BoxDecoration(
        color: selected ? ka.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(selected ? item.activeIcon : item.icon, size: 22, color: color),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              item.label,
              maxLines: 1,
              textScaler: textScale,
              style: ka.ui(
                size: 11.5,
                weight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
