import 'package:flutter/material.dart';

import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import 'book_card.dart' show LibraryProgressBar;
import 'cover_art.dart';
import 'import_service.dart';
import '../../core/theme/ka_pigments.dart';

/// What the reader chose on the duplicate sheet.
enum DuplicateAction { openExisting, replace, keepBoth, cancel }

/// Shows [DuplicateSheet] for [match]; dismissing it counts as cancel.
Future<DuplicateAction> showDuplicateSheet(
  BuildContext context,
  DuplicateMatch match,
) async {
  final action = await showKaSheet<DuplicateAction>(
    context,
    builder: (_) => DuplicateSheet(match: match),
  );
  return action ?? DuplicateAction.cancel;
}

/// The "already in your library" sheet: the book the import would
/// duplicate (cover, title, progress, last opened) and the four ways out —
/// open it, replace it with the new file, keep both, or cancel. An exact
/// (same-file) match and a "looks like the same book" match are worded
/// differently. Pops with a [DuplicateAction].
class DuplicateSheet extends StatelessWidget {
  const DuplicateSheet({super.key, required this.match});

  final DuplicateMatch match;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final exact = match.kind == DuplicateKind.exact;
    void pop(DuplicateAction a) {
      Haptics.tap();
      Navigator.of(context).pop(a);
    }

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: exact ? l10n.alreadyInLibrary : l10n.dupSimilarTitle,
            onClose: () => Navigator.of(context).pop(DuplicateAction.cancel),
            closeTooltip: l10n.cancel,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      exact ? l10n.dupExactBody : l10n.dupSimilarBody,
                      style: ka
                          .ui(size: 14.5, color: ka.inkMuted)
                          .copyWith(height: 1.45),
                    ),
                  ),
                  KaGroup(
                    header: l10n.dupInLibrary,
                    margin: const EdgeInsets.only(top: 18),
                    children: [DuplicateBookRow(book: match.book)],
                  ),
                  KaGroup(
                    margin: const EdgeInsets.only(top: 16),
                    dividerIndent: 60,
                    children: [
                      KaListRow(
                        key: const ValueKey('dup-open'),
                        leading: KaIconBadge(
                          icon: context.icons.book,
                          color: ka.accent,
                        ),
                        title: l10n.dupOpenExisting,
                        // "Pick up where you left off" only once started.
                        subtitle: match.book.currentToken > 0
                            ? l10n.dupOpenExistingSub
                            : null,
                        onTap: () => pop(DuplicateAction.openExisting),
                      ),
                      KaListRow(
                        key: const ValueKey('dup-replace'),
                        leading: KaIconBadge(
                          icon: context.icons.retry,
                          color: KaPigments.dotRenew,
                        ),
                        title: l10n.dupReplace,
                        subtitle: exact
                            ? l10n.dupReplaceSubExact
                            : l10n.dupReplaceSubSimilar,
                        onTap: () => pop(DuplicateAction.replace),
                      ),
                      KaListRow(
                        key: const ValueKey('dup-keep-both'),
                        leading: KaIconBadge(
                          icon: context.icons.copy,
                          color: KaPigments.dotCopy,
                        ),
                        title: l10n.dupKeepBoth,
                        subtitle: l10n.dupKeepBothSub,
                        onTap: () => pop(DuplicateAction.keepBoth),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  KaButton(
                    key: const ValueKey('dup-cancel'),
                    label: l10n.cancel,
                    style: KaButtonStyle.tonal,
                    large: true,
                    expand: true,
                    onPressed: () =>
                        Navigator.of(context).pop(DuplicateAction.cancel),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The existing book as a card row: cover, title and author, reading
/// progress, and when it was last opened (or added, if never opened).
class DuplicateBookRow extends StatelessWidget {
  const DuplicateBookRow({super.key, required this.book, this.caption});

  final Book book;

  /// Replaces the progress line (the batch summary names the match kind).
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final progress = book.tokenCount < 2
        ? 0.0
        : (book.currentToken / (book.tokenCount - 1)).clamp(0.0, 1.0);
    final finished = progress >= 0.999;
    final started = progress > 0.001;
    final opened = book.lastOpenedAt;
    final when = opened != null
        ? l10n.dupLastOpened(formatShortDate(context, opened))
        : l10n.dupAdded(formatShortDate(context, book.importedAt));
    final status = finished
        ? l10n.lib2Finished
        : started
        ? l10n.dupPercentRead((progress * 100).round())
        : l10n.dupNotStarted;
    final muted = ka
        .ui(size: 12.5, color: ka.inkMuted)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 16, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 46,
            height: 69,
            child: BookCoverArt(book: book, radius: 4),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  book.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ka
                      .ui(size: 15.5, weight: FontWeight.w600)
                      .copyWith(height: 1.25),
                ),
                if (book.author.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    book.author,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(size: 13, color: ka.inkMuted),
                  ),
                ],
                const SizedBox(height: 7),
                if (caption case final c?)
                  Text(
                    c,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: muted.copyWith(height: 1.3),
                  )
                else ...[
                  Row(
                    children: [
                      if (started) ...[
                        SizedBox(
                          width: 64,
                          child: LibraryProgressBar(value: progress),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Flexible(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    when,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: muted,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One file a batch import skipped because it's already in the library.
class SkippedDuplicate {
  SkippedDuplicate({required this.file, required this.match, this.pending});

  final PickedFile file;
  final DuplicateMatch match;

  /// The parsed import when the match was only found after parsing (a
  /// "similar" match); exact matches are skipped before parsing.
  PendingImport? pending;
}

/// The one summary a batch import shows instead of a sheet per duplicate:
/// how many books were added, which files were skipped as duplicates (and
/// of what), and how many couldn't be read. Tapping a skipped file pops
/// with its index so the flow can open [DuplicateSheet] for it; "Done"
/// pops null.
class BatchDuplicatesSheet extends StatelessWidget {
  const BatchDuplicatesSheet({
    super.key,
    required this.skipped,
    required this.added,
    this.failed = 0,
  });

  final List<SkippedDuplicate> skipped;
  final int added;
  final int failed;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final summary = [
      l10n.dupBatchAdded(added),
      if (failed > 0) l10n.dupBatchFailed(failed),
      l10n.dupBatchBody,
    ].join(' ');

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.dupBatchTitle(skipped.length),
            onClose: () => Navigator.of(context).pop(),
            closeTooltip: l10n.done,
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    summary,
                    style: ka
                        .ui(size: 14.5, color: ka.inkMuted)
                        .copyWith(height: 1.45),
                  ),
                ),
                KaGroup(
                  margin: const EdgeInsets.only(top: 18),
                  dividerIndent: 74,
                  children: [
                    for (var i = 0; i < skipped.length; i++)
                      KaPressable(
                        key: ValueKey('dup-skipped-$i'),
                        onTap: () {
                          Haptics.tap();
                          Navigator.of(context).pop(i);
                        },
                        pressedScale: 1,
                        pressedOpacity: 0.55,
                        child: Row(
                          children: [
                            Expanded(
                              child: DuplicateBookRow(
                                book: skipped[i].match.book,
                                caption: _caption(l10n, skipped[i]),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 14),
                              child: Icon(
                                context.icons.chevronRight,
                                size: 16,
                                color: ka.inkFaint.withValues(alpha: 0.7),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                KaButton(
                  label: l10n.done,
                  large: true,
                  expand: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// "file.epub · Same file" — what was picked and how it matched.
  String _caption(AppLocalizations l10n, SkippedDuplicate s) {
    final kind = s.match.kind == DuplicateKind.exact
        ? l10n.dupSameFile
        : l10n.dupLooksSame;
    return '${s.file.name} · $kind';
  }
}
