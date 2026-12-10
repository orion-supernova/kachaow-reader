// Line Guide and page-number design harness: every Line Guide style on a
// real page, paged and scrolling; the bottom bar's readouts (pages, time
// left, percentage), the scrubber's preview bubble, a spread; and the
// Line Guide settings with their live previews, in the reader's sheet and
// in Settings › Pages — in Atelier (light) and Obsidian (dark).
//
//   flutter test tool/screenshots/lineguide_shots_test.dart
//
// Output lands in build/shots/lineguide_*.png.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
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
import 'package:kachaow_reader/features/reader/normal_book_view.dart';
import 'package:kachaow_reader/features/reader/paged/paged_book_view.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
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
    'tacked to the wall. It depicted simply an enormous face, more than a '
    'metre wide: the face of a man of about forty-five, with a heavy black '
    'moustache and ruggedly handsome features.';

const _titles = [
  'The Coming of Winter',
  'Orgoreyn',
  'On the Ice',
  'Homecoming',
];

List<Token> _tokens() => Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
  for (final t in _titles) ...[
    RawBlock(t, kind: BlockKind.heading),
    for (var p = 0; p < 10; p++) RawBlock(_prose),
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
    final out = File('build/shots/lineguide_$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Boots the app on [size] and opens the reader on a 42%-read book.
Future<ProviderContainer> _openReader(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  required AppSettings Function(AppSettings) tweak,
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  _realShadows();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(
    top: padding.top,
    bottom: padding.bottom,
  );
  tester.view.viewPadding = FakeViewPadding(
    top: padding.top,
    bottom: padding.bottom,
  );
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
  container
      .read(settingsProvider.notifier)
      .update((s) => tweak(s.copyWith(themeId: theme)));
  final repo = container.read(libraryRepositoryProvider);
  await repo.insertBook(
    BooksCompanion.insert(
      id: 'b0',
      title: 'The Left Hand of Darkness',
      author: const Value('Ursula K. Le Guin'),
      format: 'epub',
      tokenCount: tokens.length,
      sentenceCount: 40,
      paragraphCount: 44,
      importedAt: DateTime(2026),
      currentToken: Value((tokens.length * 0.42).round()),
    ),
  );
  final book = (await repo.getBook('b0'))!;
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
          home: ReaderScreen(book: book),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    container.dispose();
    await db.close();
  });
  await _settle(tester, 15);
  return container;
}

/// flutter_test paints shadows as hard solid shapes; the review needs the
/// real soft ones.
void _realShadows() {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
}

const _phone = Size(390, 844);
const _phoneInsets = EdgeInsets.only(top: 47, bottom: 34);
const _desktop = Size(1280, 800);

AppSettings Function(AppSettings) _guide(
  LineGuideStyle style, {
  PageTurnStyle turn = PageTurnStyle.curl,
  LineGuideTint tint = LineGuideTint.yellow,
  int lines = 1,
}) =>
    (s) => s.copyWith(
      readingMode: ReaderMode.normal,
      pageTurnStyle: turn,
      lineGuideEnabled: true,
      lineGuideStyle: style,
      lineGuideTint: tint,
      lineGuideLines: lines,
    );

/// Taps the middle of the Line Guide band: with auto-advance off that
/// toggles the chrome, leaving the bare page.
Future<void> _hideChromeViaBand(WidgetTester tester) async {
  final paged = find.byType(PagedBookView);
  Offset at;
  if (paged.evaluate().isNotEmpty) {
    final band = (tester.state(paged) as dynamic).debugBandRect as Rect;
    at = band.center;
  } else {
    final r = tester.getRect(find.byType(NormalBookView));
    at = Offset(r.center.dx, r.top + r.height * 0.3 + 14);
  }
  await tester.tapAt(at);
  await _settle(tester, 6);
}

