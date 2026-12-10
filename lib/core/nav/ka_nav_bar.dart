import 'package:flutter/material.dart';

import '../haptics.dart';
import '../theme/ka_theme.dart';

/// One destination in a [KaNavBar].
class KaNavItem {
  const KaNavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });

  /// Outline glyph at rest; [activeIcon] (filled) when selected.
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// The phone tab bar, in the app's quiet chrome rather than stock Material:
/// a [KaTheme.surface] strip under a single hairline, muted glyphs at rest,
/// and the selected tab in accent with a short accent rule above it — the
/// same "one saturated mark" language as the ORP pivot.
///
/// Each item is a full-height, ≥ 44pt hit target and announces itself as a
/// selected/unselected tab to screen readers.
class KaNavBar extends StatelessWidget {
  const KaNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<KaNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Height of the bar above the bottom safe-area inset.
  static const double height = 58;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ka.surface,
        border: Border(top: BorderSide(color: ka.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              for (final (i, item) in items.indexed)
                Expanded(
                  child: _KaNavButton(
                    item: item,
                    selected: i == selectedIndex,
                    onTap: () {
                      if (i == selectedIndex) return;
                      Haptics.tick();
                      onSelected(i);
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KaNavButton extends StatelessWidget {
  const _KaNavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final KaNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final color = selected ? ka.accent : ka.inkMuted;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkResponse(
          onTap: onTap,
          // A soft, contained splash instead of Material's full ink wash.
          radius: 32,
          highlightShape: BoxShape.circle,
          child: Stack(
            fit: StackFit.expand,
            alignment: Alignment.center,
            children: [
              // The accent rule: grows in from the centre on selection.
              Positioned(
                top: 0,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  width: selected ? 22 : 0,
                  height: 2,
                  decoration: BoxDecoration(
                    color: ka.accent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      selected ? item.activeIcon : item.icon,
                      key: ValueKey(selected),
                      size: 22,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka
                        .ui(
                          size: 10.5,
                          weight: selected ? FontWeight.w700 : FontWeight.w500,
                        )
                        .copyWith(color: color, letterSpacing: 0.3),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
