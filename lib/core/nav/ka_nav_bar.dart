import 'package:flutter/material.dart';

import '../haptics.dart';
import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';
import '../ui/ka_ui.dart';

export '../theme/ka_skin.dart' show KaNavItem;

/// The phone tab bar. The component owns what every style keeps: each
/// destination is a labelled button announcing whether it is selected,
/// at least a 44pt target, with a haptic tick; labels grow with the text
/// size (clamped at 160%) and the bar grows with them. What it looks like
/// — and where in the bottom edge it floats — is the style's
/// ([KaSkin.navBar]): Lamplit's ribbon dock, Letterpress's running foot
/// of words.
///
/// Place it flush with the bottom of the screen, full width;
/// [clearance] says how much of the bottom edge it covers, so scrolling
/// content can pad by it.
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

  /// Height of the screen's bottom edge the bar covers, including the
  /// system inset: what scrolling content should pad by to clear it.
  static double clearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom +
      KaTheme.of(context).skin.navBarExtent(context);

  @override
  Widget build(BuildContext context) {
    final skin = KaTheme.of(context).skin;
    return skin.navBar(
      context,
      KaNavBarSpec(
        items: items,
        selectedIndex: selectedIndex,
        textScale: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
        tab: (i, face) => _KaNavTab(
          label: items[i].label,
          selected: i == selectedIndex,
          onTap: () {
            if (i == selectedIndex) return;
            Haptics.tick();
            onSelected(i);
          },
          child: face,
        ),
      ),
    );
  }
}

/// A tab's target: the semantics, the tap and the press around the
/// style's face.
class _KaNavTab extends StatelessWidget {
  const _KaNavTab({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final feel = ka.skin.tabPress(ka);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      // The visual layers below are excluded, so the action is declared
      // here: without it VoiceOver / TalkBack / Switch Control could focus
      // the tab but not open it.
      onTap: onTap,
      excludeSemantics: true,
      child: KaPressable(
        onTap: onTap,
        haptic: false,
        pressedScale: feel.scale,
        pressedOpacity: feel.opacity,
        hoverColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: KaA11y.minTarget(context)),
          child: SizedBox.expand(child: child),
        ),
      ),
    );
  }
}
