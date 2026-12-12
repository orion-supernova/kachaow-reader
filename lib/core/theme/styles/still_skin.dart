import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../ui/ka_ink.dart';
import '../app_icons.dart';
import '../ka_skin.dart';
import '../ka_theme.dart';
import '../ka_tokens.dart';
import 'base_skin.dart';

/// Still's faces: almost nothing but the words.
///
/// Three ideas carry every face:
///
///  * **One serif.** Literata sets everything, its optical size following
///    the point size, so a title is cut finer than a row (see [lit]).
///  * **No edges.** No cards, rules or outlines. Rows and groups are type
///    and space; a choice, a field or a button is a soft stone of tone.
///    Where chrome meets content it dissolves into a mist of the page's
///    own colour instead of stopping at a line or a shadow.
///  * **The still point.** The only saturated mark is one red dot over
///    the place you are. Changes fade: the dot fades out where it was and
///    in where it lands; nothing slides, springs or scales.
class StillSkin extends KaBaseSkin {
  const StillSkin();

  // ---- Type ----------------------------------------------------------------------

  /// Literata at [size], its optical size following the point size (fine
  /// hairlines in titles, sturdy strokes in small text).
  static TextStyle lit(
    KaTheme ka, {
    required double size,
    FontWeight weight = FontWeight.w400,
    Color? color,
    bool italic = false,
    double? height,
  }) => TextStyle(
    fontFamily: kSerifFamily,
    fontSize: size,
    fontWeight: weight,
    fontStyle: italic ? FontStyle.italic : FontStyle.normal,
    fontVariations: [
      FontVariation('opsz', size.clamp(7.0, 72.0)),
      FontVariation('wght', weight.value.toDouble()),
    ],
    color: color ?? ka.ink,
    height: height,
  );

  /// A quiet aside: italic, muted.
  static TextStyle aside(KaTheme ka, {double size = 15, Color? color}) =>
      lit(ka, size: size, italic: true, color: color ?? ka.inkMuted);

  // ---- Tone ----------------------------------------------------------------------

  /// A stone of tone: the fill of a field, a chosen word, a quiet button.
  Color stone(KaTheme ka, {double strength = 1}) =>
      ka.ink.withValues(alpha: (ka.isDark ? 0.085 : 0.06) * strength);

  /// A lift that does not depend on the style's shadow token (overlays
  /// must part from the page in every theme).
  List<BoxShadow> overlayShadow(KaTheme ka) => [
    BoxShadow(
      color: Colors.black.withValues(alpha: ka.isDark ? 0.5 : 0.1),
      blurRadius: 36,
      offset: const Offset(0, 14),
    ),
    BoxShadow(
      color: Colors.black.withValues(alpha: ka.isDark ? 0.3 : 0.05),
      blurRadius: 3,
      offset: const Offset(0, 1),
    ),
  ];

  /// The colour an overlay is made of (a touch lighter than the page in
  /// the dark, the brightest paper in the light).
  Color overlayColor(KaTheme ka) => ka.isDark
      ? Color.lerp(ka.surface, ka.surfaceRaised, 0.6)!
      : ka.surfaceRaised;

  /// A mist of [color]: a shadow in the colour of the surface itself, so
  /// an edge dissolves into what lies beyond it.
  List<BoxShadow> mist(Color color, {double toward = 1, double reach = 18}) => [
    BoxShadow(
      color: color,
      blurRadius: reach,
      spreadRadius: reach * 0.15,
      offset: Offset(0, reach * 0.55 * toward),
    ),
  ];

  // ---- Navigation -------------------------------------------------------------

  static const double _barHeight = 62;

