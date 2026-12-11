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
    this.inset = 0,
  });

  final Widget child;

  /// The ruled edge (the one facing the page).
  final KaBandEdge edge;

  /// The paper; the canvas by default (the reader passes its page colour).
  final Color? color;
  final Color? ruleColor;
  final EdgeInsetsGeometry padding;

  /// How far the rule stays in from the band's sides.
  final double inset;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rule = KaRule.hairline(
      color: ruleColor ?? ka.ink.withValues(alpha: ka.isDark ? 0.28 : 0.32),
      indent: inset,
      endIndent: inset,
    );
    return ColoredBox(
      color: color ?? ka.canvas,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (edge == KaBandEdge.top) rule,
          Padding(padding: padding, child: child),
          if (edge == KaBandEdge.bottom) rule,
        ],
      ),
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
