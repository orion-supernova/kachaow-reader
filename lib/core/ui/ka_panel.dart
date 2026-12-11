import 'package:flutter/material.dart';

import '../format/letter_case.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_ink.dart';
import 'ka_pressable.dart';

/// Printed structures that replace cards: the chrome band (a strip of
/// paper ruled off from the page), the ruled panel (a block of the page
/// set between rules, in place of a rounded tinted card) and figures (big
/// display numerals over a small-caps label).

/// Which edge of a [KaBand] carries its rule: the edge that faces the
/// page.
enum KaBandEdge { top, bottom }

/// A strip of paper ruled off from the page: the reader's chrome (the
/// title band at the top, the action band at the foot), a pinned header
/// over a scrolling list. Solid paper, so whatever scrolls beneath passes
/// under it cleanly, and one rule along the [edge] that meets the page.
/// No blur, no shadow, no rounded corners.
class KaBand extends StatelessWidget {
  const KaBand({
    super.key,
    required this.child,
    this.edge = KaBandEdge.bottom,
    this.color,
    this.ruleColor,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;

  /// The ruled edge (the one facing the page).
  final KaBandEdge edge;

  /// The paper; the canvas by default (the reader passes its page colour).
  final Color? color;
  final Color? ruleColor;
  final EdgeInsetsGeometry padding;

  /// The band's rule colour in [ka]: ink at a whisper, finer than a
  /// section rule.
  static Color rule(KaTheme ka) =>
      ka.ink.withValues(alpha: ka.isDark ? 0.28 : 0.32);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final side = BorderSide(
      color: ruleColor ?? rule(ka),
      width: KaRules.hairline,
    );
    // Sized by its child (or by its parent's tight constraints, as a
    // backdrop behind controls laid out on top of it).
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? ka.canvas,
        border: edge == KaBandEdge.top
            ? Border(top: side)
            : Border(bottom: side),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// A block of the page set between rules, where an app would draw a
/// rounded tinted card: a section rule over it, a hairline under it, an
/// optional small-caps [eyebrow] (with a [mark] such as the Pro seal at
/// its end) and the content in the page's own colour.
///
/// As a choice (a plan, a tier) give it [selected] and [onTap]: the chosen
/// panel's top rule turns double and the pivot dot leads its eyebrow; the
/// others keep a hairline and a hollow dot. It announces itself as a
/// selectable button.
class KaRuledPanel extends StatelessWidget {
  const KaRuledPanel({
    super.key,
    required this.child,
    this.eyebrow,
    this.mark,
    this.selected,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(vertical: KaSpace.l),
    this.semanticLabel,
    this.accent,
  });

  final Widget child;
  final String? eyebrow;

  /// A mark at the trailing end of the eyebrow line (the seal).
  final Widget? mark;

  /// Null: not a choice. True / false: chosen / not chosen.
  final bool? selected;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final String? semanticLabel;

  /// The colour of the chosen panel's rule and dot (the accent by
  /// default).
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final chosen = selected ?? false;
    final choice = selected != null;
    final ink = ka.ink.withValues(alpha: ka.isDark ? 0.55 : 0.75);
    final top = choice && !chosen
        ? KaRule.hairline(color: ka.hairline)
        : chosen
        ? KaRule.double(color: ka.ink)
        : KaRule.section(color: ink);
    final head = eyebrow == null && mark == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: KaSpace.m),
            child: Row(
              children: [
                if (choice) ...[
                  KaPivotDot(
                    size: KaRules.dot,
                    hollow: !chosen,
                    color: chosen ? (accent ?? ka.accent) : ka.inkFaint,
                  ),
                  const SizedBox(width: KaSpace.s),
                ],
                if (eyebrow != null)
                  Expanded(
                    child: KaSmallCaps(
                      eyebrow!,
                      color: chosen || !choice ? ka.ink : ka.inkMuted,
                      maxLines: 1,
                    ),
                  )
                else
                  const Spacer(),
                ?mark,
              ],
            ),
          );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        top,
        ?head,
        Padding(padding: padding, child: child),
        const KaRule.hairline(),
      ],
    );
    if (onTap == null && semanticLabel == null) return body;
    final labelled = Semantics(
      container: true,
      button: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: choice ? true : null,
      label: semanticLabel,
      child: body,
    );
    if (onTap == null) return labelled;
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.99,
      pressedOpacity: 0.7,
      child: labelled,
    );
  }
}

