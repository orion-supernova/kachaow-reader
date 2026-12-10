import 'package:flutter/material.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../l10n/app_localizations.dart';
import 'preview_paint.dart';

/// The frames previews sit in: a card with an optional "Try it" pill, and
/// selectable tiles that show what each choice looks like.

/// A small pill that opens a preview's interactive demo.
class TryItPill extends StatelessWidget {
  const TryItPill({super.key, required this.onTap, this.onPaper = false});

  final VoidCallback onTap;

  /// Sits over a reading surface rather than the app's chrome.
  final bool onPaper;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.92,
      semanticLabel: l10n.pv3TryIt,
      borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      child: Container(
        height: 28,
        padding: const EdgeInsets.fromLTRB(8, 0, 11, 0),
        decoration: BoxDecoration(
          color: dark
              ? Colors.white.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(KaTheme.radiusPill),
          boxShadow: dark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(context.icons.play, size: 13, color: ka.accent),
            const SizedBox(width: 4),
            ExcludeSemantics(
              child: Text(
                l10n.pv3TryIt,
                style: ka.ui(
                  size: 12,
                  weight: FontWeight.w700,
                  color: dark ? Colors.white : ka.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A preview in a rounded card, [height] tall, with a "Try it" pill in the
/// corner when there's a demo. Tapping anywhere on it opens the demo too.
class PreviewCard extends StatelessWidget {
  const PreviewCard({
    super.key,
    required this.child,
    this.height = 132,
    this.onTry,
    this.semanticLabel,
    this.tryAtTop = false,
  });

  final Widget child;
  final double height;
  final VoidCallback? onTry;

  /// Put the pill top-right (when the preview's foot is busy).
  final bool tryAtTop;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final card = ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: height,
        child: ColoredBox(
          color: previewStageColor(ka),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              if (onTry != null)
                Positioned(
                  right: 8,
                  bottom: tryAtTop ? null : 8,
                  top: tryAtTop ? 8 : null,
                  child: TryItPill(onTap: onTry!),
                ),
            ],
          ),
        ),
      ),
    );
    if (onTry == null) {
      return Semantics(label: semanticLabel, image: true, child: card);
    }
    return Semantics(
      label: semanticLabel,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          Haptics.tick();
          onTry!();
        },
        child: MouseRegion(cursor: SystemMouseCursors.click, child: card),
      ),
    );
  }
}

/// A preview card inside a settings group, with the group's padding.
class PreviewRow extends StatelessWidget {
  const PreviewRow({super.key, required this.child, this.caption});

  final Widget child;

  /// A short line under the preview.
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          child,
          if (caption != null) ...[
            const SizedBox(height: 8),
            Text(
              caption!,
              style: ka.ui(size: 12.5, color: ka.inkMuted).copyWith(height: 1.3),
            ),
          ],
        ],
      ),
    );
  }
}

/// One option of a visual choice: an animated preview over its name and a
/// short line, in a soft card that lifts and takes an accent ring when
/// chosen.
class PreviewChoiceTile extends StatelessWidget {
  const PreviewChoiceTile({
    super.key,
    required this.selected,
    required this.label,
    required this.onTap,
    required this.preview,
    this.caption,
    this.previewHeight = 96,
    this.fill,
    this.compact = false,
  });

  final bool selected;
  final String label;
  final String? caption;
  final VoidCallback onTap;
  final Widget preview;
  final double previewHeight;

  /// The resting card colour (defaults to the stage colour).
  final Color? fill;

  /// Tighter padding and a smaller label, for the reader's sheet.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final pad = compact ? 4.0 : 6.0;
    return KaPressable(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      haptic: false,
      selected: selected,
      semanticLabel: caption == null ? label : '$label. $caption',
      pressedScale: 0.96,
      borderRadius: BorderRadius.circular(KaTheme.radiusCard + 2),
      child: AnimatedContainer(
        duration: Duration(milliseconds: reduce ? 0 : 220),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.all(pad),
        decoration: BoxDecoration(
          color: selected
              ? (dark ? Colors.white.withValues(alpha: 0.1) : ka.surfaceRaised)
              : (fill ?? previewStageColor(ka)),
          borderRadius: BorderRadius.circular(KaTheme.radiusCard + 2),
          border: Border.all(
            color: selected ? ka.accent : Colors.transparent,
            width: 1.8,
          ),
          boxShadow: selected && !dark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(KaTheme.radiusCard - 4),
                child: SizedBox(height: previewHeight, child: preview),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  4,
                  compact ? 4 : 8,
                  4,
                  compact ? 0 : 3,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: compact ? TextAlign.center : TextAlign.start,
                        style: ka.ui(
                          size: compact ? 12 : 14,
                          weight: selected ? FontWeight.w700 : FontWeight.w600,
                          color: selected ? ka.ink : ka.inkMuted,
                        ),
                      ),
                    ),
                    if (selected && !compact)
                      Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          color: ka.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          context.icons.check,
                          size: 11,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              if (caption != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 1, 4, 3),
                  child: Text(
                    caption!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: ka
                        .ui(size: 11.5, color: ka.inkMuted)
                        .copyWith(height: 1.25),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lays out choice tiles in rows of [columns], equal widths.
class PreviewChoiceGrid extends StatelessWidget {
  const PreviewChoiceGrid({
    super.key,
    required this.children,
    this.columns = 2,
    this.spacing = 10,
    this.semanticLabel,
  });

  final List<Widget> children;
  final int columns;
  final double spacing;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      if (i > 0) rows.add(SizedBox(height: spacing));
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var j = 0; j < columns; j++) ...[
                if (j > 0) SizedBox(width: spacing),
                Expanded(
                  child: i + j < children.length
                      ? children[i + j]
                      : const SizedBox(),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      label: semanticLabel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}

/// Under a choice grid: what the chosen option gives you, in one line, and
/// a "Try it" button for its demo.
class PreviewCaptionBar extends StatelessWidget {
  const PreviewCaptionBar({super.key, required this.text, this.onTry});

  final String text;
  final VoidCallback? onTry;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 10, 0, 0),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: Duration(milliseconds: reduce ? 0 : 200),
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.centerLeft,
                children: [...previous, ?current],
              ),
              child: Text(
                text,
                key: ValueKey(text),
                style: ka
                    .ui(size: 13, color: ka.inkMuted)
                    .copyWith(height: 1.3),
              ),
            ),
          ),
          if (onTry != null) ...[
            const SizedBox(width: 10),
            TryItPill(onTap: onTry!),
          ],
        ],
      ),
    );
  }
}
