import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../l10n/app_localizations.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/nav/ka_route.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../ingestion/extractors/extractor.dart';
import '../../ingestion/extractors/pdf/pdf_import.dart'
    show PdfImportPhase, PdfImportProgress;
import '../../models/import_quality.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import 'book_card.dart';
import 'duplicate_sheet.dart';
import 'import_issue_text.dart';
import 'import_service.dart';

/// Full import interaction: pick file(s) → duplicate check → progress →
/// quality report → commit or discard. Returns the new (or, after "Open
/// existing", the existing) book id, or null.
///
/// One file: the exact-file check runs on the bytes' hash *before* the
/// slow parse; a "looks like the same book" check runs right after it.
/// Either match opens [DuplicateSheet] (open existing / replace / keep
/// both / cancel). Several files ([allowMultiple]): each new book is added
/// without its own preview, duplicates are skipped, and one summary sheet
/// at the end lists them for review — no sheet per file.
///
/// [openExistingInReader]: "Open existing" pushes the reader (the
/// library); onboarding passes false and just takes the returned id.
Future<String?> runImportFlow(
  BuildContext context,
  WidgetRef ref, {
  bool allowMultiple = true,
  bool openExistingInReader = true,
}) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;

  // 1. Pick. A brief card covers the lag before the OS picker sheet
  // appears; it auto-dismisses once the picker resolves (pick or cancel).
  final pickFuture = service.pickFiles(allowMultiple: allowMultiple);
  await showImportDialog<void>(
    context,
    builder: (dialogContext) {
      // whenComplete's own future re-throws a picker error; that error is
      // reported where pickFuture is awaited below, so ignore this copy
      // rather than let it surface as an unhandled async error.
      pickFuture.whenComplete(() {
        if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      }).ignore();
      return ImportProgressCard(label: l10n.openingFileBrowser);
    },
  );
  List<PickedFile> picked;
  try {
    picked = await pickFuture;
  } catch (e) {
    if (context.mounted) _toastError(context, e);
    return null;
  }
  if (picked.isEmpty || !context.mounted) return null;

  if (picked.length == 1) {
    return importPickedFile(
      context,
      ref,
      picked.single,
      openExistingInReader: openExistingInReader,
    );
  }
  return importPickedBatch(
    context,
    ref,
    picked,
    openExistingInReader: openExistingInReader,
  );
}

/// Imports one already-picked file: duplicate checks, the ingest card,
/// the preview sheet and the commit. See [runImportFlow].
Future<String?> importPickedFile(
  BuildContext context,
  WidgetRef ref,
  PickedFile file, {
  bool openExistingInReader = true,
}) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;

  // 2. Same file already imported? Hashing is quick, so the card only
  // appears if it isn't (a very large scan).
  var picked = file;
  DuplicateMatch? match;
  try {
    picked = await awaitWithImportCard(
      context,
      service.hashed(picked),
      label: l10n.dupChecking,
      grace: const Duration(milliseconds: 250),
    );
    match = await service.findExactDuplicate(picked);
  } catch (_) {
    // A failed lookup must never block an import: parse and check after.
  }
  if (!context.mounted) return null;

  // 3. Parse, then look for the same book from a different file.
  PendingImport? pending;
  if (match == null) {
    pending = await runIngestStep(context, ref, picked);
    if (pending == null || !context.mounted) return null;
    match = await service.checkDuplicate(pending);
    if (!context.mounted) return null;
  }

  if (match != null) {
    final (id, _) = await resolveDuplicate(
      context,
      ref,
      file: picked,
      pending: pending,
      match: match,
      openExistingInReader: openExistingInReader,
    );
    return id;
  }
  return _reviewAndCommit(context, ref, pending!);
}

