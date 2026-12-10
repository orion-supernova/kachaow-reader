// Design-review harness for the settings previews: every Settings sub-page
// (Reading, Pages, Pacing, Display, Goals & wellbeing) with its animated
// previews caught at several moments, the demo sheets, the search, and the
// reader's Themes & Settings sheet with the animated page-turn tiles — in
// light (Atelier) and dark (Obsidian), with real soft shadows and the real
// curl shader.
//
//   flutter test tool/screenshots/previews_shots_test.dart
//
// Output lands in build/shots/pv3_*.png.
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
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/features/reader/paged/page_turn.dart';
import 'package:kachaow_reader/features/reader/reader_screen.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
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
    'tacked to the wall.';

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (var c = 1; c <= 3; c++) ...[
    RawBlock('Chapter $c', kind: BlockKind.heading, level: 1),
    for (var p = 0; p < 8; p++) RawBlock(_prose),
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
    final out = File('build/shots/pv3_$name.png')..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Pumps to the start of a fresh preview cycle (past a clock breath).
Future<void> _toCycleStart(WidgetTester tester) async {
  // A full cycle is 7 s; step past it so every preview is mid-loop.
  for (var i = 0; i < 70; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<ProviderContainer> _bootApp(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  AppSettings Function(AppSettings)? tweak,
  Widget home = const SizedBox(),
  bool withBook = false,
}) async {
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
  container.read(settingsProvider.notifier).update((s) {
    final b = s.copyWith(
      themeId: theme,
      readingMode: ReaderMode.normal,
      pageTurnStyle: PageTurnStyle.curl,
      fullscreenHintSeen: true,
    );
    return tweak == null ? b : tweak(b);
  });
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
          home: home,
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
  if (withBook) {
    final repo = container.read(libraryRepositoryProvider);
    await repo.insertBook(
      BooksCompanion.insert(
        id: 'b0',
        title: 'Nineteen Eighty-Four',
        author: const Value('George Orwell'),
        format: 'epub',
        tokenCount: tokens.length,
        sentenceCount: 40,
        paragraphCount: 30,
        importedAt: DateTime(2026, 1, 1),
        currentToken: const Value(0),
        lastOpenedAt: Value(DateTime(2026, 3, 2)),
      ),
    );
    final book = (await repo.getBook('b0'))!;
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => ReaderScreen(book: book)),
    );
  }
  await _settle(tester, 15);
  return container;
}

const _phone = Size(390, 844);
const _tall = Size(390, 2300);

