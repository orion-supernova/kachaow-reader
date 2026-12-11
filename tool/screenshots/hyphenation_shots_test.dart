// Design-review harness for hyphenation: justified text with hyphenation on
// and off, in English and Turkish, on a real paged page and on the scroll
// surface, plus the Customize toggle with its live sample — light
// (Atelier) and dark (Obsidian), with real soft shadows. Copied from
// typography_shots_test.dart.
//
//   flutter test tool/screenshots/hyphenation_shots_test.dart
//
// Output lands in build/shots/hyph_*.png.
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

const _proseTr =
    'Nisan ayının soğuk ve aydınlık bir günüydü; saatler on üçü vuruyordu. '
    'Koridorda haşlanmış lahana ve eski paspas kokusu vardı. Bir ucunda, '
    'içeride sergilenemeyecek kadar büyük, renkli bir afiş duvara '
    'tutturulmuştu. Afişte yalnızca kocaman bir yüz vardı: bir metreden '
    'geniş, kırk beş yaşlarında, kalın siyah bıyıklı, sert ama yakışıklı '
    'yüz hatlarına sahip bir adamın yüzü. Anlaşılmazlıklarımızın ve '
    'sorumluluklarımızın ağırlığı, karşılaştırılamayacak denli büyüktü.';

const _chapterTitlesTr = [
  'Koridor',
  'Zafer Konakları',
  'Tele-ekran',
  'Nehir Kıyısında',
  'Kocaman Bir Yüz',
  'On Üç Vuruş',
];

var _turkish = false;

List<Token> _tokens() => _turkish ? _tokensTr() : _tokensEn();

List<Token> _tokensTr() =>
    Tokenizer(FrequencySet(const ['bir', 've'])).tokenize([
      for (var c = 1; c <= _chapterTitlesTr.length; c++) ...[
        RawBlock(_chapterTitlesTr[c - 1], kind: BlockKind.heading, level: 1),
        for (var p = 0; p < 6; p++) RawBlock(_proseTr),
      ],
    ]);

List<Token> _tokensEn() =>
    Tokenizer(FrequencySet(const ['the', 'a'])).tokenize([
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
    final out = File('build/shots/hyph_$name.png')..createSync(recursive: true);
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
          locale: Locale(_turkish ? 'tr' : 'en'),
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

/// Scrolls the frontmost vertical list (the open sheet or screen) by [dy],
/// dragging along the left edge so no horizontal row takes the gesture.
Future<void> _scrollDown(WidgetTester tester, double dy) async {
  await tester.dragFrom(const Offset(24, 700), Offset(0, -dy));
  await _settle(tester, 8);
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    for (final lang in ['en', 'tr']) {
      group('$t $lang', () {
        setUp(() => _turkish = lang == 'tr');
        for (final on in [false, true]) {
          final h = on ? 'on' : 'off';
          testWidgets('paged $h', (tester) async {
            await _boot(
              tester,
              size: _phone,
              theme: theme,
              tweak: (s) => s.copyWith(
                bookJustify: true,
                pageTheme: theme == KaThemeId.atelier
                    ? PageThemeId.paper
                    : PageThemeId.night,
                bookHyphenation: on ? BookHyphenation.on : BookHyphenation.off,
              ),
            );
            await _snap(tester, '${t}_${lang}_paged_$h');
          });
          testWidgets('scroll $h', (tester) async {
            await _boot(
              tester,
              size: _phone,
              theme: theme,
              tweak: (s) => s.copyWith(
                bookJustify: true,
                pageTurnStyle: PageTurnStyle.scroll,
                pageTheme: theme == KaThemeId.atelier
                    ? PageThemeId.sepia
                    : PageThemeId.night,
                bookHyphenation: on ? BookHyphenation.on : BookHyphenation.off,
              ),
            );
            await _snap(tester, '${t}_${lang}_scroll_$h');
          });
        }

        testWidgets('customize toggle', (tester) async {
          await _boot(
            tester,
            size: _phone,
            theme: theme,
            tweak: (s) => s.copyWith(
              bookJustify: true,
              pageTheme: theme == KaThemeId.atelier
                  ? PageThemeId.ivory
                  : PageThemeId.night,
            ),
          );
          showAppearanceSheet(_ctx(tester), readMode: true);
          await _settle(tester);
          await _scrollDown(tester, 420);
          await tester.tap(
            find.text(lang == 'tr' ? 'Özelleştir' : 'Customize'),
          );
          await _settle(tester);
          await _scrollDown(tester, 1200);
          await _snap(tester, '${t}_${lang}_sheet_toggle');
        });
      });
    }
  }
}
