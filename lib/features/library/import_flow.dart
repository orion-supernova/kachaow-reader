import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../models/import_quality.dart';
import '../../models/token.dart';
import 'book_card.dart';
import 'import_service.dart';

/// Full import interaction: pick file → progress → quality report →
/// commit or discard. Returns the new book id, or null.
Future<String?> runImportFlow(BuildContext context, WidgetRef ref) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;
  void fail(String message) {
    if (context.mounted) {
      KaToast.show(context, message: message, icon: context.icons.warning);
    }
  }

  // 1. Pick a file. A brief modal covers the lag before the OS picker sheet
  // appears; it auto-dismisses once the picker resolves (pick or cancel).
  final pickFuture = service.pickFile();
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      // whenComplete's own future re-throws a picker error; that error is
      // reported where pickFuture is awaited below, so ignore this copy
      // rather than let it surface as an unhandled async error.
      pickFuture.whenComplete(() {
        if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      }).ignore();
      return _ImportProgressDialog(label: l10n.openingFileBrowser);
    },
  );
  PickedFile? picked;
  try {
    picked = await pickFuture;
  } catch (e) {
    fail(l10n.importFailed.replaceAll('%s', '$e'));
    return null;
  }
  if (picked == null || !context.mounted) return null;

  // 2. Now that there's a file, show "reading & repairing" while it ingests.
  PendingImport? pending;
  try {
    final future = service.ingest(picked);
    pending = await showDialog<PendingImport?>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        future.then(
          (value) {
            if (dialogContext.mounted) {
              Navigator.of(dialogContext).pop(value);
            }
          },
          onError: (Object e) {
            if (dialogContext.mounted) Navigator.of(dialogContext).pop(null);
            fail('$e');
          },
        );
        return _ImportProgressDialog(label: l10n.readingRepairing);
      },
    );
  } catch (e) {
    fail(l10n.importFailed.replaceAll('%s', '$e'));
    return null;
  }
  if (pending == null || !context.mounted) return null;

  // The sheet returns the (possibly renamed) title on confirm, or null on
  // discard.
  final chosenTitle = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _QualityReportSheet(pending: pending!),
  );
  if (chosenTitle == null || !context.mounted) return null;

  // A book with the same title, format and length is almost certainly the
  // same file — check before writing anything.
  final duplicate = await service.checkDuplicate(
    pending,
    titleOverride: chosenTitle,
  );
  if (!context.mounted) return null;
  if (duplicate != null) {
    final proceed = await showKaDialog(
      context,
      title: l10n.alreadyInLibrary,
      message:
          '“${duplicate.title}” ${l10n.looksLikeSameBook} '
          '${l10n.importAnyway}?',
      confirmLabel: l10n.importAnyway,
    );
    if (!proceed || !context.mounted) return null;
  }

  // 3. Committing writes the token cache and renders the cover (slow for
  // PDFs) — show a loader so the tap has feedback.
  final commitFuture = service.commit(pending, titleOverride: chosenTitle);
  final id = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      commitFuture.then(
        (value) {
          if (dialogContext.mounted) Navigator.of(dialogContext).pop(value);
        },
        onError: (Object e) {
          if (dialogContext.mounted) Navigator.of(dialogContext).pop(null);
          fail('$e');
        },
      );
      return _ImportProgressDialog(label: l10n.addingToLibrary);
    },
  );
  if (id == null) return null;

  if (context.mounted) {
    KaToast.show(
      context,
      message: l10n.addedToLibrary.replaceAll('%s', chosenTitle),
      icon: context.icons.check,
    );
  }
  return id;
}

class _ImportProgressDialog extends StatelessWidget {
  const _ImportProgressDialog({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Dialog(
      backgroundColor: ka.surface,
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const KaLoader(size: 7),
            const SizedBox(width: 18),
            Text(label, style: ka.ui(size: 14.5)),
          ],
        ),
      ),
    );
  }
}

class _QualityReportSheet extends StatefulWidget {
  const _QualityReportSheet({required this.pending});

  final PendingImport pending;

  @override
  State<_QualityReportSheet> createState() => _QualityReportSheetState();
}

class _QualityReportSheetState extends State<_QualityReportSheet> {
  late String _title = widget.pending.result.title;

