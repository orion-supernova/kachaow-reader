// Design-review harness for the reader's sheets and annotation UI: opens
// every sheet (menu, Themes & Settings, Contents / Bookmarks / Notes,
// Search, the note editor) and the selection menu over a live reader, in
// light (Atelier) and dark (Obsidian), on a phone and a desktop window.
//
//   flutter test tool/screenshots/sheets_shots_test.dart
//
// Output lands in build/shots/sheets_*.png.
// ignore_for_file: invalid_use_of_visible_for_testing_member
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
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/annotations/note_editor.dart';
import 'package:kachaow_reader/features/reader/annotations/selection_menu.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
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

const _chapterTitles = [
  'The Hallway',
  'Victory Mansions',
  'The Telescreen',
  'Down by the River',
  'An Enormous Face',
  'Thirteen Strokes',
];

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= _chapterTitles.length; c++) ...[
    RawBlock(_chapterTitles[c - 1], kind: BlockKind.heading, level: 1),
    for (var p = 0; p < 6; p++) RawBlock(_prose),
    if (c.isOdd) ...[
      RawBlock('A Smaller Room', kind: BlockKind.heading, level: 2),
      for (var p = 0; p < 4; p++) RawBlock(_prose),
    ],
  ],
]);

Future<void> _loadFonts() async {
  final manifest =
      json.decode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest) {
    final family = entry['family'] as String;
    final loader = FontLoader(family);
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
    final out = File('build/shots/sheets_$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _Rig {
  _Rig(this.container, this.tokens);
  final ProviderContainer container;
  final List<Token> tokens;
}

Future<_Rig> _boot(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  AppSettings Function(AppSettings)? tweak,
  Future<void> Function(ProviderContainer)? seed,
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
    final b = s.copyWith(
      themeId: theme,
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.curl,
    );
    return tweak == null ? b : tweak(b);
  });
  final repo = container.read(libraryRepositoryProvider);
  await repo.insertBook(
    BooksCompanion.insert(
      id: 'b0',
      title: 'Nineteen Eighty-Four',
      author: const Value('George Orwell'),
      format: 'epub',
      tokenCount: tokens.length,
      sentenceCount: 40,
      paragraphCount: 44,
      importedAt: DateTime(2026, 1, 1),
      currentToken: const Value(0),
      lastOpenedAt: Value(DateTime(2026, 3, 2)),
    ),
  );
  if (seed != null) await seed(container);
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
          home: const SizedBox(),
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
  final book = (await repo.getBook('b0'))!;
  final nav = tester.state<NavigatorState>(find.byType(Navigator));
  nav.pushReplacement(
    MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
  );
  await _settle(tester, 15);
  return _Rig(container, tokens);
}

BuildContext _ctx(WidgetTester tester) =>
    tester.element(find.byType(ReaderScreen));

Future<void> _seedNotes(ProviderContainer c) async {
  final repo = c.read(libraryRepositoryProvider);
  await repo.addBookmark(
    bookId: 'b0',
    tokenIndex: 40,
    preview:
        'The hallway smelt of boiled cabbage and old rag mats. At one end '
        'of it a coloured poster…',
  );
  await repo.addBookmark(
    bookId: 'b0',
    tokenIndex: 900,
    preview: 'It depicted simply an enormous face, more than a metre wide…',
  );
  await repo.addHighlight(
    bookId: 'b0',
    startToken: 3,
    endToken: 16,
    color: HighlightColor.yellow,
    note: 'Thirteen: the first wrong note of the book.',
  );
  await repo.addHighlight(
    bookId: 'b0',
    startToken: 30,
    endToken: 44,
    color: HighlightColor.blue,
  );
  await repo.addHighlight(
    bookId: 'b0',
    startToken: 700,
    endToken: 716,
    color: HighlightColor.pink,
    underline: true,
  );
}