  /// The words' band, without the mist above it.
  double _barH(BuildContext context) {
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.6).scale(1);
    return _barHeight + (scale - 1) * 22;
  }

  /// How far the mist rises above the words.
  static const double _mistRise = 28;

  @override
  double navBarExtent(BuildContext context) => _barH(context) + KaSpace.s;

  @override
  Widget navBar(BuildContext context, KaNavBarSpec s) {
    final ka = KaTheme.of(context);
    final pad = MediaQuery.paddingOf(context);
    final h = _barH(context);
    return DecoratedBox(
      // No bar: the page simply thins into its own colour under the
      // words, so what scrolls beneath dissolves rather than meeting
      // an edge.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            ka.canvas.withValues(alpha: 0),
            ka.canvas.withValues(alpha: 0.94),
            ka.canvas,
          ],
          stops: [0, _mistRise / (_mistRise + h) + 0.08, 1],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          KaSpace.xl + pad.left,
          _mistRise,
          KaSpace.xl + pad.right,
          pad.bottom,
        ),
        child: SizedBox(
          height: h,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Row(
                children: [
                  for (final (i, item) in s.items.indexed)
                    Expanded(
                      child: s.tab(
                        i,
                        _StillTab(
                          label: item.label,
                          selected: i == s.selectedIndex,
                          textScale: s.textScale,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---- Page -----------------------------------------------------------------------

  @override
  Widget pageBackground(BuildContext context, KaPageBackgroundSpec s) {
    // Home keeps the book's own light behind the stage.
    if (s.home) return homeBackground(context, s);
    final ka = KaTheme.of(context);
    // Daylight on paper: the page a shade brighter at the top, falling
    // off long before the content. No lamp, no grain, nothing moves.
    final top = Color.lerp(
      ka.canvas,
      ka.surfaceRaised,
      ka.isDark ? 0.45 : 0.7,
    )!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, ka.canvas, ka.canvas],
          stops: const [0, 0.42, 1],
        ),
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget pageTitle(BuildContext context, KaPageTitleSpec s) {
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        KaHeading(
          s.title,
          style: lit(
            ka,
            size: 40,
            weight: FontWeight.w300,
            height: 1.08,
          ).copyWith(letterSpacing: -0.5),
        ),
        if (s.intro != null && s.intro!.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: KaSpace.s, right: KaSpace.l),
            child: Text(
              s.intro!,
              style: aside(ka, size: 17).copyWith(height: 1.4),
            ),
          ),
        if (s.rule) const SizedBox(height: KaSpace.xxl),
      ],
    );
  }

  @override
  Widget pageBar(BuildContext context, KaPageBarSpec s) {
    final ka = KaTheme.of(context);
    // The slim bar is the page itself, misting into the content below.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ka.canvas,
        boxShadow: mist(ka.canvas, reach: 12),
      ),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget sectionHeader(BuildContext context, KaSectionHeaderSpec s) {
    final ka = KaTheme.of(context);
    final action = s.action;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: KaHeading(
            s.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: lit(ka, size: 22, height: 1.2),
          ),
        ),
        if (s.detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(s.detail!, style: ka.tabular(aside(ka, size: 15))),
        ],
        if (action != null && s.actionLabel != null) ...[
          const SizedBox(width: KaSpace.m),
          action(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
              child: Text(s.actionLabel!, style: aside(ka, color: ka.ink)),
            ),
          ),
        ],
      ],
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
                KaSpace.xs,
                KaSpace.xs,
                KaSpace.xs,
                KaSpace.xxs,
              ),
              child: Semantics(
                header: true,
                child: Text(s.header!, style: aside(ka, size: 15.5)),
              ),
            ),
          // No card and no dividers: the rows stand in their own air.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KaSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: s.children,
            ),
          ),
          if (s.footer != null && s.footer!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                KaSpace.xs,
                KaSpace.xxs,
                KaSpace.xs,
                0,
              ),
              child: Text(
                s.footer!,
                style: aside(ka, size: 14).copyWith(height: 1.45),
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
      constraints: const BoxConstraints(minHeight: 54),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: KaSpace.m),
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
                    style: lit(
                      ka,
                      size: 17,
                      color: s.destructive ? ka.accent : ka.ink,
                      height: 1.3,
                    ),
                  ),
                  if (sub != null && sub.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: KaSpace.xxs),
                      child: Text(
                        sub,
                        style: lit(
                          ka,
                          size: 14,
                          color: ka.inkMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (s.value != null) ...[
              const SizedBox(width: KaSpace.m),
              Text(s.value!, style: aside(ka, size: 16)),
            ],
            if (s.trailing != null) ...[
              const SizedBox(width: KaSpace.m),
              s.trailing!,
            ],
            if (s.chevron) ...[
              const SizedBox(width: KaSpace.s),
              Icon(context.icons.chevronRight, size: 14, color: ka.inkFaint),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget iconBadge(BuildContext context, KaIconBadgeSpec s) {
    final ka = KaTheme.of(context);
    // The glyph alone, in ink: one colour on the page.
    return SizedBox.square(
      dimension: s.size,
      child: Center(
        child: s.mark != null
            ? s.mark!(ka.inkMuted, s.size * 0.7)
            : Icon(s.icon, size: s.size * 0.66, color: ka.inkMuted),
      ),
    );
  }

  @override
  Widget panel(BuildContext context, KaPanelSpec s) {
    final ka = KaTheme.of(context);
    final choice = s.selected != null;
    final chosen = s.selected ?? false;
    final head = s.eyebrow == null && s.mark == null && !choice
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.l),
            child: Row(
              children: [
                if (choice) ...[
                  _StillPoint(on: chosen, size: 9),
                  const SizedBox(width: KaSpace.s + 2),
                ],
                if (s.eyebrow != null)
                  Expanded(
                    child: Text(
                      s.eyebrow!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: aside(
                        ka,
                        size: 16,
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
    // No surface on the page: a panel is its words. A choice that is
    // chosen gathers a stone of tone under it (fading in).
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.base),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        color: chosen ? stone(ka) : stone(ka, strength: 0),
        borderRadius: BorderRadius.circular(ka.tokens.shape.control + 4),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: choice ? KaSpace.l : KaSpace.xs,
      ),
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
    // The stage is the page itself: the book and its words, lit by
    // nothing but the space around them.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KaSpace.xs,
        KaSpace.s,
        KaSpace.xs,
        KaSpace.l,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (s.eyebrow != null) ...[
            Row(
              children: [
                const KaPivotDot(size: 6),
                const SizedBox(width: KaSpace.s + 2),
                Flexible(
                  child: Text(
                    s.eyebrow!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: aside(ka, size: 16.5, color: ka.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: KaSpace.xl),
          ],
          s.child,
        ],
      ),
    );
  }

  @override
  Widget figureRow(BuildContext context, KaFigureRowSpec s) => Padding(
    padding: s.padding,
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, f) in s.figures.indexed) ...[
            if (i > 0) const SizedBox(width: KaSpace.xxl),
            Expanded(child: f),
          ],
        ],
      ),
    ),
  );

  @override
  Widget band(BuildContext context, KaBandSpec s) {
    final ka = KaTheme.of(context);
    final color = s.color ?? ka.canvas;
    // Words on the page: the band is the page's own colour and mists
    // into the text toward it, so there is no strip, rule or shadow.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        boxShadow: mist(
          color,
          toward: s.edge == KaBandEdge.top ? 1 : -1,
          reach: 14,
        ),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  // ---- Controls ---------------------------------------------------------------------

  @override
  KaPressFeel tabPress(KaTheme ka) => (scale: 1, opacity: 0.7);

  @override
  KaPressFeel buttonPress(KaTheme ka, KaButtonStyle style) =>
      // Fades only: a press dims, it never shrinks.
      style == KaButtonStyle.plain
      ? (scale: 1, opacity: 0.45)
      : (scale: 1, opacity: 0.7);

  @override
  Widget button(BuildContext context, KaButtonSpec s) {
    final ka = KaTheme.of(context);
    final h = s.large ? 54.0 : 48.0;
    final radius = BorderRadius.circular(ka.tokens.shape.control);
    final primary = s.style == KaButtonStyle.primary;
    final Color fg = switch (s.style) {
      KaButtonStyle.primary => s.destructive ? Colors.white : ka.canvas,
      _ => s.destructive ? ka.accent : ka.ink,
    };
    final Color? fill = switch (s.style) {
      // The one main action is a solid stone of ink; the red is kept
      // for the still point (and for what cannot be undone).
      KaButtonStyle.primary => s.destructive ? ka.accentFill : ka.ink,
      KaButtonStyle.ink => stone(ka, strength: 1.9),
      KaButtonStyle.tonal => stone(ka),
      KaButtonStyle.plain => null,
    };
    final plain = s.style == KaButtonStyle.plain;
    // Never cut a label short: it scales down a little instead.
    final label = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        s.label,
        maxLines: 1,
        style: lit(
          ka,
          size: s.large ? 17.5 : 16.5,
          weight: primary ? FontWeight.w500 : FontWeight.w400,
          color: fg,
        ).copyWith(letterSpacing: 0.15, decoration: TextDecoration.none),
      ),
    );
    return Container(
      height: plain ? null : h,
      constraints: plain
          ? const BoxConstraints(minHeight: KaSpace.huge + KaSpace.xs)
          : null,
      padding: EdgeInsets.symmetric(
        horizontal: plain
            ? KaSpace.s
            : (s.large ? KaSpace.xxl + 4 : KaSpace.l + 2),
      ),
      decoration: fill == null
          ? null
          : BoxDecoration(color: fill, borderRadius: radius),
      child: Row(
        mainAxisSize: s.expand ? MainAxisSize.max : MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (s.leading != null) ...[
            s.leading!(fg, s.large ? 19 : 17),
            const SizedBox(width: KaSpace.s + 2),
          ],
          Flexible(child: label),
        ],
      ),
    );
  }

  @override
  Widget iconButton(BuildContext context, KaIconButtonSpec s) {
    final ka = KaTheme.of(context);
    final fg = s.selected ? ka.accent : (s.color ?? ka.ink);
    final shown = s.enabled ? fg : fg.withValues(alpha: 0.35);
    final Color? disc =
        s.background ??
        (s.filled
            ? (s.color ?? ka.ink).withValues(alpha: ka.isDark ? 0.12 : 0.07)
            : null);
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.quick),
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
    final ink = s.color ?? ka.inkMuted;
    if (s.word != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
        child: Text(
          s.word!,
          maxLines: 1,
          style: aside(ka, size: 16, color: s.color ?? ka.ink),
        ),
      );
    }
    // The mark alone, no disc.
    final d = math.max(30.0, s.size * 2.1);
    return SizedBox.square(
      dimension: d,
      child: Center(child: s.mark(ink, s.size)),
    );
  }

  @override
  Widget segmented(BuildContext context, KaSegmentedSpec s) {
    final ka = KaTheme.of(context);
    final h = math.max(s.height + 4, s.target);
    return SizedBox(
      height: h,
      child: Row(
        children: [
          for (final (i, label) in s.labels.indexed)
            Expanded(
              child: s.segment(
                i,
                _StoneWord(
                  label: label,
                  chosen: i == s.index,
                  radius: ka.tokens.shape.control,
                  fit: true,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget switchFace(BuildContext context, KaSwitchSpec s) {
    final ka = KaTheme.of(context);
    const w = 46.0, h = 28.0, pad = 3.0;
    const knob = h - pad * 2;
    final t = s.t.clamp(0.0, 1.0);
    final x = pad + (w - pad * 2 - knob) * s.t;
    // A pebble in a hollow: off, a pale stone in a faint well; on, the
    // well fills with ink and the pebble turns to paper.
    final track = Color.lerp(stone(ka, strength: 2.2), ka.ink, t)!;
    final pebble = Color.lerp(
      ka.isDark ? ka.inkMuted : ka.surfaceRaised,
      ka.canvas,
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
                color: s.enabled ? track : track.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(h / 2),
              ),
            ),
          ),
          Positioned(
            left: x,
            top: pad,
            width: knob,
            height: knob,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: pebble,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (ka.isDark ? 0.3 : 0.14) * (1 - t),
                    ),
                    blurRadius: 3,
                    offset: const Offset(0, 1),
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
      spacing: KaSpace.xxs,
      children: [
        for (final (i, label) in s.labels.indexed)
          s.option(
            i,
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: s.target),
              child: Center(
                widthFactor: 1,
                child: _StoneWord(
                  label: label,
                  chosen: i == s.index,
                  radius: ka.tokens.shape.control,
                  padding: const EdgeInsets.symmetric(
                    horizontal: KaSpace.l,
                    vertical: KaSpace.s,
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
    final r = BorderRadius.circular(ka.tokens.shape.control - 4);
    // The chosen picture rises a little off the page (a shadow fading
    // in); the others rest on it. No ring.
    final frame = AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.base),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        borderRadius: r,
        boxShadow: ka.isDark
            // In the dark the chosen one takes a faint halo of ink
            // instead (a black shadow would only smudge).
            ? [
                BoxShadow(
                  color: ka.ink.withValues(alpha: s.selected ? 0.11 : 0),
                  blurRadius: 14,
                ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: s.selected ? 0.16 : 0.07,
                  ),
                  blurRadius: s.selected ? 22 : 4,
                  offset: Offset(0, s.selected ? 9 : 1),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: r,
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
          const SizedBox(height: KaSpace.s + 2),
          AnimatedDefaultTextStyle(
            duration: KaMotion.duration(context, KaMotion.base),
            style: lit(
              ka,
              size: 14.5,
              weight: s.selected ? FontWeight.w500 : FontWeight.w400,
              color: s.selected ? ka.ink : ka.inkMuted,
            ),
            // Large text: the name shrinks to fit the tile, never "…".
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(s.label!, maxLines: 1, textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(height: KaSpace.xs + 1),
          Center(child: _StillPoint(on: s.selected, size: 5)),
        ],
      ],
    );
  }

  @override
  Widget tag(BuildContext context, KaTagSpec s) {
    final ka = KaTheme.of(context);
    switch (s.tone) {
      case KaTagTone.accent || KaTagTone.neutral:
        // A word, not a chip: italic, the accent one led by the point.
        final accent = s.tone == KaTagTone.accent;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (accent) ...[
              const KaPivotDot(size: 5),
              const SizedBox(width: 5),
            ] else if (s.icon != null) ...[
              Icon(s.icon, size: 12, color: ka.inkMuted),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: aside(
                  ka,
                  size: 13.5,
                  color: accent ? ka.accent : ka.inkMuted,
                ),
              ),
            ),
          ],
        );
      case KaTagTone.onArt || KaTagTone.onArtQuiet:
        final bg = s.tone == KaTagTone.onArt
            ? ka.accentFill
            : Colors.black.withValues(alpha: 0.55);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(ka.tokens.shape.chip),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (s.icon != null) ...[
                Icon(s.icon, size: 11, color: Colors.white),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  s.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: lit(
                    ka,
                    size: 12,
                    weight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        );
    }
  }

  @override
  Widget textAction(BuildContext context, KaTextActionSpec s) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
      child: Text(
        s.label,
        style: lit(
          ka,
          size: 16,
          weight: FontWeight.w500,
          italic: true,
          color: s.color ?? ka.ink,
        ),
      ),
    );
  }

  @override
  Widget searchField(BuildContext context, KaSearchFieldSpec s) {
    final ka = KaTheme.of(context);
    final size = s.large ? 19.0 : 17.0;
    return AnimatedContainer(
      duration: KaMotion.duration(context, KaMotion.base),
      curve: Curves.easeInOut,
      constraints: BoxConstraints(minHeight: s.minHeight),
      padding: const EdgeInsetsDirectional.only(start: KaSpace.l),
      decoration: BoxDecoration(
        color: stone(ka, strength: s.active ? 1.5 : 1),
        borderRadius: BorderRadius.circular(ka.tokens.shape.control),
      ),
      child: Row(
        children: [
          Icon(
            context.icons.search,
            size: s.large ? 20 : 18,
            color: s.active ? ka.ink : ka.inkMuted,
          ),
          const SizedBox(width: KaSpace.m),
          Expanded(
            child: s.input(lit(ka, size: size), aside(ka, size: size)),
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
      hintStyle: aside(ka, size: 16.5, color: ka.inkFaint),
      prefixText: s.prefixText,
      prefixStyle: lit(ka, size: 16.5, color: ka.inkMuted),
      suffixIcon: s.suffix,
      errorText: s.errorText,
      errorStyle: aside(ka, size: 14, color: ka.accent),
      counterText: s.counterText,
      counterStyle: ka.tabular(lit(ka, size: 12.5, color: ka.inkMuted)),
      filled: true,
      fillColor: stone(ka),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: KaSpace.l,
        vertical: KaSpace.m + 2,
      ),
      border: edge(ka.hairline, 0),
      enabledBorder: edge(ka.hairline, 0),
      // Focus shows as a faint ink edge: a field you are typing in must
      // say so.
      focusedBorder: edge(ka.ink.withValues(alpha: 0.35), 1.2),
      errorBorder: edge(ka.accent.withValues(alpha: 0.6), 1),
      focusedErrorBorder: edge(ka.accent, 1.2),
    );
  }

  @override
  TextStyle fieldText(KaTheme ka) => lit(ka, size: 17);

  // ---- Overlays ---------------------------------------------------------------------

  @override
  Widget sheet(BuildContext context, KaSheetSpec s) {
    final ka = KaTheme.of(context);
    final paper = s.color ?? ka.canvas;
    // A floating panel keeps soft corners; a sheet rising from the edge
    // is a square leaf of the page's paper, lit from above.
    final radius = s.floating
        ? BorderRadius.circular(ka.tokens.shape.popover)
        : BorderRadius.zero;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: paper,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: ka.isDark ? 0.5 : 0.1),
            blurRadius: 40,
            offset: Offset(0, s.floating ? 12 : -6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: KaLayerScope(layer: KaLayer.raised, child: s.child),
      ),
    );
  }

  @override
  Widget grabber(BuildContext context) =>
      // No handle: a short gap of paper above the header.
      const SizedBox(height: KaSpace.xl);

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
                          s.eyebrow!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: aside(ka, size: 15),
                        ),
                      ),
                    KaHeading(
                      s.title,
                      style: lit(
                        ka,
                        size: 26,
                        weight: FontWeight.w300,
                        height: 1.15,
                      ).copyWith(letterSpacing: -0.2),
                    ),
                  ],
                ),
              ),
              ?s.trailing,
              ?s.close,
            ],
          ),
        ),
        if (s.rule) const SizedBox(height: KaSpace.l),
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
        color: overlayColor(ka),
        boxShadow: overlayShadow(ka),
      ),
      child: ClipRRect(
        borderRadius: radius,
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
  Widget menuRow(BuildContext context, KaMenuRowSpec s) {
    final ka = KaTheme.of(context);
    final color = s.destructive ? ka.accent : ka.ink;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: KaSpace.l + 2,
          vertical: KaSpace.s,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                s.label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: lit(
                  ka,
                  size: 16.5,
                  weight: s.selected ? FontWeight.w500 : FontWeight.w400,
                  color: color,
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
            if (s.selected) ...[
              const SizedBox(width: KaSpace.m),
              const KaPivotDot(size: 6),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget? menuDivider(BuildContext context, {required bool section}) =>
      section ? const SizedBox(height: KaSpace.s + 2) : null;

  @override
  Widget slip(BuildContext context, KaSlipSpec s) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: s.color ?? overlayColor(ka),
        borderRadius: BorderRadius.circular(ka.tokens.shape.popover),
        boxShadow: overlayShadow(ka),
      ),
      child: Padding(padding: s.padding, child: s.child),
    );
  }

  @override
  Widget dialogCard(BuildContext context, KaDialogSpec s) {
    final ka = KaTheme.of(context);
    final radius = BorderRadius.circular(ka.tokens.shape.popover + 4);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        color: overlayColor(ka),
        boxShadow: overlayShadow(ka),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: KaLayerScope(
          layer: KaLayer.raised,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              KaSpace.xxl + 4,
              KaSpace.xxxl,
              KaSpace.xxl + 4,
              KaSpace.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (s.icon != null) ...[
                  Icon(s.icon, size: 28, color: ka.inkMuted),
                  const SizedBox(height: KaSpace.l),
                ],
                KaHeading(
                  s.title,
                  textAlign: TextAlign.center,
                  style: lit(
                    ka,
                    size: 24,
                    weight: FontWeight.w300,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: KaSpace.m),
                s.body,
                const SizedBox(height: KaSpace.xxl),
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
    final fill = s.color ?? (s.onArt ? Colors.white : ka.ink);
    final track =
        s.track ??
        (s.onArt
            ? Colors.black.withValues(alpha: 0.3)
            : ka.ink.withValues(alpha: ka.isDark ? 0.14 : 0.1));
    final head = s.onArt ? Colors.white : ka.accent;
    final dot = math.max(5.0, math.min(s.dot, 7.0));
    return ExcludeSemantics(
      child: SizedBox(
        height: math.max(dot, 4),
        width: double.infinity,
        child: CustomPaint(
          painter: _StrokePainter(
            value: s.value.clamp(0.0, 1.0),
            fill: fill,
            track: track,
            head: head,
            dot: dot,
            weight: math.max(1.5, s.thickness),
            rtl: Directionality.of(context) == TextDirection.rtl,
          ),
        ),
      ),
    );
  }

  @override
  Widget emptyState(BuildContext context, KaEmptyStateSpec s) {
    final ka = KaTheme.of(context);
    final Widget? top =
        s.art ??
        (s.icon == null
            ? null
            : Icon(s.icon, size: s.compact ? 26 : 32, color: ka.inkMuted));
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: KaSpace.xxxl,
        vertical: s.compact ? KaSpace.huge : KaSpace.huge + KaSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (top != null) ...[
            ExcludeSemantics(child: top),
            SizedBox(height: s.compact ? KaSpace.l : KaSpace.xl),
          ],
          KaHeading(
            s.title,
            textAlign: TextAlign.center,
            style: lit(
              ka,
              size: s.compact ? 23 : 28,
              weight: FontWeight.w300,
              height: 1.2,
            ),
          ),
          if (s.message != null && s.message!.trim().isNotEmpty) ...[
            const SizedBox(height: KaSpace.s + 2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Text(
                s.message!,
                textAlign: TextAlign.center,
                style: aside(ka, size: 16.5).copyWith(height: 1.5),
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

/// A tab: its word, in ink when it is where you are (with the still
/// point over it), muted otherwise. The point fades out where it was and
/// in where it lands.
class _StillTab extends StatelessWidget {
  const _StillTab({
    required this.label,
    required this.selected,
    required this.textScale,
  });

  final String label;
  final bool selected;
  final TextScaler textScale;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final d = KaMotion.duration(context, KaMotion.slow);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _StillPoint(on: selected, size: 5, duration: d),
        const SizedBox(height: KaSpace.s - 1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.xs),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: d,
              curve: Curves.easeInOut,
              style: StillSkin.lit(
                ka,
                size: 17,
                weight: selected ? FontWeight.w500 : FontWeight.w400,
                color: selected ? ka.ink : ka.inkMuted,
              ),
              child: Text(label, maxLines: 1, textScaler: textScale),
            ),
          ),
        ),
      ],
    );
  }
}

/// The still point: the one red dot marking where you are. It fades;
/// it never travels. Off, it keeps its place (so nothing shifts).
class _StillPoint extends StatelessWidget {
  const _StillPoint({required this.on, required this.size, this.duration});

  final bool on;
  final double size;
  final Duration? duration;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: on ? 1 : 0,
    duration: duration ?? KaMotion.duration(context, KaMotion.base),
    curve: Curves.easeInOut,
    child: KaPivotDot(size: size),
  );
}