/// Imports several files at once: one hash pass skips files already in
/// the library before any parsing, the rest are parsed and added one by
/// one (no preview each), and a single [BatchDuplicatesSheet] at the end
/// lists every skipped duplicate for optional review. Returns the first
/// added book's id (or the existing book opened from the review), or null.
Future<String?> importPickedBatch(
  BuildContext context,
  WidgetRef ref,
  List<PickedFile> files, {
  bool openExistingInReader = true,
}) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;

  // 1. Hash everything and drop exact duplicates — of library books, and
  // of each other (the same file picked twice).
  final skipped = <SkippedDuplicate>[];
  final fresh = <PickedFile>[];
  var failed = 0;
  Future<void> sort() async {
    final seen = <String>{};
    for (final f in files) {
      final PickedFile h;
      try {
        h = await service.hashed(f);
      } catch (_) {
        fresh.add(f); // unhashable: let the parse decide
        continue;
      }
      if (!seen.add(h.hash!)) continue;
      final m = await service.findExactDuplicate(h);
      if (m == null) {
        fresh.add(h);
      } else {
        skipped.add(SkippedDuplicate(file: h, match: m));
      }
    }
  }

  try {
    await awaitWithImportCard(
      context,
      sort(),
      label: l10n.dupBatchChecking(files.length),
      grace: const Duration(milliseconds: 250),
    );
  } catch (e) {
    if (context.mounted) _toastError(context, e);
    return null;
  }
  if (!context.mounted) return null;

  // 2. Parse and add the new ones.
  final added = <String>[];
  for (var i = 0; i < fresh.length; i++) {
    final outcome = await ingestWithCard(
      context,
      ref,
      fresh[i],
      step: l10n.dupBatchStep(i + 1, fresh.length),
    );
    if (!context.mounted) return added.firstOrNull;
    if (outcome.cancelled) {
      KaToast.show(
        context,
        message: l10n.impCancelled,
        icon: context.icons.info,
      );
      break;
    }
    final pending = outcome.pending;
    if (pending == null) {
      failed++;
      continue;
    }
    final similar = await service.checkDuplicate(pending);
    if (similar != null) {
      skipped.add(
        SkippedDuplicate(file: fresh[i], match: similar, pending: pending),
      );
      continue;
    }
    if (!context.mounted) return added.firstOrNull;
    try {
      added.add(
        await awaitWithImportCard(
          context,
          service.commit(pending),
          label: l10n.addingToLibrary,
          step: l10n.dupBatchStep(i + 1, fresh.length),
        ),
      );
    } catch (_) {
      failed++;
    }
    if (!context.mounted) return added.firstOrNull;
  }

  // 3. One summary. Without duplicates a toast says it all.
  if (skipped.isEmpty) {
    final parts = [
      if (added.isNotEmpty) l10n.dupBatchAddedToast(added.length),
      if (failed > 0) l10n.dupBatchFailed(failed),
    ];
    if (parts.isNotEmpty) {
      KaToast.show(
        context,
        message: parts.join(' · '),
        icon: failed > 0 ? context.icons.warning : context.icons.check,
      );
    }
    return added.firstOrNull;
  }

  String? opened;
  while (skipped.isNotEmpty && context.mounted) {
    final index = await showKaSheet<int>(
      context,
      builder: (_) => BatchDuplicatesSheet(
        skipped: List.of(skipped),
        added: added.length,
        failed: failed,
      ),
    );
    if (index == null || !context.mounted) break;
    final item = skipped[index];
    final (id, action) = await resolveDuplicate(
      context,
      ref,
      file: item.file,
      pending: item.pending,
      match: item.match,
      openExistingInReader: openExistingInReader,
    );
    if (id == null) continue; // cancelled: back to the summary
    skipped.removeAt(index);
    if (action == DuplicateAction.openExisting) {
      opened = id;
      break; // the reader is open now
    }
    added.add(id);
  }
  return opened ?? added.firstOrNull;
}

