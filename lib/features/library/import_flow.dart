import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../ingestion/extractors/extractor.dart';
import '../../ingestion/extractors/pdf/pdf_import.dart'
    show PdfImportPhase, PdfImportProgress;
import '../../models/import_quality.dart';
import '../../models/token.dart';
import 'book_card.dart';
import 'import_issue_text.dart';
import 'import_service.dart';

/// Full import interaction: pick file → progress → quality report →
/// commit or discard. Returns the new book id, or null.
Future<String?> runImportFlow(BuildContext context, WidgetRef ref) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;
  void fail(Object error) {
    if (context.mounted) {
      KaToast.show(
        context,
        message: importErrorText(l10n, error),
        icon: context.icons.warning,
      );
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
    fail(e);
    return null;
  }
  if (picked == null || !context.mounted) return null;

  // 2. Now that there's a file, show "reading & repairing" while it ingests.
  final pending = await runIngestStep(context, ref, picked);
  if (pending == null || !context.mounted) return null;

  // The sheet returns the (possibly renamed) title on confirm, or null on
  // discard.
  final chosenTitle = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ImportReceiptSheet(pending: pending),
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
          fail(e);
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

/// Parses [picked] behind the "reading & repairing" dialog and returns the
/// import to preview, or null when it failed or the user cancelled (either
/// way a toast has already said why).
///
/// For PDFs the dialog follows the engine's real phases — reading pages,
/// recognizing text page x of y (determinate bar), repairing. Other
/// formats run in a single isolate hop and keep the indeterminate loader.
///
/// Cancel flips the flag the OCR loop polls between pages, closes the
/// dialog straight away and shows "Import cancelled.". Nothing reaches
/// disk before commit, so there is nothing else to undo: a still-running
/// extraction finishes (or stops at the next page) in the background and
/// its result or error is dropped.
Future<PendingImport?> runIngestStep(
  BuildContext context,
  WidgetRef ref,
  PickedFile picked,
) async {
  final l10n = AppLocalizations.of(context)!;
  final job = _IngestJob();
  final future = ref
      .read(importServiceProvider)
      .ingest(picked, onProgress: job.report, isCancelled: () => job.cancelled);
  // The dialog handles the outcome; this keeps a late error after the
  // dialog is gone from surfacing as unhandled.
  future.ignore();
  final outcome = await showDialog<_IngestOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _IngestDialog(job: job, future: future),
  );
  // However the dialog closed, stop any OCR that is still running.
  job.cancelled = true;
  job.dispose();
  if (!context.mounted) return null;

  final error = outcome?.error;
  final wasCancelled =
      outcome == null ||
      outcome.cancelled ||
      (error is ExtractionException &&
          error.code == ImportIssueCode.importCancelled);
  if (wasCancelled) {
    KaToast.show(context, message: l10n.impCancelled, icon: context.icons.info);
    return null;
  }
  if (error != null) {
    KaToast.show(
      context,
      message: importErrorText(l10n, error),
      icon: context.icons.warning,
    );
    return null;
  }
  return outcome.pending;
}

/// Shared state between the ingest call and its dialog: the latest PDF
/// phase (null until the engine reports one) and the cancel flag.
class _IngestJob {
  final progress = ValueNotifier<PdfImportProgress?>(null);
  bool cancelled = false;
  bool _disposed = false;

  void report(PdfImportProgress p) {
    // The engine can still report after the dialog closed (cancel, or a
    // late callback from the last OCR page).
    if (!_disposed) progress.value = p;
  }

  void dispose() {
    _disposed = true;
    progress.dispose();
  }
}

/// How the ingest dialog closed: with a parsed import, an error, or a
/// user cancel.
class _IngestOutcome {
  const _IngestOutcome.done(PendingImport this.pending)
    : error = null,
      cancelled = false;
  const _IngestOutcome.failed(Object this.error)
    : pending = null,
      cancelled = false;
  const _IngestOutcome.cancelled()
    : pending = null,
      error = null,
      cancelled = true;

  final PendingImport? pending;
  final Object? error;
  final bool cancelled;
}

