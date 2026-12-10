// ignore_for_file: invalid_use_of_visible_for_testing_member
// Design-review harness: renders the app's main surfaces to PNGs with the
// real bundled fonts, so the UI can be audited without a device.
//
//   flutter test tool/screenshots/shots_test.dart
//
// Output lands in build/shots/ (one PNG per surface × theme).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/home_tab.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/library/book_detail_screen.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/home_shell.dart';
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

const _prose =
    'It was a bright cold day in April, and the clocks were striking '
    'thirteen. The hallway smelt of boiled cabbage and old rag mats. At one '
    'end of it a coloured poster, too large for indoor display, had been '
    'tacked to the wall. It depicted simply an enormous face, more than a '
    'metre wide: the face of a man of about forty-five, with a heavy black '
    'moustache and ruggedly handsome features.';

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 4; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading),
    for (var p = 0; p < 10; p++) RawBlock(_prose),
  ],
]);

Future<void> _loadFonts() async {
  final manifest = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  ) as List<dynamic>;
  for (final entry in manifest) {
    final family = entry['family'] as String;
    final loader = FontLoader(family);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
  // Material icons (the SDK's font).
  final flutterRoot = Platform.environment['FLUTTER_ROOT'] ??
      '/opt/homebrew/share/flutter';
  final mi = File(
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
  if (mi.existsSync()) {
    final l = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(mi.readAsBytesSync())));
    await l.load();
  }
}

final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('build/shots/$name.png')..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<(ProviderContainer, AppDatabase)> _boot(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  required Widget Function() home,
  AppSettings Function(AppSettings)? tweak,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final tokens = _tokens();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(_MemoryTokenCache(tokens)),
    ],
  );
  container.read(settingsProvider.notifier).update((s) {
    final b = s.copyWith(themeId: theme);
    return tweak == null ? b : tweak(b);
  });
  final repo = container.read(libraryRepositoryProvider);
  const titles = [
    ('The Left Hand of Darkness', 'Ursula K. Le Guin', 'epub', 0.42),
    ('Meditations', 'Marcus Aurelius', 'pdf', 0.08),
    ('A Wizard of Earthsea', 'Ursula K. Le Guin', 'epub', 1.0),
    ('Thinking, Fast and Slow', 'Daniel Kahneman', 'epub', 0.0),
    ('Notes on Design', null, 'md', 0.63),
    ('The Name of the Rose', 'Umberto Eco', 'mobi', 0.0),
  ];
  for (final (i, (t, a, f, p)) in titles.indexed) {
    await repo.insertBook(
      BooksCompanion.insert(
        id: 'b$i',
        title: t,
        author: a == null ? const Value.absent() : Value(a),
        format: f,
        tokenCount: tokens.length,
        sentenceCount: 40,
        paragraphCount: 44,
        importedAt: DateTime(2026, 1, i + 1),
        currentToken: Value((tokens.length * p).round()),
        lastOpenedAt: p > 0 ? Value(DateTime(2026, 3, 2 + i)) : const Value(null),
      ),
    );
  }
  final ka = KaTheme.forId(theme);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(ka),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(container.read(settingsProvider).iconStyle),
            child: child!,
          ),
          home: home(),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await _settle(tester);
  return (container, db);
}

const _phone = Size(390, 844);
const _desktop = Size(1280, 800);

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      testWidgets('library', (tester) async {
        final (c, _) = await _boot(tester,
            size: _phone, theme: theme, home: () => const HomeShell());
        await _snap(tester, '${t}_01_library');
        c.read(homeTabProvider.notifier).select(HomeTab.stats);
        await _settle(tester);
        await _snap(tester, '${t}_02_stats');
        c.read(homeTabProvider.notifier).select(HomeTab.settings);
        await _settle(tester);
        await _snap(tester, '${t}_03_settings');
      });

      testWidgets('desktop', (tester) async {
        await _boot(tester,
            size: _desktop, theme: theme, home: () => const HomeShell());
        await _snap(tester, '${t}_04_desktop_library');
      });

      testWidgets('detail', (tester) async {
        await _boot(tester,
            size: _phone,
            theme: theme,
            home: () => const BookDetailScreen(bookId: 'b0'));
        await _snap(tester, '${t}_05_detail');
      });

      for (final style in [PageTurnStyle.curl, PageTurnStyle.scroll]) {
        testWidgets('reader ${style.name}', (tester) async {
          final (c, _) = await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(
              readingMode: ReaderMode.normal,
              pageTurnStyle: style,
            ),
            home: () => const SizedBox(),
          );
          final book = (await c.read(libraryRepositoryProvider).getBook('b0'))!;
          final nav = tester.state<NavigatorState>(find.byType(Navigator));
          nav.pushReplacement(
            MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
          );
          await _settle(tester, 15);
          await _snap(tester, '${t}_06_reader_${style.name}');
          // Reveal the chrome with a centre tap.
          await tester.tapAt(const Offset(195, 420));
          await _settle(tester, 6);
          await _snap(tester, '${t}_07_reader_${style.name}_chrome');
        });
      }

      for (final mode in [ReaderMode.kaChaow, ReaderMode.audio]) {
        testWidgets('reader ${mode.name}', (tester) async {
          final (c, _) = await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(readingMode: mode),
            home: () => const SizedBox(),
          );
          final book = (await c.read(libraryRepositoryProvider).getBook('b0'))!;
          final nav = tester.state<NavigatorState>(find.byType(Navigator));
          nav.pushReplacement(
            MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
          );
          await _settle(tester, 15);
          await _snap(tester, '${t}_08_reader_${mode.name}');
        });
      }
    });
  }
}
