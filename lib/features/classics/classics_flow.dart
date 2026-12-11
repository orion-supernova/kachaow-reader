import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../l10n/app_localizations.dart';
import '../library/import_flow.dart';
import '../library/import_issue_text.dart';
import '../library/import_service.dart';
import 'catalog_models.dart';
import 'classics_catalog.dart';
import 'starter_books.dart';
import '../../core/theme/ka_tokens.dart';

/// The toast for a catalog failure.
String catalogErrorText(AppLocalizations l10n, Object error) => switch (error) {
  CatalogException(problem: CatalogProblem.offline) => l10n.clsOffline,
  CatalogException(problem: CatalogProblem.notFree) => l10n.clsNotFree,
  CatalogException(problem: CatalogProblem.tooLarge) => l10n.clsTooLarge,
  _ => l10n.clsError,
};

/// Adds a bundled starter book (no network), behind the usual import
/// card, and says so. Returns the book id, or null on failure.
Future<String?> addStarterBookWithFeedback(
  BuildContext context,
  WidgetRef ref,
  StarterBook book,
) async {
  final l10n = AppLocalizations.of(context)!;
  try {
    final id = await awaitWithImportCard(
      context,
      ref.read(addStarterBookProvider)(book),
      label: l10n.ob4BookAdding,
      grace: KaMotion.progressGrace,
    );
    Haptics.press();
    if (context.mounted) {
      KaToast.show(
        context,
        message: l10n.ob4BookAdded(book.title),
        icon: context.icons.check,
      );
    }
    return id;
  } catch (e) {
    if (context.mounted) {
      KaToast.show(
        context,
        message: importErrorText(l10n, e),
        icon: context.icons.warning,
      );
    }
    return null;
  }
}

/// Downloads [book] behind a cancellable progress card, then hands it to
/// the ordinary import flow (duplicate check, preview, commit). Every
/// failure ends in a friendly toast. Returns the book id, or null.
Future<String?> downloadAndImportClassic(
  BuildContext context,
  WidgetRef ref,
  CatalogBook book,
) async {
  final l10n = AppLocalizations.of(context)!;
  final job = _DownloadJob();
  final future = ref
      .read(classicsCatalogProvider)
      .download(book, onProgress: job.report, isCancelled: () => job.cancelled);
  future.ignore();
  final outcome = await showImportDialog<_Outcome>(
    context,
    builder: (_) => _DownloadDialog(
      job: job,
      future: future,
      label: l10n.clsDownloading(book.title),
    ),
  );
  job.cancelled = true;
  job.dispose();
  if (!context.mounted) return null;
  if (outcome == null || outcome.cancelled) {
    KaToast.show(context, message: l10n.impCancelled, icon: context.icons.info);
    return null;
  }
  if (outcome.error case final error?) {
    KaToast.show(
      context,
      message: catalogErrorText(l10n, error),
      icon: context.icons.warning,
    );
    return null;
  }
  return importPickedFile(context, ref, outcome.file!);
}

class _DownloadJob {
  final progress = ValueNotifier<double?>(null);
  bool cancelled = false;
  bool _disposed = false;

  void report(double? f) {
    if (!_disposed) progress.value = f;
  }

  void dispose() {
    _disposed = true;
    progress.dispose();
  }
}

class _Outcome {
  const _Outcome.done(PickedFile this.file) : error = null, cancelled = false;
  const _Outcome.failed(Object this.error) : file = null, cancelled = false;
  const _Outcome.cancelled() : file = null, error = null, cancelled = true;

  final PickedFile? file;
  final Object? error;
  final bool cancelled;
}

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({
    required this.job,
    required this.future,
    required this.label,
  });

  final _DownloadJob job;
  final Future<PickedFile> future;
  final String label;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.future.then(
      (file) => _close(_Outcome.done(file)),
      onError: (Object e) => _close(
        isCatalogCancel(e) ? const _Outcome.cancelled() : _Outcome.failed(e),
      ),
    );
  }

  void _close(_Outcome outcome) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(outcome);
  }

  void _cancel() {
    Haptics.tap();
    widget.job.cancelled = true;
    _close(const _Outcome.cancelled());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<double?>(
      valueListenable: widget.job.progress,
      builder: (context, f, _) => ImportProgressCard(
        label: widget.label,
        fraction: f,
        cancelLabel: l10n.cancel,
        onCancel: _cancel,
      ),
    );
  }
}
