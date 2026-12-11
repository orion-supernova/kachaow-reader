import 'package:flutter/material.dart';

import '../format/letter_case.dart';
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

  /// Glyphs for places that show them (the desktop sidebar); the phone
  /// tab bar is set in words alone.
  final IconData icon;
  final IconData activeIcon;
  final String label;
}

/// The phone tab bar, set as type: the destinations as words in small
/// capitals along the foot of the page, under a rule, like the running
/// foot of a book. The current one is in ink with the red pivot dot above
/// it; when you change tabs the dot glides to the new word. The others
/// rest in muted ink. No icons, no pill, no glass.
///
/// Each word is a ≥ 44pt hit target spanning its share of the bar and
/// announces itself as a selected / unselected tab. Words grow with the
/// text size (up to 160%) and then shrink to fit rather than truncate, and
/// the bar grows taller with them. Place it flush with the bottom of the
/// screen; [clearance] says how much of the bottom edge it covers.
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

  /// Height of the bar above the system inset at standard text size.
  static const double height = 58;

  /// Widest the row of words grows (tablets, landscape).
  static const double maxWidth = 520;

  static double _textScale(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6).scale(1);

  static double _barHeight(BuildContext context) =>
      height + (_textScale(context) - 1) * 18;

  /// Height of the screen's bottom edge the bar covers, including the
  /// system inset: what scrolling content should pad by to clear it.
  static double clearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + _barHeight(context);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final barH = _barHeight(context);
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: ka.ink.withValues(alpha: ka.isDark ? 0.4 : 0.6),
            width: KaRules.rule,
          ),
        ),
      ),
      child: KaPaper(
        vignette: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: SizedBox(
            height: barH,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: maxWidth),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final slot = c.maxWidth / items.length;
                    return Stack(
                      children: [
                        // The pivot dot, gliding between words.
                        AnimatedPositioned(
                          duration: KaMotion.duration(context, KaMotion.slow),
                          curve: KaMotion.glide,
                          left:
                              slot * selectedIndex + slot / 2 - KaRules.dot / 2,
                          top: KaSpace.s + 2,
                          width: KaRules.dot,
                          height: KaRules.dot,
                          child: const KaPivotDot(),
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
        pressedScale: 0.94,
        pressedOpacity: 0.7,
        hoverColor: Colors.transparent,
        child: SizedBox.expand(
          child: Padding(
            padding: const EdgeInsets.only(
              top: KaSpace.l + 2,
              left: KaSpace.xs,
              right: KaSpace.xs,
            ),
            child: Align(
              alignment: Alignment.topCenter,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedDefaultTextStyle(
                  duration: KaMotion.duration(context, KaMotion.quick),
                  style: ka.smallCaps(
                    size: 15,
                    weight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? ka.ink : ka.inkMuted,
                  ),
                  child: Text(
                    context.upper(item.label),
                    maxLines: 1,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.6),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
