import 'package:flutter/material.dart';

import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';
import 'ka_pressable.dart';

/// The one way the app says "nothing here yet": a piece of art (or the
/// glyph), a title saying what this place is for (announced as a
/// heading), one sentence of help, and at most one action. Empty states
/// are an invitation, never an error. The face is the style's
/// ([KaSkin.emptyState]).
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
  Widget build(BuildContext context) => KaTheme.of(context).skin.emptyState(
    context,
    KaEmptyStateSpec(
      title: title,
      message: message,
      icon: icon,
      art: art,
      action: action,
      compact: compact,
    ),
  );
}

/// A section's head on a page: the title (announced as a heading), an
/// optional [detail] ("9 books") and an optional trailing text action
/// ("See all"). The face is the style's ([KaSkin.sectionHeader]): a
/// running head with a hairline in Letterpress, a display title with an
/// accent action in Lamplit.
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
    final label = actionLabel;
    return KaTheme.of(context).skin.sectionHeader(
      context,
      KaSectionHeaderSpec(
        title: title,
        detail: detail,
        actionLabel: label,
        action: label == null || onAction == null
            ? null
            : (face) => KaPressable(
                onTap: onAction,
                pressedScale: 0.95,
                semanticLabel: label,
                child: ExcludeSemantics(child: face),
              ),
      ),
    );
  }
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
  Widget build(BuildContext context) => KaTheme.of(
    context,
  ).skin.tag(context, KaTagSpec(label: label, tone: tone, icon: icon));
}
