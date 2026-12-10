// Design-review harness for the Library area: renders the library (phone
// and desktop), the empty library, a filtered collection, book detail, the
// generated covers and every import-flow state to PNGs with the real fonts.
//
//   flutter test tool/screenshots/library_shots_test.dart
//
// Output lands in build/shots/ as lib_<theme>_<surface>.png.
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/book_detail_screen.dart';
import 'package:kachaow_reader/features/library/collection_picker.dart';
import 'package:kachaow_reader/features/library/cover_art.dart';
import 'package:kachaow_reader/features/library/cover_generator.dart';
import 'package:kachaow_reader/features/library/import_flow.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/import_issue.dart';
import 'package:kachaow_reader/models/import_quality.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prose =
    'It was a bright cold day in April, and the clocks were striking '
    'thirteen. The hallway smelt of boiled cabbage and old rag mats.';

Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest) {
    final loader = FontLoader(entry['family'] as String);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(rootBundle.load(f['asset'] as String));
    }
    await loader.load();
  }
  final flutterRoot =
      Platform.environment['FLUTTER_ROOT'] ?? '/opt/homebrew/share/flutter';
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
    final out = File('build/shots/lib_$name.png')..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

const _books = [
  ('The Left Hand of Darkness', 'Ursula K. Le Guin', 'epub', 0.42),
  ('Meditations', 'Marcus Aurelius', 'pdf', 0.08),
  ('A Wizard of Earthsea', 'Ursula K. Le Guin', 'epub', 1.0),
  ('Thinking, Fast and Slow', 'Daniel Kahneman', 'epub', 0.0),
  ('Notes on Design', '', 'md', 0.63),
  ('The Name of the Rose', 'Umberto Eco', 'mobi', 0.0),
  ('Dungeon Crawler Carl: A LitRPG/Gamelit Adventure', 'Matt Dinniman', 'epub', 0.0),
  ('Middlemarch', 'George Eliot', 'epub', 0.21),
  ('Invisible Cities', 'Italo Calvino', 'pdf', 0.0),
  ('The Overstory', 'Richard Powers', 'epub', 0.0),
];

