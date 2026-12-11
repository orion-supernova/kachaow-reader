import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../pro/pro_badge.dart';
import 'library_menu.dart';

/// Deterministic identity tint for a collection dot, derived from its
/// colorSeed the same way generated covers derive their gradients.
Color collectionColor(int seed, KaTheme ka) {
  final hue = (seed % 360).abs().toDouble();
  return HSLColor.fromAHSL(
    1,
    hue,
    0.45,
    ka.brightness == Brightness.dark ? 0.62 : 0.45,
  ).toColor();
}

/// Horizontal filter row under the library header:
/// [ All · <collections…> · + New ] as soft pills. The selected pill fills
/// with ink; the selected collection grows a "⋯" that opens rename/delete
/// (long-press on any collection pill is the shortcut). Hidden entirely
/// until the first collection exists — no empty chrome.
class CollectionChips extends ConsumerWidget {
  const CollectionChips({super.key, this.padding = 20});

  /// Leading/trailing inset, matching the page gutter.
  final double padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final selected = ref.watch(selectedCollectionProvider);
    if (collections.isEmpty) return const SizedBox.shrink();

    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return SizedBox(
      height: _Chip.hitHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: padding),
        children: [
          _Chip(
            label: l10n.all,
            selected: selected == null,
            onTap: () => _select(ref, null),
          ),
          for (final c in collections) ...[
            const SizedBox(width: 8),
            _Chip(
              label: c.name,
              dotColor: collectionColor(c.colorSeed, ka),
              selected: selected == c.id,
              onTap: () => _select(ref, selected == c.id ? null : c.id),
              onManage: (anchor) => showCollectionMenu(anchor, ref, c),
              manageLabel: l10n.uiManageCollection(c.name),
            ),
          ],
          const SizedBox(width: 8),
          _Chip(
            label: l10n.newLabel,
            leadingIcon: context.icons.add,
            selected: false,
            quiet: true,
            trailing: collectionNeedsPro(collections.length)
                ? const ProBadge()
                : null,
            onTap: () => createCollectionFlow(context, ref),
          ),
        ],
      ),
    );
  }

  void _select(WidgetRef ref, String? id) {
    Haptics.tap();
    ref.read(selectedCollectionProvider.notifier).select(id);
  }
}

/// One filter pill. It draws 34pt tall but its hit area spans the row's
/// full [hitHeight]; a managed pill (the selected collection) splits that
/// area into "select" and a trailing "⋯ manage" zone, each full height.
class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
    this.onManage,
    this.manageLabel,
    this.dotColor,
    this.leadingIcon,
    this.quiet = false,
    this.trailing,
  });

  /// Height of the tappable row — the minimum comfortable touch target.
  static const double hitHeight = 44;

  /// Vertical inset from the hit area to the drawn pill.
  static const double _pillInset = 5;

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Opens the rename/delete menu, anchored at the given context.
  final void Function(BuildContext anchor)? onManage;
  final String? manageLabel;
  final Color? dotColor;
  final IconData? leadingIcon;

  /// The "+ New" pill: no fill, muted.
  final bool quiet;

  /// After the label (the Pro badge on "+ New" past the free limit).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final manage = onManage;
    final showManage = manage != null && selected;
    final fg = selected ? ka.canvas : (quiet ? ka.inkMuted : ka.ink);
    return Stack(
      children: [
        Positioned.fill(
          top: _pillInset,
          bottom: _pillInset,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: selected
                  ? ka.ink
                  : quiet
                  ? Colors.transparent
                  : ka.fill,
              borderRadius: BorderRadius.circular(KaTheme.radiusPill),
            ),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KaPressable(
              onTap: onTap,
              onLongPress: manage == null ? null : () => manage(context),
              selected: selected,
              pressedScale: 0.95,
              hoverColor: Colors.transparent,
              child: Container(
                height: hitHeight,
                padding: EdgeInsets.only(
                  left: quiet ? 10 : 15,
                  right: showManage ? 2 : (quiet ? 12 : 15),
                ),
                alignment: Alignment.center,
                child: _content(ka, fg),
              ),
            ),
            if (showManage)
              Builder(
                builder: (anchor) => KaPressable(
                  onTap: () => manage(anchor),
                  tooltip: manageLabel,
                  semanticLabel: manageLabel,
                  pressedScale: 0.85,
                  hoverColor: Colors.transparent,
                  child: SizedBox(
                    width: 34,
                    height: hitHeight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(context.icons.more, size: 16, color: fg),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _content(KaTheme ka, Color fg) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leadingIcon != null) ...[
          Icon(leadingIcon, size: 14, color: fg),
          const SizedBox(width: 5),
        ] else if (dotColor != null) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
        ],
        Text(
          label,
          style: ka.ui(
            size: 14,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: fg,
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 6), trailing!],
      ],
    );
  }
}

/// Whether a new collection would go past the free limit, i.e. needs
/// [ProFeature.unlimitedCollections] (Pro users see the badge there too).
bool collectionNeedsPro(int existing) => existing >= kFreeCollectionLimit;

/// Shared create flow (chips row, sidebar, picker sheet all funnel here).
/// Past [kFreeCollectionLimit] collections it asks for Pro first.
Future<String?> createCollectionFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  Haptics.tap();
  final existing = ref.read(collectionsProvider).value?.length ?? 0;
  if (collectionNeedsPro(existing)) {
    final ok = await ProPaywall.ensure(
      context,
      ref,
      ProFeature.unlimitedCollections,
    );
    if (!ok || !context.mounted) return null;
  }
  final l10n = AppLocalizations.of(context)!;
  final name = await showKaInputDialog(
    context,
    title: l10n.newCollection,
    hint: l10n.collectionName,
    confirmLabel: l10n.create,
  );
  if (name == null) return null;
  final id = await ref.read(libraryRepositoryProvider).createCollection(name);
  ref.read(selectedCollectionProvider.notifier).select(id);
  return id;
}

/// Rename/delete menu for a collection chip or sidebar row, anchored under
/// [context]'s render box (pass the "⋯" button's own context to pin it
/// there).
Future<void> showCollectionMenu(
  BuildContext context,
  WidgetRef ref,
  Collection collection,
) async {
  Haptics.press();
  final l10n = AppLocalizations.of(context)!;

  final action = await showLibraryMenu<String>(
    context,
    width: 220,
    items: [
      LibraryMenuItem(
        value: 'rename',
        label: l10n.rename,
        icon: context.icons.rename,
      ),
      LibraryMenuItem(
        value: 'delete',
        label: l10n.deleteCollection,
        icon: context.icons.delete,
        destructive: true,
      ),
    ],
  );
  if (!context.mounted) return;

  final repo = ref.read(libraryRepositoryProvider);
  if (action == 'rename') {
    final name = await showKaInputDialog(
      context,
      title: l10n.renameCollection,
      initial: collection.name,
      hint: l10n.collectionName,
      confirmLabel: l10n.rename,
    );
    if (name != null) await repo.renameCollection(collection.id, name);
  } else if (action == 'delete') {
    final confirmed = await showKaDialog(
      context,
      title: l10n.deleteCollectionTitle(collection.name),
      message: l10n.deleteCollectionMessage,
      confirmLabel: l10n.delete,
      destructive: true,
    );
    if (confirmed) {
      if (ref.read(selectedCollectionProvider) == collection.id) {
        ref.read(selectedCollectionProvider.notifier).select(null);
      }
      await repo.deleteCollection(collection.id);
    }
  }
}