BuildContext _ctx(WidgetTester tester) =>
    tester.element(find.byType(ReaderScreen));

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      for (final style in LineGuideStyle.values) {
        for (final turn in [PageTurnStyle.curl, PageTurnStyle.scroll]) {
          final where = turn == PageTurnStyle.scroll ? 'scroll' : 'paged';
          testWidgets('${style.name} · $where', (tester) async {
            await _openReader(
              tester,
              size: _phone,
              padding: _phoneInsets,
              theme: theme,
              tweak: _guide(
                style,
                turn: turn,
                tint: style == LineGuideStyle.underline
                    ? LineGuideTint.blue
                    : LineGuideTint.yellow,
                lines: style == LineGuideStyle.window ? 2 : 1,
              ),
            );
            await _hideChromeViaBand(tester);
            await _snap(tester, '${t}_${where}_${style.name}');
          });
        }
      }

      for (final readout in PageReadout.values) {
        for (final turn in [PageTurnStyle.curl, PageTurnStyle.scroll]) {
          final where = turn == PageTurnStyle.scroll ? 'scroll' : 'paged';
          testWidgets('bar · ${readout.name} · $where', (tester) async {
            await _openReader(
              tester,
              size: _phone,
              padding: _phoneInsets,
              theme: theme,
              tweak: (s) => s.copyWith(
                readingMode: ReaderMode.normal,
                pageTurnStyle: turn,
                pageReadout: readout,
              ),
            );
            await _snap(tester, '${t}_bar_${readout.name}_$where');
          });
        }
      }

      testWidgets('bar · scrub preview', (tester) async {
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: (s) => s.copyWith(readingMode: ReaderMode.normal),
        );
        final bar = tester.getRect(find.byType(ReaderScrubber));
        final g = await tester.startGesture(
          bar.centerLeft + const Offset(30, 0),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await g.moveBy(const Offset(40, 0));
        await tester.pump(const Duration(milliseconds: 50));
        await g.moveBy(const Offset(150, 0));
        await _settle(tester, 4);
        await _snap(tester, '${t}_bar_scrub_preview');
        await g.up();
        await _settle(tester, 4);
      });

      testWidgets('spread · desktop', (tester) async {
        await _openReader(
          tester,
          size: _desktop,
          theme: theme,
          tweak: _guide(LineGuideStyle.tint, lines: 2),
        );
        await _snap(tester, '${t}_desktop_spread_tint');
      });

      testWidgets('sheet · line guide', (tester) async {
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: _guide(LineGuideStyle.tint),
        );
        showAppearanceSheet(_ctx(tester), readMode: true);
        await _settle(tester);
        final more = find.text('More options');
        await tester.scrollUntilVisible(
          more,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await _settle(tester, 4);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, 300));
        await _settle(tester, 6);
        await _snap(tester, '${t}_sheet_lineguide');
        await tester.ensureVisible(more);
        await _settle(tester, 4);
        await tester.tap(more);
        await _settle(tester, 6);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -700));
        await _settle(tester, 6);
        await _snap(tester, '${t}_sheet_lineguide_more');
      });

      for (final (name, style) in [
        ('underline', LineGuideStyle.underline),
        ('window', LineGuideStyle.window),
      ]) {
        testWidgets('settings · $name', (tester) async {
          await _openReader(
            tester,
            size: _phone,
            padding: _phoneInsets,
            theme: theme,
            tweak: (s) => _guide(style, tint: LineGuideTint.rose)(
              s,
            ).copyWith(lineGuideAutoPace: name == 'window'),
          );
          unawaited(
            Navigator.of(_ctx(tester)).push(
              MaterialPageRoute<void>(
                builder: (_) => const SettingsCategoryScreen(
                  category: SettingsCategory.pages,
                ),
              ),
            ),
          );
          await _settle(tester, 10);
          final lines = find.text('Lines');
          await tester.scrollUntilVisible(
            lines,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await _settle(tester, 4);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 330),
          );
          await _settle(tester, 6);
          await _snap(tester, '${t}_settings_lineguide_$name');
          await tester.scrollUntilVisible(
            find.text('Pages').last,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          final bar = find.text('Bottom bar').last;
          await tester.ensureVisible(bar);
          await _settle(tester, 4);
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, 140),
          );
          await _settle(tester, 6);
          await _snap(tester, '${t}_settings_readout_$name');
        });
      }
    });
  }
}
