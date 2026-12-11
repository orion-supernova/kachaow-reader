import 'package:flutter/material.dart';

import '../format/letter_case.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_ink.dart';
import 'ka_pressable.dart';

/// The one way the app says "nothing here yet": a piece of art (or the
/// glyph standing in a ring of ink, the pivot dot beside it), a line in
/// the display face saying what this place is for, one sentence of help
/// set in italic serif, and at most one action. Empty states are an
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

  /// A glyph in a ring, when there's no [art].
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
    final ring = compact ? 52.0 : 68.0;
    final Widget? top =
        art ??
        (glyph == null
            ? null
            : SizedBox(
                width: ring + KaSpace.s,
                height: ring,
                child: Stack(
                  children: [
                    Container(
                      width: ring,
                      height: ring,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ka.ink.withValues(alpha: 0.6),
                          width: KaRules.rule,
                        ),
                      ),
                      child: Icon(
                        glyph,
                        size: compact ? 22 : 28,
                        color: ka.ink,
                      ),
                    ),
                    const Positioned(
                      right: 0,
                      bottom: KaSpace.xs,
                      child: KaPivotDot(size: 9),
                    ),
                  ],
                ),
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
                  ? ka
                        .display(size: 22, weight: FontWeight.w500)
                        .copyWith(height: 1.2)
                  : ka
                        .display(size: 28, weight: FontWeight.w500)
                        .copyWith(height: 1.12),
            ),
          ),
          if (message != null && message!.trim().isNotEmpty) ...[
            const SizedBox(height: KaSpace.s + 2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                message!,
                textAlign: TextAlign.center,
                style: ka.serif(
                  size: 16,
                  color: ka.inkMuted,
                  style: FontStyle.italic,
                ),
              ),
            ),
          ],
          if (action != null) ...[const SizedBox(height: KaSpace.xxl), action!],
        ],
      ),
    );
  }
}

/// A section's masthead, set like a running head in a book: the title in
/// the display face, a hairline running from it to the edge, an optional
/// italic [detail] note ("9 books") at the line's end, and an optional
/// trailing text action ("See all", led by the pivot dot).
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
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          flex: 6,
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka
                  .display(size: 22, weight: FontWeight.w500)
                  .copyWith(height: 1.15),
            ),
          ),
        ),
        const SizedBox(width: KaSpace.m),
        const Expanded(flex: 2, child: KaRule.hairline()),
        if (detail != null) ...[
          const SizedBox(width: KaSpace.s),
          Text(detail!, style: ka.tabular(ka.marginNote)),
        ],
        if (label != null && onAction != null) ...[
          const SizedBox(width: KaSpace.s),
          KaPressable(
            onTap: onAction,
            pressedScale: 0.95,
            semanticLabel: label,
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: KaSpace.s),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const KaPivotDot(size: 6),
                    const SizedBox(width: KaSpace.xs + 2),
                    Text(
                      context.upper(label),
                      style: ka.smallCaps(size: 13, color: ka.ink),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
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
      KaTagTone.accent => (Colors.transparent, ka.accent),
      KaTagTone.neutral => (Colors.transparent, ka.inkMuted),
      KaTagTone.onArt => (ka.accentFill, Colors.white),
      KaTagTone.onArtQuiet => (
        Colors.black.withValues(alpha: 0.55),
        Colors.white,
      ),
    };
    final onArt = tone == KaTagTone.onArt || tone == KaTagTone.onArtQuiet;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: onArt ? 6 : 0, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KaRadius.button / 1.5),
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
              context.upper(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.smallCaps(size: 12, color: fg, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
