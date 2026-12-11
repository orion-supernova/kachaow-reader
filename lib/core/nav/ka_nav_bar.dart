import 'package:flutter/material.dart';

import '../haptics.dart';
import '../theme/ka_theme.dart';
import '../ui/ka_ui.dart';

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

/// The phone tab bar: a frosted-glass capsule floating above the home
/// indicator, centred, with content scrolling underneath. The selected tab
/// sits on a soft accent pill that glides between destinations; the others
/// rest in muted ink.
///
/// Each item is a ≥ 44pt hit target and announces itself as a selected /
/// unselected tab to screen readers. The bar takes its own bottom inset into
/// account, so place it flush with the bottom of the screen; [clearance]
/// says how much of the bottom edge it covers.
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

  /// Height of the capsule itself.
  static const double height = 62;

  /// Widest the capsule grows (tablets, landscape).
  static const double maxWidth = 360;

  static const double _pad = 5;

  /// Gap between the capsule and the bottom inset (or the screen edge).
  static double _gap(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom > 0 ? 4 : 14;

  /// Height of the screen's bottom edge the bar covers, including the
  /// system inset: what scrolling content should pad by to clear it.
  static double clearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + _gap(context) + height + 12;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom + _gap(context);
    final width = MediaQuery.sizeOf(context).width;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottom),
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: (width - 40).clamp(0.0, maxWidth),
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: ka.brightness == Brightness.dark ? 0.4 : 0.1,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: KaGlass(
              borderRadius: BorderRadius.circular(height / 2),
              opacity: ka.brightness == Brightness.dark ? 0.72 : 0.8,
              child: Padding(
                padding: const EdgeInsets.all(_pad),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final slot = c.maxWidth / items.length;
                    return Stack(
                      children: [
                        // The selection pill, gliding between slots.
                        AnimatedPositioned(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          curve: Curves.easeOutBack,
                          left: slot * selectedIndex,
                          top: 0,
                          bottom: 0,
                          width: slot,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: ka.accent.withValues(
                                alpha: ka.brightness == Brightness.dark
                                    ? 0.2
                                    : 0.11,
                              ),
                              borderRadius: BorderRadius.circular(
                                (height - _pad * 2) / 2,
                              ),
                            ),
                          ),
                        ),
                        Row(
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
                      ],
                    );
                  },
                ),
              ),
            ),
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
      // The visual layers below are excluded, so the action is declared
      // here: without it VoiceOver / TalkBack / Switch Control could focus
      // the tab but not open it.
      onTap: onTap,
      excludeSemantics: true,
      child: KaPressable(
        onTap: onTap,
        haptic: false,
        pressedScale: 0.92,
        pressedOpacity: 0.8,
        hoverColor: Colors.transparent,
        child: SizedBox.expand(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                switchInCurve: Curves.easeOutBack,
                transitionBuilder: (child, a) =>
                    ScaleTransition(scale: a, child: child),
                child: Icon(
                  selected ? item.activeIcon : item.icon,
                  key: ValueKey(selected),
                  size: 22,
                  color: color,
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                // The small label sits on the accent pill, where accent
                // text falls under AA: the filled accent glyph marks the
                // selection, the label stays in ink.
                style: ka.ui(
                  size: 11,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
                // Like the system tab bars, the label grows only a little
                // with large text (the capsule has a fixed height); the
                // tab's name is still announced in full.
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.3),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