/// Shows [DuplicateSheet] for [match] and carries out the choice. Parses
/// [file] first if that hasn't happened yet ([pending] null) and the
/// choice needs it. Returns the resulting book id (the existing one for
/// "Open existing" and "Replace", the new one for "Keep both"), or null
/// when cancelled or failed, plus the action taken.
Future<(String?, DuplicateAction)> resolveDuplicate(
  BuildContext context,
  WidgetRef ref, {
  required PickedFile file,
  required DuplicateMatch match,
  PendingImport? pending,
  bool openExistingInReader = true,
}) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;
  final action = await showDuplicateSheet(context, match);
  if (!context.mounted) return (null, action);

  switch (action) {
    case DuplicateAction.cancel:
      return (null, action);

    case DuplicateAction.openExisting:
      if (openExistingInReader) {
        final book =
            await ref.read(libraryRepositoryProvider).getBook(match.book.id) ??
            match.book;
        if (context.mounted) {
          unawaited(
            Navigator.of(
              context,
            ).push(KaPageRoute<void>(builder: (_) => ReaderScreen(book: book))),
          );
        }
      }
      return (match.book.id, action);

    case DuplicateAction.replace:
      pending ??= await runIngestStep(context, ref, file);
      if (pending == null || !context.mounted) return (null, action);
      final ReplaceOutcome outcome;
      try {
        outcome = await awaitWithImportCard(
          context,
          service.replace(pending, match.book),
          label: l10n.dupReplacing,
        );
      } catch (e) {
        if (context.mounted) _toastError(context, e);
        return (null, action);
      }
      if (context.mounted) {
        KaToast.show(
          context,
          message: outcome.positionsExact
              ? l10n.dupReplacedKept(match.book.title)
              : l10n.dupReplacedApprox(match.book.title),
          icon: context.icons.check,
        );
      }
      return (outcome.bookId, action);

    case DuplicateAction.keepBoth:
      pending ??= await runIngestStep(context, ref, file);
      if (pending == null || !context.mounted) return (null, action);
      final title = await service.copyTitle(pending.result.title);
      if (!context.mounted) return (null, action);
      final id = await _reviewAndCommit(
        context,
        ref,
        pending,
        initialTitle: title,
      );
      return (id, action);
  }
}

/// The preview sheet, then the commit behind a loader, then the "added"
/// toast. Returns the new id, or null when discarded or failed.
Future<String?> _reviewAndCommit(
  BuildContext context,
  WidgetRef ref,
  PendingImport pending, {
  String? initialTitle,
}) async {
  final service = ref.read(importServiceProvider);
  final l10n = AppLocalizations.of(context)!;

  // The sheet returns the (possibly renamed) title on confirm, or null on
  // discard.
  final chosenTitle = await showKaSheet<String>(
    context,
    builder: (_) =>
        ImportReceiptSheet(pending: pending, initialTitle: initialTitle),
  );
  if (chosenTitle == null || !context.mounted) return null;

  // Committing writes the token cache and renders the cover (slow for
  // PDFs) — show a loader so the tap has feedback.
  final String id;
  try {
    id = await awaitWithImportCard(
      context,
      service.commit(pending, titleOverride: chosenTitle),
      label: l10n.addingToLibrary,
    );
  } catch (e) {
    if (context.mounted) _toastError(context, e);
    return null;
  }

  if (context.mounted) {
    KaToast.show(
      context,
      message: l10n.addedToLibrary.replaceAll('%s', chosenTitle),
      icon: context.icons.check,
    );
  }
  return id;
}

void _toastError(BuildContext context, Object error) {
  KaToast.show(
    context,
    message: importErrorText(AppLocalizations.of(context)!, error),
    icon: context.icons.warning,
  );
}

/// Awaits [future] behind an [ImportProgressCard] showing [label] (and an
/// optional batch [step] caption), closing the card when it settles;
/// returns its value or rethrows its error. With a [grace] period the
/// card only appears if the work outlasts it, so quick steps never flash
/// a dialog.
Future<T> awaitWithImportCard<T>(
  BuildContext context,
  Future<T> future, {
  required String label,
  String? step,
  Duration grace = Duration.zero,
}) async {
  // Observed here so an error is never reported as unhandled; the caller
  // gets it from the final await.
  var settled = false;
  final done = Completer<void>();
  future.then(
    (_) {
      settled = true;
      if (!done.isCompleted) done.complete();
    },
    onError: (Object _) {
      settled = true;
      if (!done.isCompleted) done.complete();
    },
  );
  if (grace > Duration.zero) {
    final timer = Timer(grace, () {
      if (!done.isCompleted) done.complete();
    });
    await done.future;
    timer.cancel();
  }
  if (!settled && context.mounted) {
    await showImportDialog<void>(
      context,
      builder: (_) => _AwaitCard(future: future, label: label, step: step),
    );
  }
  return future;
}

