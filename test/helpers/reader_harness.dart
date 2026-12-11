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
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/book_figure.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An iPhone-sized reader with its real safe areas (Dynamic Island and
/// home indicator), for the layout tests.
const Size kPhone = Size(390, 844);
const EdgeInsets kPhoneInsets = EdgeInsets.only(top: 59, bottom: 34);

class MemoryTokenCache extends TokenCacheStore {
  MemoryTokenCache(this.tokens, {this.figures = const []});
  final List<Token> tokens;

  /// Figures the book "has" (their pictures are never read: the pack path
  /// doesn't exist, so they paint as placeholders).
  final List<BookFigure> figures;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<StoredFigures> readFigures(String bookId) async => figures.isEmpty
      ? StoredFigures.none
      : StoredFigures('/nonexistent/$bookId.figs', figures);
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

/// A book of [chapters] chapters, each a heading and [paragraphs] long
/// paragraphs of [words] words — every sentence 25 words, several lines.
List<Token> harnessTokens({
  int chapters = 3,
  int paragraphs = 8,
  int words = 60,
}) => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= chapters; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < paragraphs; p++)
      RawBlock(
        [
          for (var w = 0; w < words; w++)
            // A full stop only every 25 words: long sentences (each
            // opening on a capital, so it reads as a new sentence).
            w % 25 == 24
                ? '${_word(c, p, w)}.'
                : w % 25 == 0
                ? _word(c, p, w).toUpperCase()
                : _word(c, p, w),
        ].join(' '),
      ),
  ],
]);

/// A short word (2–5 letters) that varies along the line, so lines wrap
/// several words at a time even in the test font, where every letter is a
/// full em wide.
String _word(int c, int p, int w) =>
    String.fromCharCode(97 + (c * 7 + p * 3 + w) % 26) * (2 + (w + p) % 4);

/// Pumps the reader at [size] with [insets] as the device's safe areas and
/// [tweak] applied to the settings; opens the book at [startToken].
Future<ProviderContainer> pumpHarnessReader(
  WidgetTester tester, {
  required AppSettings Function(AppSettings) tweak,
  List<Token>? tokens,
  List<BookFigure> figures = const [],
  Size size = kPhone,
  EdgeInsets insets = kPhoneInsets,
  int startToken = 0,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.padding = FakeViewPadding(
    top: insets.top * 3,
    bottom: insets.bottom * 3,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: insets.top * 3,
    bottom: insets.bottom * 3,
  );
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final book = tokens ?? harnessTokens();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(
        MemoryTokenCache(book, figures: figures),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.read(settingsProvider.notifier).update(tweak);
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Harness Book',
          format: 'txt',
          tokenCount: book.length,
          sentenceCount: 1,
          paragraphCount: 27,
          importedAt: DateTime(2026),
        ),
      );
  if (startToken > 0) {
    await container
        .read(libraryRepositoryProvider)
        .savePosition('b1', startToken);
  }
  final row = (await container.read(libraryRepositoryProvider).getBook('b1'))!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: ReaderScreen(book: row),
      ),
    ),
  );
  // Unmount before the in-memory database closes (teardowns run last-in
  // first-out): the reader saves its position on dispose.
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return container;
}

/// A dozen 60ms frames: enough for crossfades and reveals to land.
Future<void> settleFrames(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}
