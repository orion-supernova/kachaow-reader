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
/// under the reader's top line, where "Line Guide: On" sits), in the
/// shared popover material ([showKaPopover]). Choosing a level applies it
/// at once (the page behind eases to the new dimming) and the menu stays
/// until dismissed; "Turn Off Line Guide" turns the guide off and closes
/// it.
Future<void> showLineGuideMenu(BuildContext context, {Rect? anchor}) {
  final size = MediaQuery.sizeOf(context);
  final pad = MediaQuery.paddingOf(context);
  // Without a known label, hang it from the middle of the top band.
  final from =
      anchor ??
      Rect.fromCenter(
        center: Offset(size.width / 2, pad.top + kBookHeaderBand / 2),
        width: 1,
        height: kBookHeaderBand,
      );
  return showKaPopover<void>(
    context,
    anchor: from,
    maxWidth: 264,
    builder: (_) => const LineGuideMenuCard(),
  );
}

/// The menu's content, bound to the live settings: the guide's name with a
/// collapse chevron over a section rule, the dimming levels (the current
/// one led by the pivot dot) and "Turn Off Line Guide" below a hairline.
class LineGuideMenuCard extends ConsumerWidget {
  const LineGuideMenuCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final dimming = ref.watch(
      settingsProvider.select((s) => s.lineGuideDimming),
    );
    void close() => Navigator.of(context).maybePop();
    return SizedBox(
      width: 264,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: the guide's glyph and name, and a chevron that folds
          // the menu away.
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              KaSpace.l,
              0,
              KaSpace.xxs,
              0,
            ),
            child: Row(
              children: [
                Icon(context.icons.lineGuide, size: 18, color: ka.ink),
                const SizedBox(width: KaSpace.s + 2),
                Expanded(
                  child: Text(
                    l10n.lgmTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.display(size: 17, weight: FontWeight.w500),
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
          KaRule.section(
            indent: KaSpace.l,
            endIndent: KaSpace.l,
            color: ka.ink.withValues(alpha: ka.isDark ? 0.5 : 0.7),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              KaSpace.l,
              KaSpace.s,
              KaSpace.l,
              KaSpace.xxs,
            ),
            child: Text(l10n.lgmDimming, style: ka.marginNoteSmall),
          ),
          for (final (level, name) in lineGuideDimmingOptions(l10n))
            _LevelRow(
              label: name,
              selected: level == dimming,
              onTap: () => ref
                  .read(settingsProvider.notifier)
                  .update((x) => x.copyWith(lineGuideDimming: level)),
            ),
          const SizedBox(height: KaSpace.xs),
          const KaRule.hairline(indent: KaSpace.l, endIndent: KaSpace.l),
          KaMenuRow(
            label: l10n.lgmTurnOff,
            onTap: () {
              ref
                  .read(settingsProvider.notifier)
                  .update((x) => x.copyWith(lineGuideEnabled: false));
              close();
            },
          ),
        ],
      ),
    );
  }
}

/// One dimming level: the pivot dot sits in a leading column (as a check
/// would in a system menu) and settles in quickly when it moves here.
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
    final d = KaMotion.duration(context, KaMotion.brisk);
    return KaPressable(
      onTap: () {
        if (selected) return;
        onTap();
      },
      pressedScale: 1,
      pressedOpacity: 0.55,
      selected: selected,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.l),
          child: Row(
            children: [
              SizedBox(
                width: KaSpace.l,
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: d,
                  curve: KaMotion.standard,
                  child: AnimatedScale(
                    scale: selected ? 1 : 0.5,
                    duration: d,
                    curve: KaMotion.pop,
                    child: const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: KaPivotDot(size: KaRules.dot - 1),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: AnimatedDefaultTextStyle(
                  duration: d,
                  style: ka
                      .serif(size: 16)
                      .copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
