import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';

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
/// [ All · <collections…> · + New ]. The selected collection's chip grows a
/// "⋯" button that opens rename/delete (long-press on any collection chip is
/// the shortcut). Hidden entirely until the first collection exists — no
/// empty chrome.
class CollectionChips extends ConsumerWidget {
  const CollectionChips({super.key});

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
        padding: const EdgeInsets.symmetric(horizontal: 24),
        children: [
          _Chip(
            label: AppLocalizations.of(context)!.all,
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
            label: AppLocalizations.of(context)!.newLabel,
            leadingIcon: context.icons.add,
            selected: false,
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

/// One filter pill. It draws ~30pt tall but its hit area spans the row's
/// full [hitHeight]; a managed chip (the selected collection) splits that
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
  });

  /// Height of the tappable row — the minimum comfortable touch target.
  static const double hitHeight = 44;

  /// Vertical inset from the hit area to the drawn pill.
  static const double _pillInset = 7;

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Opens the rename/delete menu, anchored at the given context.
  final void Function(BuildContext anchor)? onManage;
  final String? manageLabel;
  final Color? dotColor;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final manage = onManage;
    final showManage = manage != null && selected;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(KaTheme.radiusPill),
    );
    return Stack(
      children: [
        // The drawn pill, inset inside the taller hit area.
        Positioned.fill(
          top: _pillInset,
          bottom: _pillInset,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            decoration: BoxDecoration(
              color: selected ? ka.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(KaTheme.radiusPill),
              border: Border.all(color: selected ? ka.accent : ka.hairline),
            ),
          ),
        ),
        Material(
          type: MaterialType.transparency,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              InkWell(
                onTap: onTap,
                onLongPress: manage == null ? null : () => manage(context),
                customBorder: shape,
                child: Container(
                  height: hitHeight,
                  padding: EdgeInsets.only(
                    left: 14,
                    right: showManage ? 4 : 14,
                  ),
                  alignment: Alignment.center,
                  child: _content(ka, context),
                ),
              ),
              if (showManage)
                Builder(
                  builder: (anchor) => Semantics(
                    button: true,
                    label: manageLabel,
                    excludeSemantics: true,
                    child: Tooltip(
                      message: manageLabel ?? '',
                      child: InkWell(
                        onTap: () => manage(anchor),
                        customBorder: shape,
                        child: SizedBox(
                          width: 34,
                          height: hitHeight,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(
                              context.icons.more,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _content(KaTheme ka, BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (leadingIcon != null) ...[
          Icon(
            leadingIcon,
            size: 14,
            color: selected ? Colors.white : ka.inkMuted,
          ),
          const SizedBox(width: 5),
        ] else if (dotColor != null) ...[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: selected ? Colors.white : dotColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 7),
        ],
        Text(
          label,
          style: ka
              .ui(
                size: 12.5,
                weight: selected ? FontWeight.w600 : FontWeight.w500,
              )
              .copyWith(color: selected ? Colors.white : ka.ink),
        ),
      ],
    );
  }
}

/// Shared create flow (chips row, sidebar, picker sheet all funnel here).
Future<String?> createCollectionFlow(
  BuildContext context,
  WidgetRef ref,
) async {
  Haptics.tap();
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
  final ka = KaTheme.of(context);
  final l10n = AppLocalizations.of(context)!;
  final box = context.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return;
  final origin = box.localToGlobal(
    box.size.bottomLeft(Offset.zero),
    ancestor: overlay,
  );

  final action = await showMenu<String>(
    context: context,
    color: ka.surface,
    elevation: 12,
    shadowColor: Colors.black.withValues(alpha: 0.3),
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: ka.hairline),
    ),
    constraints: const BoxConstraints(minWidth: 190),
    position: RelativeRect.fromLTRB(
      origin.dx,
      origin.dy + 4,
      overlay.size.width - origin.dx,
      0,
    ),
    items: [
      PopupMenuItem(
        value: 'rename',
        height: 44,
        child: Text(
          l10n.rename,
          style: ka.ui(size: 14, weight: FontWeight.w500),
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        height: 44,
        child: Text(
          l10n.deleteCollection,
          style: ka
              .ui(size: 14, weight: FontWeight.w500)
              .copyWith(color: ka.accent),
        ),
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