/// The "reading & repairing" dialog. Listens to the ingest future once
/// (in [State.initState], so rebuilds can't pop twice) and closes itself
/// with the outcome.
class _IngestDialog extends StatefulWidget {
  const _IngestDialog({required this.job, required this.future});

  final _IngestJob job;
  final Future<PendingImport> future;

  @override
  State<_IngestDialog> createState() => _IngestDialogState();
}

class _IngestDialogState extends State<_IngestDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.future.then(
      (value) => _close(_IngestOutcome.done(value)),
      // Always handled — after a cancel the error is simply dropped.
      onError: (Object e) => _close(_IngestOutcome.failed(e)),
    );
  }

  void _close(_IngestOutcome outcome) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(outcome);
  }

  void _cancel() {
    Haptics.tap();
    widget.job.cancelled = true;
    _close(const _IngestOutcome.cancelled());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<PdfImportProgress?>(
      valueListenable: widget.job.progress,
      builder: (context, p, _) {
        final (label, fraction) = switch (p?.phase) {
          null => (l10n.readingRepairing, null),
          PdfImportPhase.reading => (l10n.impReadingPages, null),
          PdfImportPhase.recognizing => (
            // "page x of y" names the page being read, not the count done.
            l10n.impRecognizing(
              (p!.done + 1).clamp(1, p.total < 1 ? 1 : p.total),
              p.total,
            ),
            p.fraction,
          ),
          PdfImportPhase.repairing => (l10n.impRepairing, null),
        };
        return _ImportProgressDialog(
          label: label,
          fraction: fraction,
          cancelLabel: l10n.cancel,
          onCancel: _cancel,
        );
      },
    );
  }
}

/// The import flow's progress card: the brand loader and a label, plus —
/// when [fraction] is known — a thin determinate bar, and an optional
/// cancel action.
class _ImportProgressDialog extends StatelessWidget {
  const _ImportProgressDialog({
    required this.label,
    this.fraction,
    this.cancelLabel,
    this.onCancel,
  });

  final String label;
  final double? fraction;
  final String? cancelLabel;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final f = fraction;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const KaLoader(size: 7),
        const SizedBox(width: 18),
        Flexible(child: Text(label, style: ka.ui(size: 14.5))),
      ],
    );
    if (f == null && onCancel == null) {
      return Dialog(
        backgroundColor: ka.surface,
        child: Padding(padding: const EdgeInsets.all(28), child: row),
      );
    }
    return Dialog(
      backgroundColor: ka.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(28, 28, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(right: 8), child: row),
            if (f != null) ...[
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: f.clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 240),
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 3,
                      color: ka.accent,
                      backgroundColor: ka.hairline,
                    ),
                  ),
                ),
              ),
            ],
            if (onCancel != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(foregroundColor: ka.inkMuted),
                  child: Text(cancelLabel ?? ''),
                ),
              ),
            ] else
              const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// The preview ("receipt") sheet shown before a book is committed: an
/// editable title, headline numbers, what the cleanup repaired, what the
/// importer wants the reader to know, and a sample of the opening text.
///
/// Pops with the (possibly renamed) title on "Add to library", or null on
/// discard.
class ImportReceiptSheet extends StatefulWidget {
  const ImportReceiptSheet({super.key, required this.pending});

  final PendingImport pending;

  @override
  State<ImportReceiptSheet> createState() => _ImportReceiptSheetState();
}

