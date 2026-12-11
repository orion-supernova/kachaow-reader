// Design-review harness for reading typography and page themes: every page
// theme on a real paged page (and on the scroll, guided, flashed-word and
// listen surfaces), every reading font, the presets, the Themes & Settings
// sheet with Customize open, and Settings › Pages — in light (Atelier) and
// dark (Obsidian) app identities, with real soft shadows.
//
//   flutter test tool/screenshots/typography_shots_test.dart
//
// Output lands in build/shots/typo_*.png.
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
import 'package:kachaow_reader/core/pro/pro.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
import 'package:kachaow_reader/features/reader/typography_presets.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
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
    final out = File('build/shots/typo_$name.png')..createSync(recursive: true);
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
  // flutter_test paints shadows as hard solid shapes; the review needs the
  // real soft ones.
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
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
  // Every font and page theme renders (the Pro ones fall back otherwise).
  container.read(proStatusProvider.notifier).set(true);
  container.read(settingsProvider.notifier).update((s) {
    final b = s.copyWith(
      themeId: theme,
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.curl,
      fullscreenHintSeen: true,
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

const _phone = Size(390, 844);

AppSettings Function(AppSettings) _with(AppSettings Function(AppSettings) f) =>
    f;

/// Scrolls the frontmost vertical list (the open sheet or screen) by [dy],
/// dragging along the left edge so no horizontal row takes the gesture.
Future<void> _scrollDown(WidgetTester tester, double dy) async {
  await tester.dragFrom(const Offset(24, 700), Offset(0, -dy));
  await _settle(tester, 8);
}

/// Opens Settings › Pages over the reader.
Future<void> _openPagesSettings(WidgetTester tester) async {
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  nav.push(
    MaterialPageRoute<void>(
      builder: (_) =>
          const SettingsCategoryScreen(category: SettingsCategory.pages),
    ),
  );
  await _settle(tester, 12);
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      // Every page theme on a real paged page, chrome up.
      for (final id in PageThemeId.values) {
        testWidgets('page theme ${id.name}', (tester) async {
          await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(pageTheme: id),
          );
          await _snap(tester, '${t}_01_theme_${id.name}');
        });
      }

      // The other book surfaces under two contrasting page themes.
      for (final id in [PageThemeId.sepia, PageThemeId.night]) {
        for (final (name, tweak) in [
          (
            'scroll',
            _with((s) => s.copyWith(pageTurnStyle: PageTurnStyle.scroll)),
          ),
          (
            'guided',
            _with(
              (s) => s.copyWith(
                readingMode: ReaderMode.kaChaow,
                kaChaowStyle: KaChaowStyle.book,
              ),
            ),
          ),
          ('word', _with((s) => s.copyWith(readingMode: ReaderMode.kaChaow))),
          ('listen', _with((s) => s.copyWith(readingMode: ReaderMode.audio))),
        ]) {
          testWidgets('${id.name} $name', (tester) async {
            await _boot(
              tester,
              size: _phone,
              theme: theme,
              tweak: (s) => tweak(s).copyWith(pageTheme: id),
            );
            await _snap(tester, '${t}_02_${id.name}_$name');
          });
        }
      }

      // Every reading font, on the identity's own page.
      for (final f in ReadingFont.values) {
        testWidgets('font ${f.name}', (tester) async {
          await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(readingFont: f),
          );
          await _snap(tester, '${t}_03_font_${f.name}');
        });
      }

      // Each preset.
      for (final p in TypographyPreset.values) {
        testWidgets('preset ${p.name}', (tester) async {
          await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => applyTypographyPreset(s, p),
          );
          await _snap(tester, '${t}_04_preset_${p.name}');
        });
      }

      testWidgets('sheet', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          tweak: (s) => s.copyWith(
            pageTheme: theme == KaThemeId.atelier
                ? PageThemeId.ivory
                : PageThemeId.night,
          ),
        );
        showAppearanceSheet(_ctx(tester), readMode: true);
        await _settle(tester);
        await _snap(tester, '${t}_05_sheet_top');
        await _scrollDown(tester, 420);
        await _snap(tester, '${t}_06_sheet_type');
        await tester.tap(find.text('Customize'));
        await _settle(tester);
        await _scrollDown(tester, 300);
        await _snap(tester, '${t}_07_sheet_customize');
        await _scrollDown(tester, 500);
        await _snap(tester, '${t}_08_sheet_customize_end');
      });

      testWidgets('sheet · classic on sepia', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          tweak: (s) => applyTypographyPreset(
            s,
            TypographyPreset.classic,
          ).copyWith(pageTheme: PageThemeId.sepia),
        );
        showAppearanceSheet(_ctx(tester), readMode: true);
        await _settle(tester);
        await _scrollDown(tester, 420);
        await tester.tap(find.text('Customize'));
        await _settle(tester);
        await _scrollDown(tester, 300);
        await _snap(tester, '${t}_09_sheet_customize_classic');
      });

      testWidgets('settings pages', (tester) async {
        await _boot(
          tester,
          size: _phone,
          theme: theme,
          tweak: (s) => s.copyWith(pageTheme: PageThemeId.paper),
        );
        await _openPagesSettings(tester);
        await _snap(tester, '${t}_10_settings_top');
        await _scrollDown(tester, 560);
        await _snap(tester, '${t}_11_settings_page_text');
        await _scrollDown(tester, 600);
        await _snap(tester, '${t}_12_settings_type');
      });
    });
  }
}
