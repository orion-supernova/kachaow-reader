import 'package:flutter/material.dart';

import '../theme/ka_skin.dart';
import '../theme/ka_style.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_pressable.dart';

/// Structures that hold content: the chrome band, the panel, the hero
/// panel, figures, slips and picture choices. Each asks the active
/// style's skin for its face.

/// A strip of chrome set off from the page: the reader's chrome (the
/// title band at the top, the action band at the foot), a pinned header
/// over a scrolling list. Solid, so whatever scrolls beneath passes under
/// it cleanly; how it parts from the page at its [edge] is the style's
/// ([KaSkin.band]): a rule in Letterpress, a soft shadow in Lamplit.
class KaBand extends StatelessWidget {
  const KaBand({
    super.key,
    required this.child,
    this.edge = KaBandEdge.bottom,
    this.role = KaBandRole.header,
    this.color,
    this.ruleColor,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;

  /// The edge that faces the page.
  final KaBandEdge edge;

  /// What the band is for (the reader's title strip, its foot). Controls
  /// inside it can read it ([KaBandScope]).
  final KaBandRole role;

  /// The material; the canvas by default (the reader passes its page
  /// colour).
  final Color? color;
  final Color? ruleColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => KaTheme.of(context).skin.band(
    context,
    KaBandSpec(
      child: KaBandScope(role: role, child: child),
      edge: edge,
      role: role,
      color: color,
      ruleColor: ruleColor,
      padding: padding,
    ),
  );
}

/// A block of related content: a stats section, a plan, the Pro card. An
/// optional [eyebrow] label (with a [mark] such as the Pro seal at its
/// end) over the content. How it is held is the style's
/// ([KaSkin.panel]): set between rules in Letterpress, a cushion in
/// Lamplit.
///
/// As a choice (a plan, a tier) give it [selected] and [onTap]: it
/// announces itself as a selectable button, and the style marks the
/// chosen one (a double rule and the dot; an accent ring and a radio).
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
    final choice = selected != null;
    final body = KaTheme.of(context).skin.panel(
      context,
      KaPanelSpec(
        child: child,
        eyebrow: eyebrow,
        mark: mark,
        selected: selected,
        padding: padding,
        accent: accent,
      ),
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

/// The stage of a page's main object: the "You left off here" spread on
/// Home, a book's title page. The style decides how it is lit
/// ([KaSkin.heroPanel]): Lamplit sets it on a cushion washed with the
/// cover's colour ([tone]) and lit from the book's corner; Letterpress
/// opens it with an [eyebrow] in small capitals over a section rule.
class KaHeroPanel extends StatelessWidget {
  const KaHeroPanel({
    super.key,
    required this.child,
    this.tone,
    this.eyebrow,
    this.eyebrowTone = KaTagTone.accent,
  });

  final Widget child;

  /// The colour of the object on stage (a cover's tone).
  final Color? tone;

  /// What the stage is ("You left off here").
  final String? eyebrow;

  /// The eyebrow's colour role (the stage's flag, or a quiet caption).
  final KaTagTone eyebrowTone;

  @override
  Widget build(BuildContext context) => KaTheme.of(context).skin.heroPanel(
    context,
    KaHeroPanelSpec(
      child: child,
      tone: tone,
      eyebrow: eyebrow,
      eyebrowTone: eyebrowTone,
    ),
  );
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
            context.labelCase(label),
            textAlign: align,
            style: ka.label(size: 11.5),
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

/// [KaFigure]s side by side ([KaSkin.figureRow]): parted by fine vertical
/// rules in Letterpress, each in its own soft well in Lamplit.
class KaFigureRow extends StatelessWidget {
  const KaFigureRow({
    super.key,
    required this.figures,
    this.padding = const EdgeInsets.symmetric(vertical: KaSpace.l),
  });

  final List<Widget> figures;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => KaTheme.of(context).skin.figureRow(
    context,
    KaFigureRowSpec(figures: figures, padding: padding),
  );
}

/// A slip laid over the page: the notices that float above content (an
/// undo after a jump, a one-time hint, the search term lit on the page, a
/// quiet nudge, toasts). The material is the style's ([KaSkin.slip]).
/// With [liveRegion] it is announced when it appears.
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
    final slip = KaTheme.of(context).skin.slip(
      context,
      KaSlipSpec(child: child, padding: padding, color: color),
    );
    if (!liveRegion) return slip;
    return Semantics(container: true, liveRegion: true, child: slip);
  }
}

/// A choice shown as a picture of itself (a page theme, a reading font, a
/// way of turning pages, an app style): the picture, an optional [label]
/// under it. How the chosen one is marked is the style's
/// ([KaSkin.choiceFrame]): framed in ink with the pivot dot in
/// Letterpress, ringed in the accent in Lamplit.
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
    return KaPressable(
      onTap: onTap,
      selected: selected,
      semanticLabel: semanticLabel,
      pressedScale: 0.96,
      child: ExcludeSemantics(
        child: KaTheme.of(context).skin.choiceFrame(
          context,
          KaChoiceFrameSpec(
            child: child,
            selected: selected,
            label: label,
            badge: badge,
            padding: padding,
          ),
        ),
      ),
    );
  }
}