/// A figure set as type: the [value] in display numerals, the [label] in
/// small capitals beneath it, an optional italic [note] (a comparison, a
/// unit). Stats, a book's "Your reading", a streak.
class KaFigure extends StatelessWidget {
  const KaFigure({
    super.key,
    required this.value,
    required this.label,
    this.note,
    this.size = 30,
    this.color,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });

  final String value;
  final String label;
  final String? note;
  final double size;
  final Color? color;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final align = crossAxisAlignment == CrossAxisAlignment.center
        ? TextAlign.center
        : TextAlign.start;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: crossAxisAlignment,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            textAlign: align,
            style: ka.tabular(ka.displayNumeral(size, color: color ?? ka.ink)),
          ),
          const SizedBox(height: KaSpace.s),
          // Long (Turkish) labels wrap to two lines.
          Text(
            context.upper(label),
            textAlign: align,
            style: ka.smallCaps(size: 11.5),
          ),
          if (note != null && note!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: KaSpace.xxs),
              child: Text(
                note!,
                textAlign: align,
                style: ka.marginNote.copyWith(fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }
}

/// [KaFigure]s side by side, parted by fine vertical rules.
class KaFigureRow extends StatelessWidget {
  const KaFigureRow({
    super.key,
    required this.figures,
    this.padding = const EdgeInsets.symmetric(vertical: KaSpace.l),
  });

  final List<Widget> figures;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final children = <Widget>[];
    for (final (i, f) in figures.indexed) {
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
      padding: padding,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

/// A slip of paper laid over the page: the notices that float above
/// content (an undo after a jump, a one-time hint, the search term lit on
/// the page, a quiet nudge). Raised paper with square shoulders, a
/// hairline edge and a soft shadow; never a frosted pill. With
/// [liveRegion] it is announced when it appears.
class KaSlip extends StatelessWidget {
  const KaSlip({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(
      horizontal: KaSpace.l,
      vertical: KaSpace.s,
    ),
    this.liveRegion = false,
    this.color,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool liveRegion;

  /// The paper; the raised surface by default.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final slip = DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? ka.surfaceRaised,
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(color: ka.hairline, width: KaRules.hairline),
        boxShadow: KaShadows.float(ka),
      ),
      child: Padding(padding: padding, child: child),
    );
    if (!liveRegion) return slip;
    return Semantics(container: true, liveRegion: true, child: slip);
  }
}

/// A choice shown as a picture of itself (a page theme, a reading font, a
/// way of turning pages): the picture in a fine frame with square
/// shoulders, an optional [label] under it. The chosen one is framed in
/// ink, its label in ink with the pivot dot beneath; the others keep a
/// hairline and muted type. No tinted fill, no accent ring.
class KaChoiceFrame extends StatelessWidget {
  const KaChoiceFrame({
    super.key,
    required this.child,
    required this.selected,
    required this.onTap,
    required this.semanticLabel,
    this.label,
    this.badge,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final bool selected;

  final VoidCallback? onTap;
  final String semanticLabel;
  final String? label;

  /// Pinned to the frame's top-right corner (the Pro seal).
  final Widget? badge;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final frame = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(
          color: selected ? ka.ink : ka.hairline,
          width: selected ? KaRules.rule + 0.4 : KaRules.hairline,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(KaRadius.button),
        child: Padding(padding: padding, child: child),
      ),
    );
    final framed = badge == null
        ? frame
        : Stack(
            fit: StackFit.passthrough,
            children: [
              frame,
              Positioned(top: KaSpace.xs, right: KaSpace.xs, child: badge!),
            ],
          );
    return KaPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      pressedScale: 0.96,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            framed,
            if (label != null) ...[
              const SizedBox(height: KaSpace.xs + 1),
              Text(
                label!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: ka.ui(
                  size: 12,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
              ),
            ],
            const SizedBox(height: KaSpace.xxs + 1),
            Center(
              child: KaPivotDot(
                size: 5,
                color: selected ? null : Colors.transparent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