/// A progress card that closes itself once [future] settles. Listens in
/// [State.initState] so rebuilds can't pop twice.
class _AwaitCard extends StatefulWidget {
  const _AwaitCard({required this.future, required this.label, this.step});

  final Future<Object?> future;
  final String label;
  final String? step;

  @override
  State<_AwaitCard> createState() => _AwaitCardState();
}

class _AwaitCardState extends State<_AwaitCard> {
  var _closed = false;

  @override
  void initState() {
    super.initState();
    widget.future.then((_) => _close(), onError: (Object _) => _close());
  }

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) =>
      ImportProgressCard(label: widget.label, caption: widget.step);
}

/// Presents an import progress card over a soft dim: it fades and settles
/// in, and can't be dismissed by tapping outside (the flow closes it).
Future<T?> showImportDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  final ka = KaTheme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(
      alpha: ka.brightness == Brightness.dark ? 0.5 : 0.22,
    ),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, _) => builder(context),
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// Parses [picked] behind the "reading & repairing" card and returns the
/// import to preview, or null when it failed or the user cancelled (either
/// way a toast has already said why).
///
/// For PDFs the card follows the engine's real phases — reading pages,
/// recognizing text page x of y (determinate bar), repairing. Other
/// formats run in a single isolate hop and keep the indeterminate loader.
///
/// Cancel flips the job's flag, closes the card straight away and shows
/// "Import cancelled.". The flag stops the work itself for every format:
/// the ingestion isolate is killed within a few dozen milliseconds, and a
/// PDF's main-isolate repair steps (second engine, OCR) stop at the next
/// page. Nothing reaches disk before commit, so there is nothing else to
/// undo; a late result or error is dropped.
Future<PendingImport?> runIngestStep(
  BuildContext context,
  WidgetRef ref,
  PickedFile picked,
) async {
  final l10n = AppLocalizations.of(context)!;
  final outcome = await ingestWithCard(context, ref, picked);
  if (!context.mounted) return null;
  if (outcome.cancelled) {
    KaToast.show(context, message: l10n.impCancelled, icon: context.icons.info);
    return null;
  }
  if (outcome.error case final error?) {
    _toastError(context, error);
    return null;
  }
  return outcome.pending;
}

/// [runIngestStep] without the toasts: parses [picked] behind the
/// progress card (captioned with [step] in a batch) and reports how it
/// ended, for callers that summarise failures themselves.
Future<IngestOutcome> ingestWithCard(
  BuildContext context,
  WidgetRef ref,
  PickedFile picked, {
  String? step,
}) async {
  final job = _IngestJob();
  final future = ref
      .read(importServiceProvider)
      .ingest(picked, onProgress: job.report, isCancelled: () => job.cancelled);
  // The card handles the outcome; this keeps a late error after the card
  // is gone from surfacing as unhandled.
  future.ignore();
  final outcome = await showImportDialog<IngestOutcome>(
    context,
    builder: (_) => _IngestDialog(job: job, future: future, step: step),
  );
  // However the card closed, stop any OCR that is still running.
  job.cancelled = true;
  job.dispose();

  final error = outcome?.error;
  final wasCancelled =
      outcome == null ||
      outcome.cancelled ||
      (error is ExtractionException &&
          error.code == ImportIssueCode.importCancelled);
  if (wasCancelled) return const IngestOutcome.cancelled();
  return outcome;
}

/// Shared state between the ingest call and its card: the latest PDF
/// phase (null until the engine reports one) and the cancel flag.
class _IngestJob {
  final progress = ValueNotifier<PdfImportProgress?>(null);
  bool cancelled = false;
  bool _disposed = false;

