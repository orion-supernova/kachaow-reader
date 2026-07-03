import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// In-memory token cache so the reader's FutureBuilder resolves without
/// touching the disk (real File I/O deadlocks under the widget-test clock).
class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

void main() {
  testWidgets('a seeded book loads and the reader advances words on play', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final tokens = Tokenizer(FrequencySet(const ['the', 'a', 'of', 'and']))
        .tokenize([
          RawBlock(
            '${List.generate(80, (i) => 'alpha').join(' ')}. '
            'A second sentence follows here with more words to read.',
          ),
        ]);

    final container = ProviderContainer(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(db),
        tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(libraryRepositoryProvider)
        .insertBook(
          BooksCompanion.insert(
            id: 'b1',
            title: 'Seeded Book',
            format: 'txt',
            tokenCount: tokens.length,
            sentenceCount: 2,
            paragraphCount: 1,
            importedAt: DateTime(2026),
          ),
        );
    final book = (await container
        .read(libraryRepositoryProvider)
        .getBook('b1'))!;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildThemeData(KaTheme.obsidian),
          home: ReaderScreen(book: book),
        ),
      ),
    );
    await tester.pump(); // resolve the (synchronous) token future
    await tester.pump();

    // The full path worked: DB row → tokens → reader chrome, paused at 0%.
    expect(find.text('Seeded Book'), findsOneWidget);
    expect(find.text('0%'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Tap the surface to start playback; advance the fake clock.
    await tester.tap(find.byType(ReaderScreen));
    await tester.pump();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }

    // Progress moved off zero — words are advancing on screen.
    expect(find.text('0%'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