Future<(ProviderContainer, AppDatabase)> _boot(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  required Widget Function() home,
  bool empty = false,
  bool collections = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // flutter_test paints BoxShadows unblurred by default; review the real
  // soft shadows instead.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(themeId: theme));
  final repo = container.read(libraryRepositoryProvider);
  if (!empty) {
    for (final (i, (t, a, f, p)) in _books.indexed) {
      const n = 60000;
      await repo.insertBook(
        BooksCompanion.insert(
          id: 'b$i',
          title: t,
          author: Value(a),
          format: f,
          tokenCount: n,
          sentenceCount: 4000,
          paragraphCount: 900,
          importedAt: DateTime(2026, 1, i + 1),
          currentToken: Value((n * p).round().clamp(0, n - 1)),
          lastOpenedAt: p > 0
              ? Value(DateTime(2026, 3, 2 + i))
              : const Value(null),
          publisher: i == 0 ? const Value('Ace Books') : const Value.absent(),
          language: const Value('en'),
          description: i == 0
              ? const Value(
                  'A lone human ambassador is sent to Winter, an alien world '
                  'without prejudice, where the inhabitants can change their '
                  'gender whenever they choose.',
                )
              : const Value.absent(),
        ),
      );
    }
    if (collections) {
      final c1 = await repo.createCollection('Classics');
      await repo.createCollection('Sci-fi');
      await repo.createCollection('To read');
      await repo.addToCollection(c1, 'b1');
      await repo.addToCollection(c1, 'b0');
    }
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

class _Anchor extends StatelessWidget {
  const _Anchor();
  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: SizedBox.expand());
}

PendingImport _pending({bool degraded = false}) {
  final tokens = Tokenizer(FrequencySet.empty()).tokenize([
    RawBlock(_prose),
    RawBlock(_prose),
  ]);
  return PendingImport(
    fileName: 'scan.pdf',
    bytes: Uint8List(0),
    result: IngestionResult(
      tokens: tokens,
      quality: ImportQuality(
        wordsRecovered: 81234,
        pagesRecognized: degraded ? 12 : 0,
        headingsInferred: 7,
        dropCapsRepaired: 3,
        unreadablePages: degraded ? 2 : 0,
        hyphensRepaired: 5,
        warnings: degraded
            ? const [
                ImportIssue(ImportIssueCode.pdfOcrPages, count: 12),
                ImportIssue(ImportIssueCode.notesMoved),
              ]
            : const [],
      ),
      title: 'The Left Hand of Darkness',
      author: 'Ursula K. Le Guin',
      pageCount: 304,
      chapterCount: 20,
    ),
  );
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      testWidgets('covers', (tester) async {
        await _boot(
          tester,
          size: const Size(820, 1100),
          theme: theme,
          empty: true,
          home: () => Builder(
            builder: (context) => Scaffold(
              backgroundColor: KaTheme.of(context).canvas,
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 22,
                  runSpacing: 26,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    for (final (title, author, _, _) in _books)
                      SizedBox(
                        width: 120,
                        height: 180,
                        child: BookCoverFrame(
                          child: GeneratedCover(title: title, author: author),
                        ),
                      ),
                    for (final w in [28.0, 44.0, 64.0, 96.0])
                      SizedBox(
                        width: w,
                        height: w * 1.5,
                        child: BookCoverFrame(
                          child: GeneratedCover(
                            title: _books[6].$1,
                            author: _books[6].$2,
                          ),
                        ),
                      ),
                    for (final title in const [
                      'Anna Karenina',
                      'War and Peace',
                      'Pride and Prejudice',
                      'Ulysses',
                      'Supercalifragilisticexpialidocious Nights',
                      'Beloved',
                    ])
                      SizedBox(
                        width: 120,
                        height: 180,
                        child: BookCoverFrame(
                          child: GeneratedCover(title: title, author: 'An Author'),
                        ),
                      ),
                    SizedBox(
                      width: 240,
                      height: 360,
                      child: BookCoverFrame(
                        radius: 10,
                        elevation: 1.6,
                        child: GeneratedCover(
                          title: _books[0].$1,
                          author: _books[0].$2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _snap(tester, '${t}_00_covers');
      });

      testWidgets('phone library', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          home: () => const HomeShell(),
        );
        await _snap(tester, '${t}_01_library_phone');
        await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -520));
        await _settle(tester, 6);
        await _snap(tester, '${t}_02_library_phone_scrolled');
      });

      testWidgets('phone collections + sort menu', (tester) async {
        final (c, _) = await _boot(
          tester,
          size: _phone,
          theme: theme,
          collections: true,
          home: () => const HomeShell(),
        );
        await tester.tap(find.text('Classics'));
        await _settle(tester, 6);
        await _snap(tester, '${t}_03_library_collection');
        await tester.tap(find.byTooltip('Sort library'));
        await _settle(tester, 6);
        await _snap(tester, '${t}_04_sort_menu');
        c.toString();
      });

      testWidgets('phone empty', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          empty: true,
          home: () => const HomeShell(),
        );
        await _snap(tester, '${t}_05_empty_phone');
      });

      testWidgets('desktop library', (tester) async {
        await _boot(
          tester,
          size: _desktop,
          theme: theme,
          collections: true,
          home: () => const HomeShell(),
        );
        await _snap(tester, '${t}_06_library_desktop');
      });

      testWidgets('desktop empty', (tester) async {
        await _boot(
          tester,
          size: _desktop,
          theme: theme,
          empty: true,
          home: () => const HomeShell(),
        );
        await _snap(tester, '${t}_07_empty_desktop');
      });

      testWidgets('detail', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          collections: true,
          home: () => const BookDetailScreen(bookId: 'b0'),
        );
        await _snap(tester, '${t}_08_detail');
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
        await _settle(tester, 6);
        await _snap(tester, '${t}_09_detail_scrolled');
      });

      testWidgets('detail unstarted desktop', (tester) async {
        await _boot(
          tester,
          size: _desktop,
          theme: theme,
          home: () => const BookDetailScreen(bookId: 'b3'),
        );
        await _snap(tester, '${t}_10_detail_desktop');
      });

      testWidgets('collection picker', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          collections: true,
          home: () => const _Anchor(),
        );
        showCollectionPicker(
          tester.element(find.byType(_Anchor)),
          bookId: 'b0',
        );
        await _settle(tester, 8);
        await _snap(tester, '${t}_11_collection_picker');
      });

      testWidgets('import progress', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          home: () => const HomeShell(),
        );
        final ctx = tester.element(find.byType(HomeShell));
        showImportDialog<void>(
          ctx,
          builder: (_) => ImportProgressCard(
            label: 'Recognizing text (page 3 of 5)…',
            fraction: 0.4,
            cancelLabel: 'Cancel',
            onCancel: () {},
          ),
        );
        await _settle(tester, 6);
        await _snap(tester, '${t}_12_import_progress');
      });

      for (final degraded in [false, true]) {
        testWidgets('import receipt degraded=$degraded', (tester) async {
          await _boot(
            tester,
            size: _phone,
            theme: theme,
            empty: true,
            home: () => const _Anchor(),
          );
          showKaSheet<String>(
            tester.element(find.byType(_Anchor)),
            builder: (_) => ImportReceiptSheet(pending: _pending(degraded: degraded)),
          );
          await _settle(tester, 8);
          await _snap(
            tester,
            '${t}_13_import_receipt${degraded ? '_degraded' : ''}',
          );
        });
      }

      testWidgets('cover art hero sizes', (tester) async {
        final (c, _) = await _boot(
          tester,
          size: const Size(600, 400),
          theme: theme,
          home: () => const _Anchor(),
        );
        final book = (await c.read(libraryRepositoryProvider).getBook('b4'))!;
        await tester.pumpWidget(
          RepaintBoundary(
            key: _shotKey,
            child: MaterialApp(
              theme: buildThemeData(KaTheme.forId(theme)),
              home: Builder(
                builder: (context) => Scaffold(
                  backgroundColor: KaTheme.of(context).canvas,
                  body: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final w in [36.0, 72.0, 140.0])
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: SizedBox(
                              width: w,
                              height: w * 1.5,
                              child: BookCoverArt(book: book),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await _settle(tester, 2);
        await _snap(tester, '${t}_14_cover_sizes');
      });
    });
  }
}
