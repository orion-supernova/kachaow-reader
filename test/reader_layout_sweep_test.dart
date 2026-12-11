// Layout sweep: every reading surface, its chrome and its sheets on the
// smallest supported phone, in landscape, on an iPad and at large text
// sizes — nothing may overflow.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTokenCache extends TokenCacheStore {
  _MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 3; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 8; p++)
      RawBlock('${[for (var w = 0; w < 40; w++) 'word$c$p$w'].join(' ')}.'),
  ],
]);

const _phone = Size(375, 667);

/// Pushes the reader over a library stand-in (so a system back has
/// somewhere to go) on a phone-sized window, with [tweak] applied.
Future<ProviderContainer> _pumpReader(
  WidgetTester tester,
  AppSettings Function(AppSettings) tweak, {
  Size size = _phone,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final tokens = _tokens();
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
      .update((s) => tweak(s.copyWith(fullscreenHintSeen: true)));
  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Escape Book',
          format: 'txt',
          tokenCount: tokens.length,
          sentenceCount: 24,
          paragraphCount: 27,
          importedAt: DateTime(2026),
        ),
      );
  final book = (await container.read(libraryRepositoryProvider).getBook('b1'))!;
  final nav = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: nav,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: const Scaffold(body: Text('Library')),
      ),
    ),
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  nav.currentState!.push(
    MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await _settle(tester);
  return container;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  final surfaces = <String, AppSettings Function(AppSettings)>{
    'Read pages': (s) => s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.slide,
      lineGuideEnabled: true,
    ),
    'Read scroll': (s) => s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.scroll,
    ),
    'Guided': (s) => s.copyWith(
      readingMode: ReaderMode.kaChaow,
      kaChaowStyle: KaChaowStyle.book,
    ),
    'Ka-Chaow word': (s) => s.copyWith(
      readingMode: ReaderMode.kaChaow,
      kaChaowStyle: KaChaowStyle.word,
    ),
    'Ka-Chaow sentence': (s) => s.copyWith(
      readingMode: ReaderMode.kaChaow,
      kaChaowStyle: KaChaowStyle.sentence,
      readingFontSize: 72,
    ),
    'Listen': (s) => s.copyWith(readingMode: ReaderMode.audio),
  };
  const windows = <String, Size>{
    'iPhone SE': Size(375, 667),
    'iPhone SE landscape': Size(667, 375),
    'iPad': Size(820, 1180),
  };

  for (final MapEntry(key: surface, value: tweak) in surfaces.entries) {
    for (final MapEntry(key: window, value: size) in windows.entries) {
      for (final scale in [1.0, 1.6]) {
        testWidgets('$surface, $window, text ×$scale: chrome and sheets fit', (
          tester,
        ) async {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final problems = <String>[];
          final previous = FlutterError.onError;
          var step = 'reader';
          FlutterError.onError = (d) {
            final where = d
                .toString()
                .split('\n')
                .where((l) => l.contains('lib/'))
                .take(2)
                .join(' | ');
            problems.add('[$step] ${d.exceptionAsString().trim()} @ $where');
          };
          addTearDown(() => FlutterError.onError = previous);

          await _pumpReader(tester, tweak, size: size);
          for (final sheet in [
            l10n.readerMenu,
            l10n.readerAppearance,
            l10n.readerContents,
          ]) {
            final button = find.byTooltip(sheet);
            if (button.evaluate().isEmpty) continue;
            step = sheet;
            await tester.tap(button.first, warnIfMissed: false);
            await _settle(tester);
            await tester.pump(const Duration(milliseconds: 400));
            await tester.binding.handlePopRoute();
            await _settle(tester);
            await tester.pump(const Duration(milliseconds: 400));
          }
          FlutterError.onError = previous;
          expect(problems, isEmpty, reason: problems.join('\n---\n'));
        });
      }
    }
  }
}
