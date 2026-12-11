import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_pressable.dart';

/// The one way the app says "nothing here yet": a piece of art (or a glyph
/// on a soft disc), an editorial Fraunces line saying what this place is
/// for, one sentence of help, and at most one action. Empty states are an
/// invitation, never an error: no grey boxes, no exclamation marks.
class KaEmptyState extends StatelessWidget {
  const KaEmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon,
    this.art,
    this.action,
    this.compact = false,
  });

  final String title;
  final String? message;

  /// A glyph on a soft disc, when there's no [art].
  final IconData? icon;

  /// An illustration above the title (wins over [icon]).
  final Widget? art;

  /// The single way forward (usually a [KaButton]).
  final Widget? action;

  /// Tighter spacing and a smaller title, for empty states inside a list
  /// (no search results) rather than filling a screen.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final glyph = icon;
    final Widget? top =
        art ??
        (glyph == null
            ? null
            : Container(
                width: compact ? 56 : 72,
                height: compact ? 56 : 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [ka.accentSoft, ka.fill],
                    stops: const [0, 1],
                  ),
                ),
                child: Icon(glyph, size: compact ? 24 : 30, color: ka.accent),
              ));
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: KaSpace.xxxl,
        vertical: compact ? KaSpace.huge : KaSpace.xxxl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (top != null) ...[
            ExcludeSemantics(child: top),
            SizedBox(height: compact ? KaSpace.l : KaSpace.xxl),
          ],
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: compact
                  ? ka.display(size: 21).copyWith(height: 1.2)
                  : ka.title1,
            ),
          ),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: KaSpace.s),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: ka.callout,
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: KaSpace.xxl), action!],
        ],
      ),
    );
  }
}

/// A section's title row: the title (a heading for screen readers), an
/// optional quiet [detail] beside it ("9 books"), and an optional
/// trailing text action ("See all").
class KaSectionHeader extends StatelessWidget {
  const KaSectionHeader({
    super.key,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final label = actionLabel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka.title2,
            ),
          ),
        ),
        if (detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(detail!, style: ka.tabular(ka.footnote)),
        ],
        const Spacer(),
        if (label != null && onAction != null)
          KaPressable(
            onTap: onAction,
            pressedScale: 0.95,
            semanticLabel: label,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
                child: Text(
                  label,
                  style: ka.ui(
                    size: 15,
                    weight: FontWeight.w600,
                    color: ka.accent,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// How a [KaTag] is coloured.
enum KaTagTone {
  /// Accent wash, accent text: news ("New").
  accent,

  /// Neutral fill: plain facts ("EPUB").
  neutral,

  /// Solid accent under white text, for sitting on artwork (a cover).
  onArt,

  /// Dark glass under white text, for sitting on artwork.
  onArtQuiet,
}

/// A small label pill: "New" on a cover, a format, a state.
class KaTag extends StatelessWidget {
  const KaTag({
    super.key,
    required this.label,
    this.tone = KaTagTone.accent,
    this.icon,
  });

  final String label;
  final KaTagTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final (Color bg, Color fg) = switch (tone) {
      KaTagTone.accent => (ka.accentSoft, ka.accent),
      KaTagTone.neutral => (ka.fill, ka.inkMuted),
      KaTagTone.onArt => (ka.accentFill, Colors.white),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.55),
        Colors.white,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KaRadius.xs),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11, color: fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka
                  .ui(size: 11, weight: FontWeight.w700, color: fg)
                  .copyWith(letterSpacing: 0.2, height: 1.2),
            ),
          ),
        ],
      ),
    );
  }
}
