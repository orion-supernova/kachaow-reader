import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import 'collection_chips.dart';

/// Bottom sheet listing every collection with a checkmark toggle for one
/// book, plus a "New collection" row that creates and links in one step.
Future<void> showCollectionPicker(
  BuildContext context, {
  required String bookId,
}) {
  final ka = KaTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _CollectionPickerSheet(bookId: bookId),
  );
}

class _CollectionPickerSheet extends ConsumerWidget {
  const _CollectionPickerSheet({required this.bookId});

  final String bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final memberOf =
        ref.watch(bookCollectionsProvider(bookId)).value ?? const <String>{};
    final repo = ref.read(libraryRepositoryProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              AppLocalizations.of(context)!.collections,
              style: ka
                  .ui(size: 11, weight: FontWeight.w600)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
            ),
            const SizedBox(height: 6),
            if (collections.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  AppLocalizations.of(context)!.noCollectionsYet,
                  style: ka.ui(size: 13).copyWith(color: ka.inkMuted),
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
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
                ],
              ),
            ),
            Divider(height: 18, color: ka.hairline),
            InkWell(
              onTap: () async {
                final id = await createCollectionFlow(context, ref);
                if (id != null) {
                  await repo.addToCollection(id, bookId);
                  // Creating from the picker is about tagging this book, not
                  // filtering the library — undo the auto-select.
                  ref.read(selectedCollectionProvider.notifier).select(null);
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(
                  children: [
                    Icon(context.icons.add, size: 19, color: ka.accent),
                    const SizedBox(width: 13),
                    Text(
                      AppLocalizations.of(context)!.newCollectionEllipsis,
                      style: ka
                          .ui(size: 14, weight: FontWeight.w600)
                          .copyWith(color: ka.accent),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(size: 14.5, weight: FontWeight.w500),
              ),
            ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 140),
              child: member
                  ? Icon(
                      context.icons.check,
                      key: const ValueKey(true),
                      size: 18,
                      color: ka.accent,
                    )
                  : SizedBox(
                      key: const ValueKey(false),
                      width: 18,
                      height: 18,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: ka.hairline, width: 1.4),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
