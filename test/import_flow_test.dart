import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/library/import_flow.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_import.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/import_quality.dart';

IngestionResult _result({
  ImportQuality quality = const ImportQuality(wordsRecovered: 9),
  int? chapterCount,
}) => IngestionResult(
  tokens: Tokenizer(
    FrequencySet.empty(),
  ).tokenize([RawBlock('A short book with a few words in it.')]),
  quality: quality,
  title: 'Book',
  author: 'Someone',
  chapterCount: chapterCount,
);

/// An ingestion service that reports whatever progress the test pushes
/// and finishes only when [gate] completes — standing in for a slow OCR
/// import without touching isolates or the platform.
class _FakeIngestion extends IngestionService {
  _FakeIngestion({this.error});

  final Object? error;
  final gate = Completer<void>();
  void Function(PdfImportProgress)? onProgress;
  bool Function()? isCancelled;
  var calls = 0;

  @override
  Future<IngestionResult> ingest({
    required String fileName,
    required Uint8List bytes,
    void Function(PdfImportProgress progress)? onPdfProgress,
    bool Function()? isCancelled,
  }) async {
    calls++;
    onProgress = onPdfProgress;
    this.isCancelled = isCancelled;
    await gate.future;
    if (isCancelled?.call() ?? false) {
      throw const ExtractionException(ImportIssueCode.importCancelled);
    }
    if (error case final e?) throw e;
    return _result();
  }
}

/// Pumps an app with a button that runs the ingest step for a fake file;
/// the step's return value lands in [results].
Future<List<PendingImport?>> _pumpIngest(
  WidgetTester tester,
  _FakeIngestion fake, {
  Locale locale = const Locale('en'),
}) async {
  final results = <PendingImport?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [ingestionServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => Center(
              child: TextButton(
                onPressed: () async => results.add(
                  await runIngestStep(
                    context,
                    ref,
                    PickedFile(name: 'scan.pdf', bytes: Uint8List(4)),
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return results;
}

/// Lets a toast time out so no timers are pending at teardown.
Future<void> _drainToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('shows real PDF phases with a determinate OCR bar, and cancel '
      'stops the import', (tester) async {
    final fake = _FakeIngestion();
    final results = await _pumpIngest(tester, fake);

    // Before the engine reports anything: the generic, indeterminate state.
    expect(find.text('Reading & repairing…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text('Cancel'), findsOneWidget);

    fake.onProgress!(const PdfImportProgress(PdfImportPhase.reading));
    await tester.pump();
    expect(find.text('Reading pages…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    fake.onProgress!(
      const PdfImportProgress(PdfImportPhase.recognizing, done: 2, total: 5),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Recognizing text (page 3 of 5)…'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, closeTo(0.4, 1e-9));

    fake.onProgress!(const PdfImportProgress(PdfImportPhase.repairing));
    await tester.pump();
    expect(find.text('Repairing…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    // Cancel: the flag the OCR loop polls flips, the dialog closes at
    // once, and the reader is told.
    expect(fake.isCancelled!(), isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fake.isCancelled!(), isTrue);
    expect(find.text('Repairing…'), findsNothing);
    expect(find.text('Import cancelled.'), findsOneWidget);
    expect(results, [null]);

    // The engine stopping later (with its cancelled error) is silent.
    fake.gate.complete();
    await tester.pump();
    // Late progress after the dialog closed must not throw either.
    fake.onProgress!(const PdfImportProgress(PdfImportPhase.repairing));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(results, [null]);
    await _drainToast(tester);
  });

  testWidgets('a non-PDF stays indeterminate and returns the parsed import', (
    tester,
  ) async {
    final fake = _FakeIngestion();
    final results = await _pumpIngest(tester, fake);

    expect(find.text('Reading & repairing…'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);

    fake.gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Reading & repairing…'), findsNothing);
    expect(results.single?.result.title, 'Book');
    expect(fake.calls, 1);
  });

  testWidgets('a coded failure is shown in the reader\'s language', (
    tester,
  ) async {
    final fake = _FakeIngestion(
      error: const ExtractionException(ImportIssueCode.kindleDrm),
    );
    final results = await _pumpIngest(tester, fake, locale: const Locale('tr'));

    fake.gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Bu Kindle kitabı DRM korumalı olduğu için içe aktarılamıyor.'),
      findsOneWidget,
    );
    expect(results, [null]);
    await _drainToast(tester);
  });

  testWidgets('the receipt shows quality rows, chapters, warnings and the '
      'degraded banner', (tester) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const quality = ImportQuality(
      wordsRecovered: 9,
      pagesRecognized: 12,
      dropCapsRepaired: 3,
      headingsInferred: 7,
      garbledCharsRemoved: 41,
      unreadablePages: 2,
      hyphensRepaired: 5,
      warnings: [
        ImportIssue(ImportIssueCode.pdfOcrPages, count: 12),
        ImportIssue(ImportIssueCode.notesMoved),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: Scaffold(
          body: ImportReceiptSheet(
            pending: PendingImport(
              fileName: 'scan.pdf',
              bytes: Uint8List(0),
              result: _result(quality: quality, chapterCount: 6),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    void row(String label, String value) {
      final r = find.ancestor(
        of: find.text(label),
        matching: find.byType(Row),
      );
      expect(r, findsWidgets, reason: label);
      expect(
        find.descendant(of: r.first, matching: find.text(value)),
        findsOneWidget,
        reason: label,
      );
    }

    row('Pages read with text recognition', '12');
    row('Drop caps repaired', '3');
    row('Headings found', '7');
    row('Garbled characters removed', '41');
    row('Unreadable pages', '2');

    // Chapter count joins the headline stats.
    expect(find.text('CHAPTERS'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);

    // Degraded: a friendly banner up top.
    expect(
      find.text('Some pages didn’t come through cleanly'),
      findsOneWidget,
    );
    expect(find.textContaining('2 pages may be garbled'), findsOneWidget);

    // Warnings, localized from their codes.
    expect(find.text('WORTH KNOWING'), findsOneWidget);
    expect(
      find.textContaining('12 pages were read with text recognition'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Footnotes, margin notes and captions'),
      findsOneWidget,
    );
    // Repair summary is localized too.
    expect(find.textContaining('5 broken words rejoined'), findsOneWidget);
  });

  testWidgets('a clean import shows no banner and no zero rows', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: Scaffold(
          body: ImportReceiptSheet(
            pending: PendingImport(
              fileName: 'book.epub',
              bytes: Uint8List(0),
              result: _result(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Some pages didn’t come through cleanly'), findsNothing);
    expect(find.text('Drop caps repaired'), findsNothing);
    expect(find.text('Pages read with text recognition'), findsNothing);
    expect(find.text('WORTH KNOWING'), findsNothing);
  });
}
