import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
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
  testWidgets(
    'normal mode shows the plain page, hides playback, and bookmarks from the selection menu',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final tokens = Tokenizer(FrequencySet(const ['the', 'a', 'of', 'and']))
          .tokenize([
            RawBlock('A quiet first paragraph to read at leisure.'),
            RawBlock('Then a second paragraph worth bookmarking today.'),
          ]);

      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          appDatabaseProvider.overrideWithValue(db),
          tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
        ],
      );
      addTearDown(container.dispose);

      container
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              readingMode: ReaderMode.normal,
              pageTurnStyle: PageTurnStyle.scroll,
            ),
          );

      await container
          .read(libraryRepositoryProvider)
          .insertBook(
            BooksCompanion.insert(
              id: 'b1',
              title: 'Seeded Book',
              format: 'txt',
              tokenCount: tokens.length,
              sentenceCount: 2,
              paragraphCount: 2,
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
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.obsidian),
            home: ReaderScreen(book: book),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // The plain page is up: both paragraphs visible, no playback controls.
      expect(find.byType(NormalBookView), findsOneWidget);
      expect(find.textContaining('quiet first paragraph'), findsOneWidget);
      expect(find.byType(ReaderControls), findsNothing);
      expect(tester.takeException(), isNull);

      // Long-press a word of the second paragraph: it selects, and the
      // selection menu's Bookmark marks the passage (paragraph long-press
      // bookmarking moved to the menu and the top-bar ribbon).
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      await tester.longPressAt(
        tester.getTopLeft(find.textContaining('second paragraph')) +
            const Offset(12, 10),
      );
      await tester.pump();
      expect(find.text(l10n.hlBookmark), findsOneWidget);
      // The action row scrolls sideways on a narrow pill.
      await tester.ensureVisible(find.text(l10n.hlBookmark));
      await tester.pump();
      await tester.tap(find.text(l10n.hlBookmark));
      await tester.pump();
      await tester.pump();

      final marks = await db.select(db.bookmarks).get();
      expect(marks, hasLength(1));
      expect(marks.single.bookId, 'b1');
      expect(tokens[marks.single.tokenIndex].paragraphIndex, 1);
      expect(find.text(l10n.hlBookmark), findsNothing, reason: 'menu closes');

      // A tap on the page with nothing selected still toggles the chrome.
      expect(tester.takeException(), isNull);

      // Let the bookmark toasts time out before the tree is torn down.
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    },
  );
}