  void report(PdfImportProgress p) {
    // The engine can still report after the card closed (cancel, or a
    // late callback from the last OCR page).
    if (!_disposed) progress.value = p;
  }

  void dispose() {
    _disposed = true;
    progress.dispose();
  }
}

/// How the ingest card closed: with a parsed import, an error, or a
/// user cancel.
class IngestOutcome {
  const IngestOutcome.done(PendingImport this.pending)
    : error = null,
      cancelled = false;
  const IngestOutcome.failed(Object this.error)
    : pending = null,
      cancelled = false;
  const IngestOutcome.cancelled()
    : pending = null,
      error = null,
      cancelled = true;

  final PendingImport? pending;
  final Object? error;
  final bool cancelled;
}

/// The "reading & repairing" card. Listens to the ingest future once
/// (in [State.initState], so rebuilds can't pop twice) and closes itself
/// with the outcome.
class _IngestDialog extends StatefulWidget {
  const _IngestDialog({required this.job, required this.future, this.step});

  final _IngestJob job;
  final Future<PendingImport> future;
  final String? step;

  @override
  State<_IngestDialog> createState() => _IngestDialogState();
}

class _IngestDialogState extends State<_IngestDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.future.then(
      (value) => _close(IngestOutcome.done(value)),
      // Always handled — after a cancel the error is simply dropped.
      onError: (Object e) => _close(IngestOutcome.failed(e)),
    );
  }

  void _close(IngestOutcome outcome) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(outcome);
  }

  void _cancel() {
    Haptics.tap();
    widget.job.cancelled = true;
    _close(const IngestOutcome.cancelled());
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
        return ImportProgressCard(
          label: label,
          caption: widget.step,
          fraction: fraction,
          cancelLabel: l10n.cancel,
          onCancel: _cancel,
        );
      },
    );
  }
}

/// The import flow's progress card: the brand loader and a label, plus —
/// when [fraction] is known — a slim determinate bar, and an optional
/// cancel action.
class ImportProgressCard extends StatelessWidget {
  const ImportProgressCard({
    super.key,
    required this.label,
    this.caption,
    this.fraction,
    this.cancelLabel,
    this.onCancel,
  });

  final String label;

