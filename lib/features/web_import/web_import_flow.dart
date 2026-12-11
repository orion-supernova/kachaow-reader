import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../library/import_flow.dart';
import '../library/import_service.dart';
import 'web_article_importer.dart';
import 'web_link.dart';

/// "Add a web article": asks for a link (offering the one on the
/// clipboard), then runs [importWebLink]. Returns the new book's id.
Future<String?> promptAndImportWebLink(
  BuildContext context,
  WidgetRef ref, {
  bool openExistingInReader = true,
}) async {
  final l10n = AppLocalizations.of(context)!;
  var initial = '';
  try {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final link = findWebLink(clip?.text ?? '');
    if (link != null) initial = link.toString();
  } catch (_) {}
  if (!context.mounted) return null;
  final text = await showKaInputDialog(
    context,
    title: l10n.webLinkDialogTitle,
    hint: l10n.webLinkDialogHint,
    initial: initial,
    confirmLabel: l10n.webLinkDialogAction,
  );
  if (text == null || !context.mounted) return null;
  final url = findWebLink(text);
  if (url == null) {
    KaToast.show(
      context,
      message: l10n.webLinkInvalid,
      icon: context.icons.warning,
    );
    return null;
  }
  return importWebLink(
    context,
    ref,
    url,
    openExistingInReader: openExistingInReader,
  );
}

/// Fetches [url] behind a cancellable progress card and hands the result
/// to the ordinary import flow (duplicate check, preview, commit). Every
/// failure ends in a friendly toast. Returns the book's id, or null.
Future<String?> importWebLink(
  BuildContext context,
  WidgetRef ref,
  Uri url, {
  bool openExistingInReader = true,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final locale = Localizations.maybeLocaleOf(context);
  final acceptLanguage = locale?.languageCode == 'tr'
      ? 'tr-TR,tr;q=0.9,en;q=0.8'
      : null;

  final job = _WebJob();
  final future = ref
      .read(webArticleImporterProvider)
      .prepare(
        url,
        onProgress: job.report,
        isCancelled: () => job.cancelled,
        acceptLanguage: acceptLanguage,
      );
  // The card reports the outcome; a late error after a cancel is dropped.
  future.ignore();
  final outcome = await showImportDialog<_WebOutcome>(
    context,
    builder: (_) => _WebFetchDialog(job: job, future: future),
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
      message: webImportErrorText(l10n, error),
      icon: context.icons.warning,
    );
    return null;
  }
  return importPickedFile(
    context,
    ref,
    outcome.file!,
    openExistingInReader: openExistingInReader,
  );
}

/// The toast for a web import that failed with [error].
String webImportErrorText(AppLocalizations l10n, Object error) =>
    switch (error) {
      WebFetchException(:final problem) => switch (problem) {
        WebFetchProblem.offline => l10n.webErrOffline,
        WebFetchProblem.notFound => l10n.webErrNotFound,
        WebFetchProblem.blocked => l10n.webErrBlocked,
        WebFetchProblem.serverError => l10n.webErrServer,
        WebFetchProblem.tooLarge => l10n.webErrTooLarge,
        WebFetchProblem.unsupported => l10n.webErrUnsupported,
      },
      WebArticleException(:final problem) => switch (problem) {
        WebArticleProblem.notArticle => l10n.webErrNotArticle,
        WebArticleProblem.paywalled => l10n.webErrPaywall,
        WebArticleProblem.needsJavascript => l10n.webErrJavascript,
      },
      _ => l10n.webErrNotArticle,
    };

class _WebJob {
  final progress = ValueNotifier<WebImportProgress>(
    const WebImportProgress.page(),
  );
  bool cancelled = false;
  bool _disposed = false;

  void report(WebImportProgress p) {
    if (!_disposed) progress.value = p;
  }

  void dispose() {
    _disposed = true;
    progress.dispose();
  }
}

class _WebOutcome {
  const _WebOutcome.done(PickedFile this.file) : error = null, cancelled = false;
  const _WebOutcome.failed(Object this.error) : file = null, cancelled = false;
  const _WebOutcome.cancelled() : file = null, error = null, cancelled = true;

  final PickedFile? file;
  final Object? error;
  final bool cancelled;
}

class _WebFetchDialog extends StatefulWidget {
  const _WebFetchDialog({required this.job, required this.future});

  final _WebJob job;
  final Future<PickedFile> future;

  @override
  State<_WebFetchDialog> createState() => _WebFetchDialogState();
}

class _WebFetchDialogState extends State<_WebFetchDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.future.then(
      (file) => _close(_WebOutcome.done(file)),
      onError: (Object e) => _close(
        e is WebImportCancelled
            ? const _WebOutcome.cancelled()
            : _WebOutcome.failed(e),
      ),
    );
  }

  void _close(_WebOutcome outcome) {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(outcome);
  }

  void _cancel() {
    Haptics.tap();
    widget.job.cancelled = true;
    _close(const _WebOutcome.cancelled());
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<WebImportProgress>(
      valueListenable: widget.job.progress,
      builder: (context, p, _) => ImportProgressCard(
        label: p.pictures
            ? l10n.webSavingPictures(p.done, p.total)
            : l10n.webFetching,
        fraction: p.pictures && p.total > 0 ? p.done / p.total : null,
        cancelLabel: l10n.cancel,
        onCancel: _cancel,
      ),
    );
  }
}
