import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import 'pro_glyphs.dart';

/// The one Pro marker, used on every Pro feature wherever it appears
/// (settings rows, menus, sheets, tier headers, export buttons…).
///
/// It is shown to everyone, in two moods:
///  * free (locked): an accent-outlined pill with the sparkle and "PRO",
///    saying "this is Pro, tap to unlock";
///  * Pro (unlocked): the same pill filled in the accent, white sparkle
///    and wordmark, with one gentle shimmer when it first appears, saying
///    "this is Pro and it's yours". No shimmer under reduced motion.
///
/// [unlocked] defaults to the live entitlement ([proStatusProvider]).
/// With a [feature], tapping a locked badge opens the paywall for it (rows
/// that already gate their own tap can leave it out). [compact] draws the
/// sparkle alone in a small disc for tight spots such as icon buttons.
class ProBadge extends ConsumerStatefulWidget {
  const ProBadge({
    super.key,
    this.unlocked,
    this.feature,
    this.compact = false,
    this.onDark = false,
  });

  final bool? unlocked;
  final ProFeature? feature;
  final bool compact;

  /// Sits on a dark night panel (the paywall, the Pro card).
  final bool onDark;

  @override
  ConsumerState<ProBadge> createState() => _ProBadgeState();
}

class _ProBadgeState extends ConsumerState<ProBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  bool _shone = false;

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  /// One sweep the first time this badge shows up unlocked.
  void _maybeShine(bool unlocked) {
    if (!unlocked || _shone) return;
    _shone = true;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _shine.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool live = ref.watch(proStatusProvider);
    final unlocked = widget.unlocked ?? live;
    _maybeShine(unlocked);
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final accent = ka.accent;
    final compact = widget.compact;

    final Color fg;
    final Decoration decoration;
    if (unlocked) {
      fg = Colors.white;
      decoration = BoxDecoration(
        shape: compact ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: compact
            ? null
            : BorderRadius.circular(KaTheme.radiusPill),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(accent, Colors.white, 0.14)!, accent],
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 1.5),
          ),
        ],
      );
    } else {
      fg = widget.onDark ? const Color(0xFFF4EFE6) : accent;
      decoration = BoxDecoration(
        shape: compact ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: compact
            ? null
            : BorderRadius.circular(KaTheme.radiusPill),
        color: widget.onDark
            ? Colors.white.withValues(alpha: 0.08)
            : (compact ? ka.surfaceRaised : accent.withValues(alpha: 0.10)),
        border: Border.all(
          color: widget.onDark
              ? Colors.white.withValues(alpha: 0.18)
              : accent.withValues(alpha: 0.38),
          width: 0.8,
        ),
      );
    }

    final glyph = Icon(
      unlocked ? KaGlyphs.sparkleFill : KaGlyphs.sparkle,
      size: compact ? 10 : 10.5,
      color: fg,
    );

    Widget badge = Container(
      key: ValueKey(unlocked ? 'pro-badge-unlocked' : 'pro-badge-locked'),
      width: compact ? 18 : null,
      height: compact ? 18 : null,
      alignment: compact ? Alignment.center : null,
      padding: compact ? null : const EdgeInsets.fromLTRB(6, 2.5, 7.5, 2.5),
      decoration: decoration,
      child: compact
          ? glyph
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                glyph,
                const SizedBox(width: 3),
                Text(
                  l10n.vo4BadgePro,
                  style: ka
                      .ui(size: 9.5, weight: FontWeight.w800, color: fg)
                      .copyWith(
                        letterSpacing: 0.9,
                        height: 1.2,
                        decoration: TextDecoration.none,
                      ),
                ),
              ],
            ),
    );

    if (unlocked) {
      badge = AnimatedBuilder(
        animation: _shine,
        builder: (context, child) {
          final t = _shine.value;
          if (t == 0 || t == 1) return child!;
          // A soft band of light crossing the pill once.
          final x = -1.6 + 3.2 * Curves.easeInOut.transform(t);
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment(x - 0.6, -0.4),
              end: Alignment(x + 0.6, 0.4),
              colors: [
                Colors.white.withValues(alpha: 0),
                Colors.white.withValues(alpha: 0.55),
                Colors.white.withValues(alpha: 0),
              ],
            ).createShader(rect),
            child: child,
          );
        },
        child: badge,
      );
    }

    // Unlocking is a small moment: cross-fade and settle between moods.
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    badge = AnimatedSwitcher(
      duration: Duration(milliseconds: reduce ? 0 : 260),
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: 0.85, end: 1.0).animate(a),
          child: child,
        ),
      ),
      child: badge,
    );

    final label = unlocked ? l10n.proBadgeUnlocked : l10n.proBadgeLocked;
    final feature = widget.feature;
    if (!unlocked && feature != null) {
      return KaPressable(
        onTap: () => ProPaywall.presenter(context, feature),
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
