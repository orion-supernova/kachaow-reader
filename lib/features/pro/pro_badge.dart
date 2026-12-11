import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';

/// The one Pro marker, used on every Pro feature wherever it appears
/// (settings rows, menus, sheets, tier headers, export buttons, locked
/// fonts and themes): the Ka-Chaow seal ([KaMark.seal]) and the word "Pro"
/// in small capitals.
///
/// It is shown to everyone, in two moods:
///  * free (locked): the seal as a ring, saying "this is Pro, tap to
///    unlock";
///  * Pro (unlocked): the seal solid, saying "this is Pro and it's yours".
///    The change between moods cross-fades (at once under reduce motion).
///
/// [unlocked] defaults to the live entitlement ([proStatusProvider]).
/// With a [feature], tapping a locked badge opens the paywall for it (rows
/// that already gate their own tap can leave it out). [compact] draws the
/// seal alone, for tight spots such as icon buttons. [ultra] shows the
/// Ultra seal (scalloped edge) and its name instead.
class ProBadge extends ConsumerWidget {
  const ProBadge({
    super.key,
    this.unlocked,
    this.feature,
    this.compact = false,
    this.onDark = false,
    this.ultra = false,
  });

  final bool? unlocked;
  final ProFeature? feature;
  final bool compact;

  /// Sits on a dark night panel (the paywall, the Pro card).
  final bool onDark;

  /// The Ultra tier's seal.
  final bool ultra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool live = ref.watch(proStatusProvider);
    final unlocked = this.unlocked ?? live;
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final ink = onDark ? (ka.isDark ? ka.ink : ka.canvas) : ka.ink;
    final seal = KaMark(
      ultra ? KaMarkKind.ultraSeal : KaMarkKind.seal,
      size: compact ? 18 : 15,
      filled: unlocked,
      color: ink,
    );
    Widget badge = Row(
      key: ValueKey(unlocked ? 'pro-badge-unlocked' : 'pro-badge-locked'),
      mainAxisSize: MainAxisSize.min,
      children: [
        seal,
        if (!compact) ...[
          const SizedBox(width: KaSpace.xs),
          Text(
            context.upper(ultra ? l10n.uxTierUltra : l10n.vo4BadgePro),
            style: ka.smallCaps(
              size: 12,
              weight: FontWeight.w700,
              color: unlocked ? ink : ink.withValues(alpha: 0.82),
            ),
          ),
        ],
      ],
    );

    // Unlocking is a small moment: cross-fade between moods.
    badge = AnimatedSwitcher(
      duration: KaMotion.duration(context, KaMotion.base),
      child: badge,
    );

    final label = unlocked ? l10n.proBadgeUnlocked : l10n.proBadgeLocked;
    final f = feature;
    if (!unlocked && f != null) {
      return KaPressable(
        onTap: () => ProPaywall.presenter(context, f),
        pressedScale: 0.9,
        semanticLabel: label,
        child: ExcludeSemantics(child: badge),
      );
    }
    return Semantics(
      label: label,
      child: ExcludeSemantics(child: badge),
    );
  }
}
