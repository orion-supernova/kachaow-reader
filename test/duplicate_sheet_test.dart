import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/library/duplicate_sheet.dart';
import 'package:kachaow_reader/features/library/import_flow.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_import.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/import_quality.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';

Book _book({
  String id = 'b1',
  String title = 'The Left Hand of Darkness',
  int current = 420,
  DateTime? lastOpened,
}) => Book(
  id: id,
  title: title,
  author: 'Ursula K. Le Guin',
  format: 'epub',
  coverSeed: 7,
  tokenCount: 1001,
  sentenceCount: 10,
  paragraphCount: 5,
  currentToken: current,
  importedAt: DateTime(2026, 5, 1),
  lastOpenedAt: lastOpened ?? DateTime(2026, 7, 12),
  qualityJson: '{}',
);

Widget _app(Widget home, {List overrides = const []}) => ProviderScope(
  overrides: [...overrides],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('en'),
    theme: buildThemeData(KaTheme.atelier),
    home: Scaffold(body: home),
  ),
);

/// A button that opens the sheet and records what it returned.
Future<List<DuplicateAction>> _pumpSheet(
  WidgetTester tester,
  DuplicateMatch match,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final results = <DuplicateAction>[];
  await tester.pumpWidget(
    _app(
      Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async =>
                results.add(await showDuplicateSheet(context, match)),
            child: const Text('go'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('go'));
  await tester.pumpAndSettle();
  return results;
}

/// An ingestion service that returns a fixed small book at once and
/// counts its calls.
class _CountingIngestion extends IngestionService {
  var calls = 0;

  @override
  Future<IngestionResult> ingest({
    required String fileName,
    required Uint8List bytes,
    void Function(PdfImportProgress progress)? onPdfProgress,
    bool Function()? isCancelled,
  }) async {
    calls++;
    return IngestionResult(
      tokens: Tokenizer(
        FrequencySet.empty(),
      ).tokenize([RawBlock('A short book with a few words in it.')]),
      quality: const ImportQuality(wordsRecovered: 9),
      title: 'The Book',
      author: 'Someone',
    );
  }
}

class _MemoryCache extends TokenCacheStore {
  final stored = <String, List<Token>>{};

  @override
  Future<void> write(String bookId, List<Token> tokens) async =>
      stored[bookId] = tokens;

  @override
  Future<List<Token>> read(String bookId) async => stored[bookId]!;

  @override
  Future<void> promote(String fromId, String toId) async =>
      stored[toId] = stored.remove(fromId)!;

  @override
  Future<void> delete(String bookId) async => stored.remove(bookId);
}

void main() {
  group('DuplicateSheet', () {
    testWidgets('exact match: wording, the existing book and every action', (
      tester,
    ) async {
      final match = DuplicateMatch(_book(), DuplicateKind.exact);
      final results = await _pumpSheet(tester, match);

      expect(find.text('Already in your library'), findsOneWidget);
      expect(
        find.text('This is the exact same file you imported before.'),
        findsOneWidget,
      );
      expect(find.text('The Left Hand of Darkness'), findsOneWidget);
      expect(find.text('Ursula K. Le Guin'), findsOneWidget);
      expect(find.text('42% read'), findsOneWidget);
      expect(find.text('Last opened 12 Jul 2026'), findsOneWidget);
      expect(find.textContaining('Import the file again'), findsOneWidget);

      for (final (key, action) in [
        ('dup-open', DuplicateAction.openExisting),
        ('dup-replace', DuplicateAction.replace),
        ('dup-keep-both', DuplicateAction.keepBoth),
        ('dup-cancel', DuplicateAction.cancel),
      ]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await tester.pumpAndSettle();
        expect(results.last, action, reason: key);
        expect(find.byType(DuplicateSheet), findsNothing);
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
      }
      expect(results, hasLength(4));

      // Dismissing by tapping the dim counts as cancel.
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(results.last, DuplicateAction.cancel);
    });

    testWidgets('similar match is worded as a likely duplicate', (
      tester,
    ) async {
      final match = DuplicateMatch(
        _book(
          current: 0,
          lastOpened: null,
        ).copyWith(lastOpenedAt: const Value(null)),
        DuplicateKind.similar,
      );
      await _pumpSheet(tester, match);
      expect(find.text('Looks like a book you have'), findsOneWidget);
      expect(find.textContaining('same title and length'), findsOneWidget);
      expect(find.textContaining('Use the new file instead'), findsOneWidget);
      expect(find.text('Not started'), findsOneWidget);
      expect(find.text('Added 1 May 2026'), findsOneWidget);
      expect(find.text('Already in your library'), findsNothing);
    });
  });

  testWidgets('BatchDuplicatesSheet summarises and pops the tapped index', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final skipped = [
      SkippedDuplicate(
        file: PickedFile(name: 'left-hand.epub', bytes: Uint8List(0)),
        match: DuplicateMatch(_book(), DuplicateKind.exact),
      ),
      SkippedDuplicate(
        file: PickedFile(name: 'dune.epub', bytes: Uint8List(0)),
        match: DuplicateMatch(
          _book(id: 'b2', title: 'Dune'),
          DuplicateKind.similar,
        ),
      ),
    ];
    final results = <int?>[];
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => results.add(
              await showKaSheet<int>(
                context,
                builder: (_) =>
                    BatchDuplicatesSheet(skipped: skipped, added: 3, failed: 1),
              ),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    expect(find.text('2 books are already in your library'), findsOneWidget);
    expect(find.textContaining('3 new books were added.'), findsOneWidget);
    expect(find.textContaining("1 file couldn't be read."), findsOneWidget);
    expect(find.text('left-hand.epub · Same file'), findsOneWidget);
    expect(find.text('dune.epub · Looks like the same book'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('dup-skipped-1')));
    await tester.pumpAndSettle();
    expect(results, [1]);

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(results, [1, null]);
  });

  group('import flow', () {
    late AppDatabase db;
    late _CountingIngestion ingestion;
    late _MemoryCache cache;
    final bytes = Uint8List.fromList(utf8.encode('the very same file'));

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      ingestion = _CountingIngestion();
      cache = _MemoryCache();
      await db
          .into(db.books)
          .insert(
            BooksCompanion.insert(
              id: 'existing',
              title: 'The Book',
              format: 'txt',
              tokenCount: 9,
              sentenceCount: 1,
              paragraphCount: 1,
              importedAt: DateTime(2026, 5, 1),
              contentHash: Value(ImportService.sha256Hex(bytes)),
            ),
          );
    });

    tearDown(() => db.close());

    Future<List<String?>> pumpFlow(WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final results = <String?>[];
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => Center(
              child: TextButton(
                onPressed: () async => results.add(
                  await importPickedFile(
                    context,
                    ref,
                    PickedFile(name: 'copy of book.txt', bytes: bytes),
                    openExistingInReader: false,
                  ),
                ),
                child: const Text('go'),
              ),
            ),
          ),
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            tokenCacheStoreProvider.overrideWithValue(cache),
            ingestionServiceProvider.overrideWithValue(ingestion),
          ],
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return results;
    }

    testWidgets('an exact duplicate is caught before parsing', (tester) async {
      final results = await pumpFlow(tester);
      expect(find.text('Already in your library'), findsOneWidget);
      expect(ingestion.calls, 0);

      await tester.tap(find.byKey(const ValueKey('dup-open')));
      await tester.pumpAndSettle();
      expect(results, ['existing']);
      expect(ingestion.calls, 0);
    });

    testWidgets('cancel imports nothing', (tester) async {
      final results = await pumpFlow(tester);
      await tester.tap(find.byKey(const ValueKey('dup-cancel')));
      await tester.pumpAndSettle();
      expect(results, [null]);
      expect(ingestion.calls, 0);
      expect(await db.select(db.books).get(), hasLength(1));
    });

    testWidgets('keep both parses, offers "Title (2)" and adds a copy', (
      tester,
    ) async {
      final results = await pumpFlow(tester);
      await tester.tap(find.byKey(const ValueKey('dup-keep-both')));
      await tester.pumpAndSettle();
      expect(ingestion.calls, 1);
      // The preview sheet, pre-filled with the copy's name.
      expect(find.text('The Book (2)'), findsOneWidget);
      await tester.tap(find.text('Add to library'));
      await tester.pumpAndSettle();

      final books = await db.select(db.books).get();
      expect(
        books.map((b) => b.title),
        unorderedEquals(['The Book', 'The Book (2)']),
      );
      final copy = books.firstWhere((b) => b.id != 'existing');
      expect(results, [copy.id]);
      expect(copy.contentHash, ImportService.sha256Hex(bytes));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('replace keeps the book and its place', (tester) async {
      await (db.update(db.books)..where((b) => b.id.equals('existing'))).write(
        const BooksCompanion(currentToken: Value(4)),
      );
      cache.stored['existing'] = Tokenizer(
        FrequencySet.empty(),
      ).tokenize([RawBlock('A short book with a few words in it.')]);

      final results = await pumpFlow(tester);
      await tester.tap(find.byKey(const ValueKey('dup-replace')));
      // Positions are planned on a real background isolate: give it real
      // time, pumping frames until the flow finishes.
      for (var i = 0; i < 50 && results.isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(milliseconds: 300));
      expect(ingestion.calls, 1);
      expect(results, ['existing']);
      final book = (await db.select(db.books).get()).single;
      expect(book.id, 'existing');
      expect(book.currentToken, 4);
      expect(cache.stored.keys, ['existing']);
      expect(
        find.text('“The Book” replaced — your place and notes were kept'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 6));
    });
  });
}
