import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import 'book_typography.dart';
import 'reader_sheet_kit.dart';

/// The Line Guide's quick menu, as in Apple Books: while the guide is on,
/// the reader's top line reads "Line Guide: On", and tapping it opens a
/// compact popover — the guide's name with a collapse chevron, the
/// background dimming levels (High / Medium / Low / None) with a check on
/// the current one, and "Turn Off Line Guide".

/// The dimming levels with their labels, strongest first (the order Apple
/// Books lists them in).
List<(LineGuideDimming, String)> lineGuideDimmingOptions(
  AppLocalizations l10n,
) => [
  (LineGuideDimming.high, l10n.lgmDimHigh),
  (LineGuideDimming.medium, l10n.lgmDimMedium),
  (LineGuideDimming.low, l10n.lgmDimLow),
  (LineGuideDimming.none, l10n.lgmDimNone),
];

/// "Line Guide: On" — the label in the secondary ink, the value in the
/// primary — for the reader's top line. Tapping it hands over its own
/// global rect so the menu can grow out of it.
class LineGuideStatusLabel extends StatelessWidget {
  const LineGuideStatusLabel({super.key, required this.onTap});

  final void Function(Rect? anchor) onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Builder(
      builder: (inner) => Semantics(
        button: true,
        label: '${l10n.lgmStatusLabel} ${l10n.lgmStatusOn}',
        hint: l10n.lgmStatusHint,
        onTap: () => onTap(globalRectOf(inner)),
        excludeSemantics: true,
        child: KaPressable(
          onTap: () => onTap(globalRectOf(inner)),
          pressedScale: 0.96,
          pressedOpacity: 0.6,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: l10n.lgmStatusLabel,
                    style: ka.ui(
                      size: 12.5,
                      weight: FontWeight.w500,
                      color: ka.inkMuted,
                    ),
                  ),
                  const TextSpan(text: ' '),
                  TextSpan(
                    text: l10n.lgmStatusOn,
                    style: ka.ui(size: 12.5, weight: FontWeight.w600),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the Line Guide menu under [anchor] (global coordinates; null =
/// under the reader's top line, where "Line Guide: On" sits). Choosing a
/// level applies it at once — the page behind eases to the new dimming —
/// and the menu stays until dismissed; "Turn Off Line Guide" turns the
/// guide off and closes it.
Future<void> showLineGuideMenu(BuildContext context, {Rect? anchor}) {
  final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
  final reduce = MediaQuery.disableAnimationsOf(context);
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context).context,
  );
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label,
    barrierColor: Colors.transparent,
    transitionDuration: Duration(milliseconds: reduce ? 0 : 180),
    pageBuilder: (menuContext, _, _) {
      final size = MediaQuery.sizeOf(menuContext);
      final pad = MediaQuery.paddingOf(menuContext);
      const width = 264.0;
      final centerX = anchor?.center.dx ?? size.width / 2;
      final double left = (centerX - width / 2).clamp(
        12.0,
        math.max(12.0, size.width - width - 12.0),
      );
      final top = math.min(
        anchor != null ? anchor.bottom + 6 : pad.top + kBookHeaderBand + 4,
        math.max(pad.top + 8, size.height - 340),
      );
      return themes.wrap(
        Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: width,
              child: const LineGuideMenuCard(),
            ),
          ],
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: Alignment.topCenter,
          scale: Tween(begin: 0.92, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// The menu's card, bound to the live settings.
class LineGuideMenuCard extends ConsumerWidget {
  const LineGuideMenuCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dark = ka.brightness == Brightness.dark;
    final dimming = ref.watch(
      settingsProvider.select((s) => s.lineGuideDimming),
    );
    void close() => Navigator.of(context).maybePop();
    const radius = BorderRadius.all(Radius.circular(16));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
            blurRadius: 30,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: ka.surfaceRaised,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.09)
                    : Colors.black.withValues(alpha: 0.08),
                width: 0.6,
              ),
            ),
            padding: const EdgeInsets.all(6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header: the guide's glyph and name, and a chevron that
                // folds the menu away.
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 2, 4),
                  child: Row(
                    children: [
                      Icon(context.icons.lineGuide, size: 18, color: ka.accent),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.lgmTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 15, weight: FontWeight.w600),
                        ),
                      ),
                      KaIconButton(
                        icon: context.icons.chevronUp,
                        tooltip: l10n.lgmCollapse,
                        size: 32,
                        iconSize: 16,
                        color: ka.inkMuted,
                        onPressed: close,
                      ),
                    ],
                  ),
                ),
                const _MenuDivider(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
                  child: Text(
                    l10n.lgmDimming,
                    style: ka.ui(
                      size: 12.5,
                      weight: FontWeight.w500,
                      color: ka.inkMuted,
                    ),
                  ),
                ),
                for (final (level, name) in lineGuideDimmingOptions(l10n))
                  _LevelRow(
                    label: name,
                    selected: level == dimming,
                    onTap: () => ref
                        .read(settingsProvider.notifier)
                        .update((x) => x.copyWith(lineGuideDimming: level)),
                  ),
                const SizedBox(height: 4),
                const _MenuDivider(),
                const SizedBox(height: 2),
                _MenuRow(
                  onTap: () {
                    ref
                        .read(settingsProvider.notifier)
                        .update((x) => x.copyWith(lineGuideEnabled: false));
                    close();
                  },
                  child: Text(
                    l10n.lgmTurnOff,
                    style: ka.ui(size: 15, weight: FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Container(height: 0.6, color: ka.hairline.withValues(alpha: 0.8)),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.child, required this.onTap, this.selected});

  final Widget child;
  final VoidCallback onTap;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      selected: selected,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// One dimming level: the check sits in a leading column (as in a system
/// menu) and pops in with a quick fade and scale when it moves here.
class _LevelRow extends StatelessWidget {
  const _LevelRow({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    final d = Duration(milliseconds: reduce ? 0 : 180);
    return _MenuRow(
      selected: selected,
      onTap: () {
        if (selected) return;
        onTap();
      },
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: AnimatedOpacity(
              opacity: selected ? 1 : 0,
              duration: d,
              curve: Curves.easeOut,
              child: AnimatedScale(
                scale: selected ? 1 : 0.5,
                duration: d,
                curve: Curves.easeOutBack,
                child: Icon(context.icons.check, size: 16, color: ka.accent),
              ),
            ),
          ),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: d,
              style: ka.ui(
                size: 15,
                weight: selected ? FontWeight.w600 : FontWeight.w400,
              ),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ),
    );
  }
}
