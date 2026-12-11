import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_toast.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../library/import_flow.dart' show awaitWithImportCard;
import '../reader/annotations/lookup_service.dart' show shareTextProvider;
import '../reader/annotations/selection_menu.dart' show highlightColorName;
import '../reader/paged/book_layout.dart';
import '../reader/reader_sheet_kit.dart' show ReaderChoice;
import 'export_folder.dart';
import 'export_settings_screen.dart';
import 'highlights_formats.dart';
import 'readwise.dart';

/// The ways the notebook can export a book's highlights beyond Markdown.
enum HighlightsExportKind { text, csv, obsidian, readwise }

final readwiseTokenStoreProvider = Provider<ReadwiseTokenStore>(
  (ref) => const SecureReadwiseTokenStore(),
);

final readwiseClientProvider = Provider<ReadwiseClient>((ref) {
  final client = ReadwiseClient();
  ref.onDispose(client.close);
  return client;
});

final readwiseLedgerProvider = Provider<ReadwiseSentLedger>(
  (ref) => ReadwiseSentLedger(ref.watch(sharedPrefsProvider)),
);

final exportFolderProvider = Provider<ExportFolder>((ref) => ExportFolder());

/// Hands files to the platform share sheet; replaceable in tests.
typedef ShareFilesFn =
    Future<void> Function(List<XFile> files, {String? subject, Rect? origin});

final shareFilesProvider = Provider<ShareFilesFn>(
  (ref) => (List<XFile> files, {String? subject, Rect? origin}) async {
    await SharePlus.instance.share(
      ShareParams(files: files, subject: subject, sharePositionOrigin: origin),
    );
  },
);

/// The menu rows for [HighlightsExportKind], to put after the Markdown
/// ones.
List<ReaderChoice<HighlightsExportKind>> highlightsExportChoices(
  BuildContext context,
) {
  final l10n = AppLocalizations.of(context)!;
  return [
    ReaderChoice(
      HighlightsExportKind.text,
      l10n.hxShareText,
      icon: context.icons.notes,
    ),
    ReaderChoice(
      HighlightsExportKind.csv,
      l10n.hxCsv,
      icon: context.icons.download,
    ),
    ReaderChoice(
      HighlightsExportKind.obsidian,
      l10n.hxObsidian,
      icon: context.icons.book,
    ),
    ReaderChoice(
      HighlightsExportKind.readwise,
      l10n.hxReadwise,
      icon: context.icons.globe,
    ),
  ];
}