/// A word that is a choice: in ink on a soft stone of tone when chosen
/// (the stone fades in), muted on the bare page otherwise.
class _StoneWord extends StatelessWidget {
  const _StoneWord({
    required this.label,
    required this.chosen,
    required this.radius,
    this.fit = false,
    this.padding = const EdgeInsets.symmetric(horizontal: KaSpace.s),
  });

  final String label;
  final bool chosen;
  final double radius;

  /// Fill the slot (a segment) rather than hug the word.
  final bool fit;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final d = KaMotion.duration(context, KaMotion.base);
    final text = AnimatedDefaultTextStyle(
      duration: d,
      curve: Curves.easeInOut,
      style: StillSkin.lit(
        ka,
        size: 15.5,
        weight: chosen ? FontWeight.w500 : FontWeight.w400,
        color: chosen ? ka.ink : ka.inkMuted,
      ),
      child: Text(label, maxLines: 1),
    );
    final face = AnimatedContainer(
      duration: d,
      curve: Curves.easeInOut,
      margin: fit
          ? const EdgeInsets.symmetric(horizontal: 2, vertical: 4)
          : null,
      padding: padding,
      decoration: BoxDecoration(
        color: ka.ink.withValues(
          alpha: chosen ? (ka.isDark ? 0.085 : 0.06) * 1.6 : 0,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: fit ? Alignment.center : null,
      child: fit ? FittedBox(fit: BoxFit.scaleDown, child: text) : text,
    );
    return face;
  }
}

/// Progress as a stroke of ink: faint where it began, full at the
/// present, ending in the still point.
class _StrokePainter extends CustomPainter {
  _StrokePainter({
    required this.value,
    required this.fill,
    required this.track,
    required this.head,
    required this.dot,
    required this.weight,
    required this.rtl,
  });

  final double value;
  final Color fill;
  final Color track;
  final Color head;
  final double dot;
  final double weight;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final w = size.width;
    final line = Paint()
      ..strokeWidth = weight
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(0, y), Offset(w, y), line..color = track);
    if (value <= 0) return;
    final reach = (w - dot / 2) * value;
    final from = rtl ? w : 0.0;
    final to = rtl ? w - reach : reach;
    final shader = LinearGradient(
      colors: [fill.withValues(alpha: 0.3), fill],
    ).createShader(Rect.fromPoints(Offset(from, 0), Offset(to, size.height)));
    canvas.drawLine(
      Offset(from, y),
      Offset(to, y),
      Paint()
        ..strokeWidth = weight
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
    canvas.drawCircle(Offset(to, y), dot / 2, Paint()..color = head);
  }

  @override
  bool shouldRepaint(_StrokePainter old) =>
      old.value != value ||
      old.fill != fill ||
      old.track != track ||
      old.head != head ||
      old.dot != dot ||
      old.weight != weight ||
      old.rtl != rtl;
}
