import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../pro/pro_badge.dart';
import 'collection_chips.dart';

/// Sheet listing every collection with a check toggle for one book, plus a
/// "New collection…" row that creates and links in one step.
Future<void> showCollectionPicker(
  BuildContext context, {
  required String bookId,
}) {
  return showKaSheet<void>(
    context,
    builder: (_) => _CollectionPickerSheet(bookId: bookId),
  );
}

class _CollectionPickerSheet extends ConsumerWidget {
  const _CollectionPickerSheet({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final memberOf =
        ref.watch(bookCollectionsProvider(bookId)).value ?? const <String>{};
    final repo = ref.read(libraryRepositoryProvider);

    final newRow = KaPressable(
      onTap: () async {
        final id = await createCollectionFlow(context, ref);
        if (id != null) {
          await repo.addToCollection(id, bookId);
          // Creating from the picker is about tagging this book, not
          // filtering the library — undo the auto-select.
          ref.read(selectedCollectionProvider.notifier).select(null);
        }
      },
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Icon(context.icons.add, size: 19, color: ka.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  l10n.newCollectionEllipsis,
                  style: ka.ui(
                    size: 15.5,
                    weight: FontWeight.w600,
                    color: ka.accent,
                  ),
                ),
              ),
              if (collectionNeedsPro(collections.length)) const ProBadge(),
            ],
          ),
        ),
      ),
    );

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.addToCollection,
            onClose: () => Navigator.of(context).pop(),
            closeTooltip: l10n.done,
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                if (collections.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                    child: Text(
                      l10n.noCollectionsYet,
                      style: ka.ui(size: 14, color: ka.inkMuted),
                    ),
                  ),
                KaGroup(
                  margin: const EdgeInsets.only(top: 8),
                  dividerIndent: 39,
                  children: [
                    for (final c in collections)
                      _PickerRow(
                        name: c.name,
                        dot: collectionColor(c.colorSeed, ka),
                        member: memberOf.contains(c.id),
                        onTap: () {
                          Haptics.tick();
                          memberOf.contains(c.id)
                              ? repo.removeFromCollection(c.id, bookId)
                              : repo.addToCollection(c.id, bookId);
                        },
                      ),
                    newRow,
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerRow extends StatelessWidget {
  const _PickerRow({
    required this.name,
    required this.dot,
    required this.member,
    required this.onTap,
  });

  final String name;
  final Color dot;
  final bool member;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      onTap: onTap,
      selected: member,
      semanticLabel: name,
      pressedScale: 1,
      pressedOpacity: 0.55,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 19,
                child: Center(
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 15.5, weight: FontWeight.w500),
                ),
              ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                transitionBuilder: (child, a) =>
                    ScaleTransition(scale: a, child: child),
                child: member
                    ? Container(
                        key: const ValueKey(true),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: ka.accent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          context.icons.check,
                          size: 13,
                          color: Colors.white,
                        ),
                      )
                    : Container(
                        key: const ValueKey(false),
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ka.inkFaint.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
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