/// Runs one export of a book's [highlights]. The caller has already
/// cleared the Pro gate. Feedback (saved, sent, what went wrong) is a toast.
Future<void> runHighlightsExport(
  BuildContext context,
  WidgetRef ref,
  HighlightsExportKind kind, {
  required String bookId,
  required String title,
  required String author,
  required List<Token> tokens,
  required List<BookChapter> chapters,
  required List<Highlight> highlights,
  Rect? origin,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final items = collectExportHighlights(
    tokens: tokens,
    chapters: chapters,
    highlights: highlights,
  );
  final book = await _exportBook(ref, bookId, title, author);
  if (!context.mounted) return;
  final labels = HighlightsExportLabels(
    colorName: (c) => highlightColorName(l10n, c),
    underline: l10n.hlUnderline,
    untitledChapter: l10n.readerBeginning,
    notePrefix: l10n.hxNotePrefix,
    byAuthor: l10n.hxByAuthor,
  );
  Haptics.tap();
  switch (kind) {
    case HighlightsExportKind.text:
      await ref.read(shareTextProvider)(
        buildHighlightsPlainText(book: book, highlights: items, labels: labels),
        subject: book.title,
        origin: origin,
      );
    case HighlightsExportKind.csv:
      final csv = buildHighlightsCsv(
        book: book,
        highlights: items,
        colorName: labels.colorName,
      );
      await _shareFile(
        ref,
        '${safeFileName(book.title)}.csv',
        csv,
        'text/csv',
        subject: book.title,
        origin: origin,
      );
    case HighlightsExportKind.obsidian:
      if (!context.mounted) return;
      await _toObsidian(context, ref, book, items, labels, origin);
    case HighlightsExportKind.readwise:
      if (!context.mounted) return;
      await _toReadwise(context, ref, bookId, book, items);
  }
}

/// The book as the exports describe it, with its stored language when the
/// row is at hand.
Future<ExportBook> _exportBook(
  WidgetRef ref,
  String bookId,
  String title,
  String author,
) async {
  Book? row;
  try {
    row = await ref.read(libraryRepositoryProvider).getBook(bookId);
  } catch (_) {}
  return ExportBook(
    title: title,
    author: author,
    source: row?.sourceUrl,
    language: row?.language,
  );
}

Future<void> _shareFile(
  WidgetRef ref,
  String name,
  String content,
  String mime, {
  String? subject,
  Rect? origin,
}) async {
  final dir = await getTemporaryDirectory();
  final folder = Directory(
    '${dir.path}${Platform.pathSeparator}highlights_export',
  );
  await folder.create(recursive: true);
  final file = File('${folder.path}${Platform.pathSeparator}$name');
  await file.writeAsBytes(utf8.encode(content), flush: true);
  await ref.read(shareFilesProvider)(
    [XFile(file.path, mimeType: mime, name: name)],
    subject: subject,
    origin: origin,
  );
}

Future<void> _toObsidian(
  BuildContext context,
  WidgetRef ref,
  ExportBook book,
  List<ExportHighlight> items,
  HighlightsExportLabels labels,
  Rect? origin,
) async {
  final l10n = AppLocalizations.of(context)!;
  final note = buildObsidianNote(
    book: book,
    highlights: items,
    labels: labels,
    exportedAt: DateTime.now(),
  );
  final name = '${safeFileName(book.title)}.md';

  // No folder support here: the note goes out as a file to save by hand.
  if (!ExportFolder.supported) {
    await _shareFile(ref, name, note, 'text/markdown', origin: origin);
    return;
  }

  final folder = ref.read(exportFolderProvider);
  var result = await folder.write(name, note);
  if (result == FolderWriteResult.noFolder ||
      result == FolderWriteResult.lost) {
    if (result == FolderWriteResult.lost && context.mounted) {
      KaToast.show(
        context,
        message: l10n.hxObsidianLost,
        icon: context.icons.warning,
      );
    }
    // Ask once for the folder, then try again.
    final picked = await folder.pick();
    if (picked == null) return;
    result = await folder.write(name, note);
  }
  if (!context.mounted) return;
  switch (result) {
    case FolderWriteResult.written:
      final where = await folder.name();
      if (!context.mounted) return;
      KaToast.show(
        context,
        message: l10n.hxObsidianSaved(where ?? 'Obsidian'),
        icon: context.icons.check,
      );
    case FolderWriteResult.unsupported:
      await _shareFile(ref, name, note, 'text/markdown', origin: origin);
    case FolderWriteResult.lost:
      KaToast.show(
        context,
        message: l10n.hxObsidianLost,
        icon: context.icons.warning,
      );
    case FolderWriteResult.noFolder || FolderWriteResult.failed:
      KaToast.show(
        context,
        message: l10n.hxObsidianFailed,
        icon: context.icons.warning,
      );
  }
}

Future<void> _toReadwise(
  BuildContext context,
  WidgetRef ref,
  String bookId,
  ExportBook book,
  List<ExportHighlight> items,
) async {
  final l10n = AppLocalizations.of(context)!;
  try {
    final result = await awaitWithImportCard(
      context,
      sendBookToReadwise(
        client: ref.read(readwiseClientProvider),
        tokens: ref.read(readwiseTokenStoreProvider),
        ledger: ref.read(readwiseLedgerProvider),
        bookId: bookId,
        book: book,
        highlights: items,
      ),
      label: l10n.hxSending,
      grace: const Duration(milliseconds: 300),
    );
    if (!context.mounted) return;
    KaToast.show(
      context,
      message: result.sent == 0
          ? l10n.hxReadwiseUpToDate
          : l10n.hxReadwiseSent(result.sent),
      icon: context.icons.check,
    );
  } on ReadwiseException catch (e) {
    if (!context.mounted) return;
    final openSettings =
        e.failure == ReadwiseFailure.notConnected ||
        e.failure == ReadwiseFailure.badToken;
    KaToast.show(
      context,
      message: readwiseFailureText(l10n, e.failure),
      icon: context.icons.warning,
      actionLabel: openSettings ? l10n.hxConnect : null,
      onAction: openSettings
          ? () => Navigator.of(context).push(
              KaPageRoute<void>(builder: (_) => const ExportSettingsScreen()),
            )
          : null,
    );
  }
}

/// The friendly line for a Readwise [failure].
String readwiseFailureText(AppLocalizations l10n, ReadwiseFailure failure) =>
    switch (failure) {
      ReadwiseFailure.notConnected => l10n.hxReadwiseNotConnected,
      ReadwiseFailure.badToken => l10n.hxReadwiseBadToken,
      ReadwiseFailure.rateLimited => l10n.hxReadwiseRateLimited,
      ReadwiseFailure.offline => l10n.hxOffline,
      ReadwiseFailure.server => l10n.hxReadwiseServer,
    };
