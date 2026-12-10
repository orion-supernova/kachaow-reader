import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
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

  /// Shows a check (the active sort, say).
  final bool selected;

  /// Accent-tinted, set apart by a separator.
  final bool destructive;
}

/// The Library's popover menu, in place of Material's `showMenu`: a soft
/// frosted card that grows from its anchor, with roomy rows, a check on
/// the selected item and destructive items set apart. Dismisses on any
/// outside tap or Escape.
///
/// [anchor] is the widget it hangs from (its render box); pass [at] to
/// open from a pointer position instead (right-click, long-press).
Future<T?> showLibraryMenu<T>(
  BuildContext context, {
  required List<LibraryMenuItem<T>> items,
  Offset? at,
  double width = 236,
}) {
  final overlay =
      Navigator.of(context, rootNavigator: true).overlay?.context
          .findRenderObject() as RenderBox?;
  final box = context.findRenderObject() as RenderBox?;
  Rect anchor;
  if (at != null || box == null || overlay == null) {
    final p = overlay != null && at != null ? overlay.globalToLocal(at) : (at ?? Offset.zero);
    anchor = Rect.fromLTWH(p.dx, p.dy, 0, 0);
  } else {
    final tl = box.localToGlobal(Offset.zero, ancestor: overlay);
    anchor = tl & box.size;
  }
  return Navigator.of(context, rootNavigator: true).push(
    _MenuRoute<T>(
      anchor: anchor,
      items: items,
      width: width,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      capturedTheme: Theme.of(context),
      icons: context.icons,
    ),
  );
}

class _MenuRoute<T> extends PopupRoute<T> {
  _MenuRoute({
    required this.anchor,
    required this.items,
    required this.width,
    required this.barrierLabel,
    required this.capturedTheme,
    required this.icons,
  });

  final Rect anchor;
  final List<LibraryMenuItem<T>> items;
  final double width;
  final ThemeData capturedTheme;
  final AppIconSet icons;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => Colors.transparent;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 220);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 140);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    const rowH = 46.0;
    final separators = items.any((i) => i.destructive) ? 9.0 : 0.0;
    final height = items.length * rowH + 12 + separators;
    final below = screen.height - pad.bottom - anchor.bottom - 8;
    final openUp = below < height && anchor.top - pad.top > below;
    final top = openUp
        ? math.max(pad.top + 8, anchor.top - height - 6)
        : math.min(anchor.bottom + 6, screen.height - pad.bottom - height - 8);
    final alignRight = anchor.center.dx > screen.width / 2;
    final double left = (alignRight ? anchor.right - width : anchor.left)
        .clamp(8.0, math.max(8.0, screen.width - width - 8));
    final origin = Alignment(
      alignRight ? 1 : -1,
      openUp ? 1 : -1,
    );
    final reduce = MediaQuery.disableAnimationsOf(context);

    return Theme(
      data: capturedTheme,
      child: AppIconScope(
        icons: icons,
        child: Stack(
          children: [
            Positioned(
              left: left,
              top: math.max(pad.top + 8, top),
              width: width,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, child) {
                  final t = reduce
                      ? 1.0
                      : Curves.easeOutCubic.transform(animation.value);
                  return Opacity(
                    opacity: animation.value.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: 0.9 + 0.1 * t,
                      alignment: origin,
                      child: child,
                    ),
                  );
                },
                child: _MenuCard<T>(items: items),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuCard<T> extends StatelessWidget {
  const _MenuCard({required this.items});

  final List<LibraryMenuItem<T>> items;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rows = <Widget>[];
    var separated = false;
    for (final item in items) {
      if (item.destructive && !separated && rows.isNotEmpty) {
        separated = true;
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Container(height: 1, color: ka.hairline),
          ),
        );
      }
      rows.add(_MenuRow<T>(item: item));
    }
    return Material(
      type: MaterialType.transparency,
      child: KaGlass(
        borderRadius: BorderRadius.circular(16),
        opacity: 0.9,
        shadow: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(mainAxisSize: MainAxisSize.min, children: rows),
        ),
      ),
    );
  }
}

class _MenuRow<T> extends StatelessWidget {
  const _MenuRow({required this.item});

  final LibraryMenuItem<T> item;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = item.destructive ? ka.accent : ka.ink;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: KaPressable(
        onTap: () => Navigator.of(context).pop(item.value),
        pressedScale: 1,
        pressedOpacity: 0.6,
        selected: item.selected,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 46,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                if (item.icon != null) ...[
                  Icon(item.icon, size: 18, color: color),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(
                      size: 15,
                      weight: item.selected ? FontWeight.w600 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ),
                if (item.selected) ...[
                  const SizedBox(width: 8),
                  Icon(context.icons.check, size: 17, color: ka.accent),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
