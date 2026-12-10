// Reader-chrome design harness: renders every reading surface to PNGs with
// the real bundled fonts — chrome shown and hidden, full screen and its
// one-time hint, pages vs scroll — on a phone, a 320pt phone and a desktop
// window, in Atelier (light) and Obsidian (dark).
//
//   flutter test tool/screenshots/reader_shots_test.dart
//
// Output lands in build/shots/reader_*.png.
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
    final out = File('build/shots/reader_$name.png')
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
// An iPhone 15/16-class device: Dynamic Island and home indicator.
const _phoneInsets = EdgeInsets.only(top: 59, bottom: 34);
const _small = Size(320, 568);
const _smallInsets = EdgeInsets.only(top: 20);
const _desktop = Size(1280, 800);

AppSettings Function(AppSettings) _mode(
  ReaderMode mode, {
  KaChaowStyle style = KaChaowStyle.word,
  PageTurnStyle turn = PageTurnStyle.curl,
}) =>
    (s) =>
        s.copyWith(readingMode: mode, kaChaowStyle: style, pageTurnStyle: turn);

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      testWidgets('read · pages · phone', (tester) async {
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: _mode(ReaderMode.normal),
        );
        await _snap(tester, '${t}_01_read_pages_chrome');
        await tester.tapAt(const Offset(195, 430));
        await _settle(tester, 6);
        await _snap(tester, '${t}_02_read_pages_bare');
      });

      testWidgets('read · scroll · phone', (tester) async {
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: _mode(ReaderMode.normal, turn: PageTurnStyle.scroll),
        );
        await _snap(tester, '${t}_03_read_scroll_chrome');
        await tester.tapAt(const Offset(195, 430));
        await _settle(tester, 6);
        await _snap(tester, '${t}_03b_read_scroll_bare');
      });

      testWidgets('mode picker · phone', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: _mode(ReaderMode.kaChaow),
        );
        await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
        await _settle(tester, 6);
        await _snap(tester, '${t}_10_mode_picker_phone');
      });

      testWidgets('guided · reading mid-paragraph', (tester) async {
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: (s) => _mode(ReaderMode.kaChaow, style: KaChaowStyle.book)(
            s,
          ).copyWith(targetWpm: 600, fullscreenHintSeen: true),
        );
        // Play for a while: the page follows the sentence being read.
        await tester.tapAt(const Offset(195, 430));
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _snap(tester, '${t}_11_guided_playing');
      });

      testWidgets('read · fullscreen hint', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: _mode(ReaderMode.normal),
        );
        await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
        await _settle(tester, 6);
        await _snap(tester, '${t}_04_read_fullscreen_hint');
        // Chrome back over full screen: the button now offers the way out.
        await tester.pump(const Duration(seconds: 5));
        await tester.tapAt(const Offset(195, 430));
        await _settle(tester, 6);
        await _snap(tester, '${t}_05_read_fullscreen_chrome');
      });

      for (final (name, tweak) in [
        ('kachaow_word', _mode(ReaderMode.kaChaow)),
        (
          'kachaow_sentence',
          _mode(ReaderMode.kaChaow, style: KaChaowStyle.sentence),
        ),
        ('guided', _mode(ReaderMode.kaChaow, style: KaChaowStyle.book)),
        ('listen', _mode(ReaderMode.audio)),
      ]) {
        testWidgets('$name · phone', (tester) async {
          await _openReader(
            tester,
            size: _phone,
            padding: _phoneInsets,
            theme: theme,
            tweak: tweak,
          );
          await _snap(tester, '${t}_06_${name}_phone');
        });
      }

      testWidgets('kachaow · fullscreen', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: (s) =>
              _mode(ReaderMode.kaChaow)(s).copyWith(fullscreenHintSeen: true),
        );
        await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
        await _settle(tester, 6);
        await _snap(tester, '${t}_07_kachaow_fullscreen');
      });

      testWidgets('guided · fullscreen', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await _openReader(
          tester,
          size: _phone,
          padding: _phoneInsets,
          theme: theme,
          tweak: (s) => _mode(ReaderMode.kaChaow, style: KaChaowStyle.book)(
            s,
          ).copyWith(fullscreenHintSeen: true),
        );
        await tester.tap(find.byTooltip(l10n.rc2EnterFullscreen));
        await _settle(tester, 6);
        await _snap(tester, '${t}_07b_guided_fullscreen');
      });

      for (final (name, tweak) in [
        ('read', _mode(ReaderMode.normal)),
        ('kachaow', _mode(ReaderMode.kaChaow)),
        ('listen', _mode(ReaderMode.audio)),
      ]) {
        testWidgets('$name · 320pt', (tester) async {
          await _openReader(
            tester,
            size: _small,
            padding: _smallInsets,
            theme: theme,
            tweak: tweak,
          );
          await _snap(tester, '${t}_08_${name}_320');
        });
      }

      for (final (name, tweak) in [
        ('read_pages', _mode(ReaderMode.normal)),
        ('read_scroll', _mode(ReaderMode.normal, turn: PageTurnStyle.scroll)),
        ('kachaow', _mode(ReaderMode.kaChaow)),
        ('guided', _mode(ReaderMode.kaChaow, style: KaChaowStyle.book)),
        ('listen', _mode(ReaderMode.audio)),
      ]) {
        testWidgets('$name · desktop', (tester) async {
          await _openReader(tester, size: _desktop, theme: theme, tweak: tweak);
          await _snap(tester, '${t}_09_${name}_desktop');
        });
      }

      testWidgets('desktop · menu and picker anchored', (tester) async {
        final l10n = await AppLocalizations.delegate.load(const Locale('en'));
        await _openReader(
          tester,
          size: _desktop,
          theme: theme,
          tweak: _mode(ReaderMode.normal),
        );
        await tester.tap(find.byTooltip(l10n.readerMenu));
        await _settle(tester, 6);
        await _snap(tester, '${t}_12_desktop_menu');
        await tester.tapAt(const Offset(40, 40));
        await _settle(tester, 6);
        await tester.tap(find.byTooltip(l10n.tooltipReadingMode));
        await _settle(tester, 6);
        await _snap(tester, '${t}_13_desktop_picker');
      });
    });
  }
}