  /// A small line above the label — "Book 2 of 5" in a batch.
  final String? caption;
  final double? fraction;
  final String? cancelLabel;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final f = fraction;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Material(
            type: MaterialType.transparency,
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
              decoration: BoxDecoration(
                color: ka.surfaceRaised,
                borderRadius: BorderRadius.circular(22),
                border: dark
                    ? Border.all(
                        color: Colors.white.withValues(alpha: 0.07),
                        width: 0.6,
                      )
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
                    blurRadius: 40,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (caption case final c?) ...[
                    Text(
                      c.toUpperCase(),
                      style: ka
                          .ui(
                            size: 11.5,
                            weight: FontWeight.w600,
                            color: ka.inkFaint,
                          )
                          .copyWith(letterSpacing: 0.6),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Row(
                    children: [
                      const KaLoader(size: 7),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          label,
                          style: ka.ui(size: 15, weight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                  if (f != null) ...[
                    const SizedBox(height: 18),
                    ImportProgressBar(value: f),
                  ],
                  if (onCancel != null) ...[
                    const SizedBox(height: 18),
                    KaButton(
                      label: cancelLabel ?? '',
                      style: KaButtonStyle.tonal,
                      expand: true,
                      onPressed: onCancel,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The OCR progress bar: a slim rounded track whose accent fill glides to
/// [value].
class ImportProgressBar extends StatelessWidget {
  const ImportProgressBar({super.key, required this.value});

  /// Fraction done, 0–1.
  final double value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      value: '${(value.clamp(0.0, 1.0) * 100).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => LibraryProgressBar(value: v, height: 5),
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
  const ImportReceiptSheet({
    super.key,
    required this.pending,
    this.initialTitle,
  });

  final PendingImport pending;

  /// Pre-filled title, e.g. "Title (2)" for a "Keep both" copy; defaults
  /// to the title found in the file.
  final String? initialTitle;

  @override
  State<ImportReceiptSheet> createState() => _ImportReceiptSheetState();
}

class _ImportReceiptSheetState extends State<ImportReceiptSheet> {
  late String _title = widget.initialTitle ?? widget.pending.result.title;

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
    final caption = ka
        .ui(size: 12, weight: FontWeight.w600, color: ka.inkFaint)
        .copyWith(letterSpacing: 0.6);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 22,
          right: 22,
          top: 6,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 18,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.importPreview.toUpperCase(), style: caption),
            const SizedBox(height: 8),
            // Editable title — tap the row (or the pencil) to rename before
            // adding to the library.
            KaPressable(
              onTap: _editTitle,
              pressedScale: 0.98,
              semanticLabel: l10n.renameBook,
              borderRadius: BorderRadius.circular(10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      _title,
                      style: ka.display(size: 24).copyWith(height: 1.15),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: ka.fill,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      context.icons.edit,
                      size: 15,
                      color: ka.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (result.author.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(result.author, style: ka.ui(size: 15, color: ka.inkMuted)),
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
                      spacing: 8,
                      runSpacing: 8,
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
                      const SizedBox(height: 12),
                      Text(
                        repairs,
                        style: ka
                            .ui(size: 13, color: ka.inkMuted)
                            .copyWith(height: 1.5),
                      ),
                    ],
                    if (quality.warnings.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(l10n.impWorthKnowing.toUpperCase(), style: caption),
                      for (final warning in quality.warnings) ...[
                        const SizedBox(height: 9),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 1),
                              child: Icon(
                                context.icons.info,
                                size: 16,
                                color: ka.inkFaint,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                localizeImportIssue(l10n, warning),
                                style: ka
                                    .ui(size: 13.5, color: ka.inkMuted)
                                    .copyWith(height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                    if (sample.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxHeight: 180),
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                        decoration: BoxDecoration(
                          color: ka.readerCanvas,
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 1,
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          child: Text(
                            sample.join('\n\n'),
                            style: ka
                                .display(size: 14.5, weight: FontWeight.w400)
                                .copyWith(color: ka.readerInk, height: 1.6),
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
                  child: KaButton(
                    label: l10n.discard,
                    style: KaButtonStyle.tonal,
                    large: true,
                    expand: true,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: KaButton(
                    label: l10n.addToLibrary,
                    large: true,
                    expand: true,
                    onPressed: () {
                      Haptics.tap();
                      Navigator.of(context).pop(_title);
                    },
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
    final dark = ka.brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      decoration: BoxDecoration(
        color: ka.accent.withValues(alpha: dark ? 0.14 : 0.08),
        borderRadius: BorderRadius.circular(14),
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
                  style: ka.ui(size: 14, weight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Text(
                  l10n.impDegradedBody(pages),
                  style: ka
                      .ui(size: 13, color: ka.inkMuted)
                      .copyWith(height: 1.4),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Label/number rows for the engine's quality counters, in a soft filled
/// card matching the stat tiles.
class _QualityRows extends StatelessWidget {
  const _QualityRows({required this.rows});

  final List<(String, int)> rows;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Container(height: 0.6, color: ka.hairline),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Expanded(child: Text(rows[i].$1, style: ka.ui(size: 14))),
                  const SizedBox(width: 12),
                  Text(
                    '${rows[i].$2}',
                    style: ka
                        .ui(
                          size: 14,
                          weight: FontWeight.w600,
                          color: ka.inkMuted,
                        )
                        .copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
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
      constraints: const BoxConstraints(minWidth: 76),
      padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: ka
                .ui(size: 18, weight: FontWeight.w700)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 1),
          Text(
            label.toUpperCase(),
            style: ka
                .ui(size: 10.5, weight: FontWeight.w600, color: ka.inkFaint)
                .copyWith(letterSpacing: 0.6),
          ),
        ],
      ),
    );
  }
}