Future<void> _scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    300,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
  );
  await _settle(tester, 4);
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    await PageCurlShader.load();
  });

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      for (final c in [
        SettingsCategory.reading,
        SettingsCategory.pages,
        SettingsCategory.pacing,
        SettingsCategory.display,
        SettingsCategory.wellbeing,
      ]) {
        testWidgets('page ${c.name}', (tester) async {
          await _bootApp(
            tester,
            size: _tall,
            theme: theme,
            tweak: (s) => c == SettingsCategory.reading
                ? s.copyWith(readingMode: ReaderMode.kaChaow)
                : s,
            home: SettingsCategoryScreen(category: c),
          );
          await _toCycleStart(tester);
          // Frames through one cycle: still, mid-turn, later.
          for (final (i, step) in [0, 9, 7, 14].indexed) {
            for (var k = 0; k < step; k++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            await _snap(tester, '${t}_${c.name}_f$i');
          }
        });
      }

      testWidgets('phone reading', (tester) async {
        await _bootApp(
          tester,
          size: _phone,
          theme: theme,
          home: const SettingsCategoryScreen(category: SettingsCategory.reading),
        );
        await _toCycleStart(tester);
        await tester.pump(const Duration(milliseconds: 900));
        await _snap(tester, '${t}_phone_reading');
      });

      testWidgets('phone pages', (tester) async {
        await _bootApp(
          tester,
          size: _phone,
          theme: theme,
          home: const SettingsCategoryScreen(category: SettingsCategory.pages),
        );
        await _scrollTo(tester, find.text('Fade').first);
        await _toCycleStart(tester);
        await tester.pump(const Duration(milliseconds: 1300));
        await _snap(tester, '${t}_phone_pages_turns');
      });

      testWidgets('search', (tester) async {
        await _bootApp(
          tester,
          size: _phone,
          theme: theme,
          home: const SettingsScreen(),
        );
        await _snap(tester, '${t}_search_index');
        await tester.enterText(find.byType(EditableText), 'sentence');
        await _settle(tester, 4);
        await _snap(tester, '${t}_search_results');
        await tester.tap(find.text('End of a sentence'));
        await _settle(tester, 8);
        await _snap(tester, '${t}_search_jump');
      });

      for (final (name, finder) in [
        ('mode', 'How you read'),
        ('speed', 'Speed'),
        ('focus', 'Focus point'),
      ]) {
        testWidgets('demo $name', (tester) async {
          await _bootApp(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(readingMode: ReaderMode.kaChaow),
            home: const SettingsCategoryScreen(
              category: SettingsCategory.reading,
            ),
          );
          final header = find.text(finder.toUpperCase());
          await _scrollTo(tester, header);
          // The group's "Try it" (the first one at or below the header).
          final tries = find.text('Try it');
          final headerY = tester.getTopLeft(header).dy;
          Finder? pick;
          for (var i = 0; i < tries.evaluate().length; i++) {
            final f = tries.at(i);
            if (tester.getTopLeft(f).dy > headerY) {
              pick = f;
              break;
            }
          }
          await tester.ensureVisible(pick!);
          await _settle(tester, 3);
          await tester.tap(pick);
          await _settle(tester, 10);
          await tester.pump(const Duration(milliseconds: 700));
          await _snap(tester, '${t}_demo_$name');
        });
      }

      testWidgets('demo turn', (tester) async {
        await _bootApp(
          tester,
          size: _phone,
          theme: theme,
          home: const SettingsCategoryScreen(category: SettingsCategory.pages),
        );
        await _scrollTo(tester, find.text('Try it').first);
        await tester.tap(find.text('Try it').first);
        await _settle(tester, 10);
        // Drag the page halfway: the real curl follows the finger.
        final stage = find.byKey(const ValueKey('pv3-turn-stage'));
        final r = tester.getRect(stage);
        final g = await tester.startGesture(r.centerRight - const Offset(30, -90));
        for (var i = 0; i < 8; i++) {
          await g.moveBy(const Offset(-18, -6));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await _snap(tester, '${t}_demo_turn_drag');
        await g.up();
        await _settle(tester, 6);
      });

      testWidgets('demo pacing', (tester) async {
        await _bootApp(
          tester,
          size: _phone,
          theme: theme,
          home: const SettingsCategoryScreen(category: SettingsCategory.pacing),
        );
        await tester.tap(find.text('Try it').first);
        await _settle(tester, 10);
        await tester.pump(const Duration(milliseconds: 1200));
        await _snap(tester, '${t}_demo_pacing');
      });

      testWidgets('reader sheet', (tester) async {
        await _bootApp(tester, size: _phone, theme: theme, withBook: true);
        showAppearanceSheet(
          tester.element(find.byType(ReaderScreen)),
          readMode: true,
        );
        await _settle(tester, 10);
        await _toCycleStart(tester);
        for (final (i, step) in [0, 10, 8].indexed) {
          for (var k = 0; k < step; k++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await _snap(tester, '${t}_sheet_f$i');
        }
        // Scroll: the switch swaps the tiles for a gliding column.
        await tester.tap(
          find.descendant(
            of: find.byType(KaSegmented<bool>),
            matching: find.text('Scroll'),
          ),
        );
        await _settle(tester, 12);
        await _snap(tester, '${t}_sheet_scroll');
      });
    });
  }
}