const _phone = Size(390, 844);
const _desktop = Size(1280, 800);

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    for (final (device, size) in [('phone', _phone), ('desktop', _desktop)]) {
      final t = '${theme.name}_$device';
      group(t, () {
        testWidgets('menu', (tester) async {
          await _boot(tester, size: size, theme: theme);
          showReaderMenu(
            _ctx(tester),
            ReaderMenuActions(
              onContents: () {},
              onSearch: () {},
              onAppearance: () {},
              onToggleLineGuide: () {},
            ),
          );
          await _settle(tester);
          await _snap(tester, '${t}_01_menu');
        });

        testWidgets('appearance', (tester) async {
          await _boot(tester, size: size, theme: theme);
          showAppearanceSheet(_ctx(tester), readMode: true);
          await _settle(tester);
          await _snap(tester, '${t}_02_appearance');
        });

        testWidgets('appearance scroll + customize', (tester) async {
          await _boot(
            tester,
            size: size,
            theme: theme,
            tweak: (s) => s.copyWith(
              pageTurnStyle: PageTurnStyle.scroll,
              lineGuideEnabled: true,
            ),
          );
          showAppearanceSheet(_ctx(tester), readMode: true);
          await _settle(tester);
          await _snap(tester, '${t}_03_appearance_scroll');
          final customize = find.text('Customize');
          if (customize.evaluate().isNotEmpty) {
            await tester.tap(customize);
            await _settle(tester);
            await _snap(tester, '${t}_04_appearance_customize');
          }
        });

        for (final tab in ContentsTab.values) {
          testWidgets('contents ${tab.name}', (tester) async {
            final rig = await _boot(
              tester,
              size: size,
              theme: theme,
              seed: _seedNotes,
            );
            final paragraphs = ReaderContext.paragraphs(rig.tokens);
            final chapters = buildChapters(paragraphs);
            showContentsSheet(
              _ctx(tester),
              bookId: 'b0',
              title: 'Nineteen Eighty-Four',
              author: 'George Orwell',
              tokens: rig.tokens,
              chapters: chapters,
              currentToken: chapters[2].startToken + 20,
              pageForChapter: (c) => chapters[c].startToken ~/ 90,
              pageForToken: (tk) => tk ~/ 90,
              initialTab: tab,
              onJump: (_) {},
            );
            await _settle(tester, 20);
            await _snap(tester, '${t}_05_contents_${tab.name}');
          });
        }

        testWidgets('contents empty', (tester) async {
          final rig = await _boot(tester, size: size, theme: theme);
          final paragraphs = ReaderContext.paragraphs(rig.tokens);
          for (final tab in [ContentsTab.bookmarks, ContentsTab.notes]) {
            showContentsSheet(
              _ctx(tester),
              bookId: 'b0',
              title: 'Nineteen Eighty-Four',
              author: 'George Orwell',
              tokens: rig.tokens,
              chapters: buildChapters(paragraphs),
              currentToken: 0,
              initialTab: tab,
              onJump: (_) {},
            );
            await _settle(tester);
            await _snap(tester, '${t}_06_${tab.name}_empty');
            Navigator.of(_ctx(tester)).pop();
            await _settle(tester);
          }
        });

        testWidgets('search', (tester) async {
          final rig = await _boot(tester, size: size, theme: theme);
          final paragraphs = ReaderContext.paragraphs(rig.tokens);
          showSearchSheet(
            _ctx(tester),
            paragraphs: paragraphs,
            chapters: buildChapters(paragraphs),
            initialQuery: 'cabbage',
            onJump: (_, _) {},
          );
          await _settle(tester);
          await _snap(tester, '${t}_07_search');
        });

        testWidgets('note editor', (tester) async {
          await _boot(tester, size: size, theme: theme);
          showNoteEditor(
            _ctx(tester),
            quote:
                'It was a bright cold day in April, and the clocks were '
                'striking thirteen.',
            color: HighlightColor.yellow,
            initialNote: 'Thirteen: the first wrong note.',
          );
          await _settle(tester);
          await _snap(tester, '${t}_08_note_editor');
        });

        for (final editing in [false, true]) {
          testWidgets('selection menu editing=$editing', (tester) async {
            await _boot(tester, size: size, theme: theme);
            final overlay = tester.state<OverlayState>(
              find.byType(Overlay).first,
            );
            final h = Highlight(
              id: 1,
              bookId: 'b0',
              startToken: 1,
              endToken: 4,
              color: HighlightColor.green,
              underline: false,
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
            );
            final entry = OverlayEntry(
              builder: (_) => SelectionMenuOverlay(
                anchor: Rect.fromLTWH(size.width / 2 - 60, 300, 120, 24),
                child: SelectionMenu(
                  editing: editing ? h : null,
                  lastColor: HighlightColor.yellow,
                  onColor: (_) {},
                  onHighlight: () {},
                  onUnderline: () {},
                  onNote: () {},
                  onCopy: () {},
                  onLookUp: () {},
                  onTranslate: () {},
                  onShare: () {},
                  onSearch: () {},
                  onBookmark: () {},
                  onDelete: editing ? () {} : null,
                ),
              ),
            );
            overlay.insert(entry);
            await _settle(tester, 4);
            await _snap(
              tester,
              '${t}_09_selection_${editing ? 'edit' : 'new'}',
            );
            entry.remove();
            await tester.pump();
          });
        }
      });
    }
  }
}
