import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_ink.dart';
import 'ka_pressable.dart';
import 'ka_surfaces.dart';

/// Anchored popovers: one material and one way of opening for every menu
/// that hangs from a button (the reader's mode picker and choice menus,
/// the Line Guide menu, the library's sort, add and book menus).
///
/// The material is the sheet's paper ([KaSheet] with square shoulders and
/// a straight edge), lifted off the page by a soft shadow and closed with
/// a section rule along the edge nearest its button. Rows are type on
/// paper: the chosen one is led by the pivot dot, a destructive one is set
/// in the accent below a hairline. Nothing is tinted or rounded.

/// The popover material on its own. [showKaPopover] wraps its content in
/// it; use it directly for a card that is laid out by hand.
class KaPopover extends StatelessWidget {
  const KaPopover({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: KaSpace.xs),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.xs),
        boxShadow: KaShadows.of(ka, KaElevation.overlay),
      ),
      child: KaSheet(
        deckle: false,
        grabber: false,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// One choice in a popover menu ([showKaMenu], [KaMenu]).
class KaMenuItem<T> {
  const KaMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// The current choice (the active sort, the dimming level): led by the
  /// pivot dot and set in a heavier weight.
  final bool selected;

  /// Set in the accent, below a hairline that parts it from the rest.
  final bool destructive;
}

/// A menu row: a word on the page with an optional glyph at the trailing
/// edge, the pivot dot before it when [selected]. 48pt tall at least.
class KaMenuRow extends StatelessWidget {
  const KaMenuRow({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.destructive = false,
    this.trailing,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool selected;
  final bool destructive;

  /// In place of [icon] (a shortcut hint, a value).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = destructive ? ka.accent : ka.ink;
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      selected: selected,
      semanticLabel: label,
      child: ExcludeSemantics(
        child: ConstrainedBox(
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
                  child: selected
                      ? const Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: KaPivotDot(size: KaRules.dot - 1),
                        )
                      : null,
                ),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ka
                        .serif(size: 16, color: color)
                        .copyWith(
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w400,
                          height: 1.25,
                        ),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: KaSpace.m),
                  trailing!,
                ] else if (icon != null) ...[
                  const SizedBox(width: KaSpace.m),
                  Icon(
                    icon,
                    size: 18,
                    color: destructive ? color : ka.inkMuted,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The rows of a popover menu: hairlines between entries, destructive
/// entries parted from the rest by a section rule. Tapping a row pops the
/// route with its value.
class KaMenu<T> extends StatelessWidget {
  const KaMenu({super.key, required this.items, this.onSelected});

  final List<KaMenuItem<T>> items;

  /// Called with the chosen value; defaults to popping the route with it.
  final ValueChanged<T>? onSelected;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    var parted = false;
    for (final (i, item) in items.indexed) {
      if (i > 0) {
        if (item.destructive && !parted) {
          parted = true;
          rows.add(
            const Padding(
              padding: EdgeInsets.symmetric(
                horizontal: KaSpace.l,
                vertical: KaSpace.xs,
              ),
              child: KaRule.section(),
            ),
          );
        } else {
          rows.add(
            const KaRule.hairline(indent: KaSpace.l, endIndent: KaSpace.l),
          );
        }
      }
      rows.add(
        KaMenuRow(
          label: item.label,
          icon: item.icon,
          selected: item.selected,
          destructive: item.destructive,
          onTap: () => onSelected != null
              ? onSelected!(item.value)
              : Navigator.of(context).pop(item.value),
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

/// Opens a popover beside [anchor] (a global rect: the button that opened
/// it; [Rect.zero] or null centres it): above the anchor when it sits in
/// the lower half of the window, below it otherwise, aligned with whichever
/// of its edges is nearer the window's side, and always inside the safe
/// area. It fades and grows a little out of its anchor; under reduce
/// motion it simply appears. Resolves with the value it was popped with.
Future<T?> showKaPopover<T>(
  BuildContext context, {
  Rect? anchor,
  required WidgetBuilder builder,
  double maxWidth = 280,
  double maxHeight = double.infinity,
  Color? barrierColor,
  bool material = true,
}) {
  final reduce = KaMotion.reduced(context);
  final from = anchor == null || anchor == Rect.zero ? null : anchor;
  // A popover keeps the theme of the place it was opened from (the
  // reader's page theme, the library's).
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context, rootNavigator: true).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? Colors.transparent,
    transitionDuration: reduce ? Duration.zero : KaMotion.quick,
    pageBuilder: (popContext, _, _) {
      Widget card = Builder(builder: builder);
      if (material) card = KaPopover(child: card);
      final laid = from == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(KaSpace.xxl),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: maxWidth,
                    maxHeight: maxHeight,
                  ),
                  child: card,
                ),
              ),
            )
          : KaAnchoredLayout(
              anchor: from,
              maxWidth: maxWidth,
              maxHeight: maxHeight,
              child: card,
            );
      return themes.wrap(laid);
    },
    transitionBuilder: (context, animation, _, child) {
      if (reduce) return child;
      final t = CurvedAnimation(
        parent: animation,
        curve: KaMotion.standard,
        reverseCurve: KaMotion.exit,
      );
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: from == null
              ? Alignment.center
              : KaAnchoredLayout.growFrom(context, from),
          scale: Tween(begin: 0.94, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// Opens a popover menu of [items] beside [anchor]; resolves to the chosen
/// value, or null when dismissed.
Future<T?> showKaMenu<T>(
  BuildContext context, {
  Rect? anchor,
  required List<KaMenuItem<T>> items,
  double width = 248,
}) => showKaPopover<T>(
  context,
  anchor: anchor,
  maxWidth: width,
  builder: (context) => SizedBox(
    width: width,
    child: SingleChildScrollView(child: KaMenu<T>(items: items)),
  ),
);

/// Lays a popover out beside its [anchor] (global): above it when the
/// anchor sits in the lower half of the window, below it otherwise; its
/// trailing edge in line with the anchor's when the anchor is on the
/// trailing half, its leading edge otherwise; always inside the safe area.
class KaAnchoredLayout extends StatelessWidget {
  const KaAnchoredLayout({
    super.key,
    required this.anchor,
    required this.child,
    this.maxWidth = 420,
    this.maxHeight = double.infinity,
    this.gap = 10,
  });

  final Rect anchor;
  final Widget child;
  final double maxWidth;
  final double maxHeight;
  final double gap;

  /// Where a popover beside [anchor] grows from, for a scale-in.
  static Alignment growFrom(BuildContext context, Rect anchor) {
    final size = MediaQuery.sizeOf(context);
    if (size.isEmpty) return Alignment.center;
    final x = (anchor.center.dx / size.width) * 2 - 1;
    final above = anchor.center.dy > size.height / 2;
    return Alignment(x.clamp(-1.0, 1.0), above ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    return CustomSingleChildLayout(
      delegate: _BesideAnchor(
        anchor: anchor,
        padding: pad,
        gap: gap,
        maxWidth: math.min(maxWidth, size.width - 24),
        maxHeight: maxHeight,
      ),
      child: child,
    );
  }
}

class _BesideAnchor extends SingleChildLayoutDelegate {
  _BesideAnchor({
    required this.anchor,
    required this.padding,
    required this.gap,
    required this.maxWidth,
    required this.maxHeight,
  });

  final Rect anchor;
  final EdgeInsets padding;
  final double gap;
  final double maxWidth;
  final double maxHeight;

  static const double _margin = 12;

  bool _above(Size size) => anchor.center.dy > size.height / 2;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final room = _above(size)
        ? anchor.top - gap - padding.top - _margin
        : size.height - padding.bottom - _margin - anchor.bottom - gap;
    return BoxConstraints(
      maxWidth: math.max(0, maxWidth),
      maxHeight: math.max(0, math.min(maxHeight, room)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final trailing = anchor.center.dx >= size.width / 2;
    final ideal = trailing ? anchor.right + 4 - child.width : anchor.left - 4;
    final double x = ideal.clamp(
      _margin,
      math.max(_margin, size.width - child.width - _margin),
    );
    final y = _above(size)
        ? anchor.top - gap - child.height
        : anchor.bottom + gap;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_BesideAnchor old) =>
      old.anchor != anchor ||
      old.padding != padding ||
      old.gap != gap ||
      old.maxWidth != maxWidth ||
      old.maxHeight != maxHeight;
}