  Future<void> _editTitle() async {
    final l10n = AppLocalizations.of(context)!;
    final result = await showKaInputDialog(
      context,
      title: l10n.renameBook,
      initial: _title,
      hint: l10n.title,
      confirmLabel: l10n.done,
    );
    if (result != null && mounted) {
      setState(() => _title = result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final result = widget.pending.result;
    final quality = result.quality;
    final sample = _sampleParagraphs(result.tokens, 2);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.importPreview,
              style: ka
                  .ui(size: 11, weight: FontWeight.w600)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
            ),
            const SizedBox(height: 8),
            // Editable title — tap the row (or the pencil) to rename before
            // adding to the library.
            InkWell(
              onTap: _editTitle,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(_title, style: ka.display(size: 22)),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Icon(
                        context.icons.edit,
                        size: 18,
                        color: ka.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (result.author.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                result.author,
                style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted),
              ),
            ],
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _Stat(
                  label: l10n.pages,
                  value: result.pageCount != null
                      ? '${result.pageCount}'
                      : '≈ ${estimatePages(result.book.tokenCount)}',
                ),
                _Stat(label: l10n.words, value: '${quality.wordsRecovered}'),
                _Stat(
                  label: l10n.sentences,
                  value: '${result.book.sentenceCount}',
                ),
                _Stat(
                  label: l10n.paragraphs,
                  value: '${result.book.paragraphCount}',
                ),
                if (quality.totalRepairs > 0)
                  _Stat(label: l10n.repairs, value: '${quality.totalRepairs}'),
              ],
            ),
            if (quality.totalRepairs > 0) ...[
              const SizedBox(height: 14),
              Text(
                _repairSummary(quality),
                style: ka
                    .ui(size: 12.5)
                    .copyWith(color: ka.inkMuted, height: 1.5),
              ),
            ],
            for (final warning in quality.warnings) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(context.icons.warning, size: 16, color: ka.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      warning,
                      style: ka
                          .ui(size: 12.5)
                          .copyWith(color: ka.inkMuted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ],
            if (sample.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(maxHeight: 180),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: ka.readerCanvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: ka.hairline),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    sample.join('\n\n'),
                    style: ka
                        .ui(size: 13)
                        .copyWith(color: ka.inkMuted, height: 1.6),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ka.inkMuted,
                      side: BorderSide(color: ka.hairline),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(l10n.discard),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_title),
                    style: FilledButton.styleFrom(
                      backgroundColor: ka.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: Text(l10n.addToLibrary),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _repairSummary(ImportQuality q) {
    final parts = <String>[
      if (q.headerFooterLinesStripped > 0)
        '${q.headerFooterLinesStripped} running headers/footers removed',
      if (q.pageNumbersStripped > 0)
        '${q.pageNumbersStripped} page numbers removed',
      if (q.tocLinesStripped > 0) '${q.tocLinesStripped} TOC lines removed',
      if (q.footnoteMarkersStripped > 0)
        '${q.footnoteMarkersStripped} footnote markers stripped',
      if (q.hyphensRepaired > 0) '${q.hyphensRepaired} broken words rejoined',
      if (q.linesMerged > 0)
        '${q.linesMerged} wrapped lines merged into paragraphs',
    ];
    return parts.join(' · ');
  }

  List<String> _sampleParagraphs(List<Token> tokens, int count) {
    final paragraphs = <String>[];
    final buffer = StringBuffer();
    var currentParagraph = -1;
    for (final token in tokens) {
      if (token.paragraphIndex != currentParagraph) {
        if (buffer.isNotEmpty) {
          paragraphs.add(buffer.toString());
          if (paragraphs.length >= count) return paragraphs;
          buffer.clear();
        }
        currentParagraph = token.paragraphIndex;
      } else {
        buffer.write(' ');
      }
      buffer.write(token.text);
    }
    if (buffer.isNotEmpty && paragraphs.length < count) {
      paragraphs.add(buffer.toString());
    }
    return paragraphs;
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: ka.display(size: 17, weight: FontWeight.w600)),
          const SizedBox(height: 1),
          Text(
            label.toUpperCase(),
            style: ka
                .ui(size: 9.5, weight: FontWeight.w600)
                .copyWith(color: ka.inkFaint, letterSpacing: 1.6),
          ),
        ],
      ),
    );
  }
}