class _ImportReceiptSheetState extends State<ImportReceiptSheet> {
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
    final repairs = _repairSummary(l10n, quality);
    final rows = _qualityRows(l10n, quality);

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
                    Expanded(child: Text(_title, style: ka.display(size: 22))),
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
            // Everything between the title and the buttons scrolls, so a
            // long warning list can't push "Add to library" off-screen.
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (quality.isDegraded) ...[
                      _DegradedBanner(pages: quality.unreadablePages),
                      const SizedBox(height: 14),
                    ],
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
                        if (result.chapterCount case final c?)
                          _Stat(label: l10n.impChapters, value: '$c'),
                        _Stat(
                          label: l10n.words,
                          value: '${quality.wordsRecovered}',
                        ),
                        _Stat(
                          label: l10n.sentences,
                          value: '${result.book.sentenceCount}',
                        ),
                        _Stat(
                          label: l10n.paragraphs,
                          value: '${result.book.paragraphCount}',
                        ),
                        if (quality.totalRepairs > 0)
                          _Stat(
                            label: l10n.repairs,
                            value: '${quality.totalRepairs}',
                          ),
                      ],
                    ),
                    if (rows.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _QualityRows(rows: rows),
                    ],
                    if (repairs.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        repairs,
                        style: ka
                            .ui(size: 12.5)
                            .copyWith(color: ka.inkMuted, height: 1.5),
                      ),
                    ],
                    if (quality.warnings.isNotEmpty) ...[
                      const SizedBox(height: 18),
                      Text(
                        l10n.impWorthKnowing.toUpperCase(),
                        style: ka
                            .ui(size: 9.5, weight: FontWeight.w600)
                            .copyWith(color: ka.inkFaint, letterSpacing: 1.6),
                      ),
                      for (final warning in quality.warnings) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                context.icons.info,
                                size: 15,
                                color: ka.inkFaint,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                localizeImportIssue(l10n, warning),
                                style: ka
                                    .ui(size: 12.5)
                                    .copyWith(color: ka.inkMuted, height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ],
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
                  ],
                ),
              ),
            ),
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
                    onPressed: () {
                      Haptics.tap();
                      Navigator.of(context).pop(_title);
                    },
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

  /// The engine's newer counters, each shown only when it did something.
  /// Unreadable pages come last: the degraded banner already leads with
  /// them, so here they're just the number.
  List<(String, int)> _qualityRows(AppLocalizations l10n, ImportQuality q) => [
    if (q.pagesRecognized > 0) (l10n.impPagesRecognized, q.pagesRecognized),
    if (q.headingsInferred > 0) (l10n.impHeadingsFound, q.headingsInferred),
    if (q.dropCapsRepaired > 0) (l10n.impDropCapsRepaired, q.dropCapsRepaired),
    if (q.garbledCharsRemoved > 0)
      (l10n.impGarbledRemoved, q.garbledCharsRemoved),
    if (q.unreadablePages > 0) (l10n.impUnreadablePagesRow, q.unreadablePages),
  ];

  String _repairSummary(AppLocalizations l10n, ImportQuality q) {
    final parts = <String>[
      if (q.headerFooterLinesStripped > 0)
        l10n.impRepHeaders(q.headerFooterLinesStripped),
      if (q.pageNumbersStripped > 0)
        l10n.impRepPageNumbers(q.pageNumbersStripped),
      if (q.tocLinesStripped > 0) l10n.impRepTocLines(q.tocLinesStripped),
      if (q.footnoteMarkersStripped > 0)
        l10n.impRepFootnotes(q.footnoteMarkersStripped),
      if (q.hyphensRepaired > 0) l10n.impRepHyphens(q.hyphensRepaired),
      if (q.linesMerged > 0) l10n.impRepLines(q.linesMerged),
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

/// A friendly heads-up that part of the book is missing or garbled —
/// clear enough to notice, calm enough not to read as a failure (the
/// import still works).
class _DegradedBanner extends StatelessWidget {
  const _DegradedBanner({required this.pages});

  final int pages;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: ka.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ka.accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(context.icons.warning, size: 18, color: ka.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.impDegradedTitle,
                  style: ka.ui(size: 13.5, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.impDegradedBody(pages),
                  style: ka
                      .ui(size: 12.5)
                      .copyWith(color: ka.inkMuted, height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Label/number rows for the engine's quality counters, in a hairline
/// card matching the stat chips.
class _QualityRows extends StatelessWidget {
  const _QualityRows({required this.rows});

  final List<(String, int)> rows;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: ka.hairline),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      rows[i].$1,
                      style: ka.ui(size: 12.5).copyWith(color: ka.inkMuted),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${rows[i].$2}',
                    style: ka.mono(size: 12.5).copyWith(color: ka.ink),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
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
