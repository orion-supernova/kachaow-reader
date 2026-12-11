import 'package:flutter/material.dart';

import '../../core/ui/ka_ui.dart';

/// One entry of a [showLibraryMenu] popover.
class LibraryMenuItem<T> {
  const LibraryMenuItem({
    required this.value,
    required this.label,
    this.icon,
    this.selected = false,
    this.destructive = false,
  });

  final T value;
  final String label;
  final IconData? icon;

  /// The current choice (the active sort, say): led by the pivot dot.
  final bool selected;

  /// Set in the accent, parted from the rest by a rule.
  final bool destructive;
}

/// The Library's popover menu: the shared popover ([showKaMenu]), paper
/// with a ruled edge growing from its anchor, the chosen item led by the
/// pivot dot and destructive items set apart. Dismisses on any outside
/// tap or Escape.
///
/// [context] is the widget it hangs from (its render box); pass [at] to
/// open from a pointer position instead (right-click, long-press).
Future<T?> showLibraryMenu<T>(
  BuildContext context, {
  required List<LibraryMenuItem<T>> items,
  Offset? at,
  double width = 236,
}) {
  final box = context.findRenderObject() as RenderBox?;
  final Rect anchor;
  if (at != null || box == null || !box.hasSize) {
    final p = at ?? Offset.zero;
    anchor = Rect.fromLTWH(p.dx, p.dy, 0, 0);
  } else {
    anchor = box.localToGlobal(Offset.zero) & box.size;
  }
  return showKaMenu<T>(
    context,
    anchor: anchor,
    width: width,
    items: [
      for (final i in items)
        KaMenuItem<T>(
          value: i.value,
          label: i.label,
          icon: i.icon,
          selected: i.selected,
          destructive: i.destructive,
        ),
    ],
  );
}
