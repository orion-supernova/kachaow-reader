// ignore_for_file: invalid_use_of_visible_for_testing_member
// Shared plumbing for the store-marketing harnesses (screenshots + preview
// video frames): boots the real app widgets on a device-sized test view with
// real safe areas, real fonts and real shadows, seeded with public-domain
// content (the app's own Aesop sampler + classic titles).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A device the app is rendered on, and the marketing canvas it lands in.
class Device {
  const Device({
    required this.name,
    required this.screen,
    required this.safe,
    required this.screenScale,
    required this.canvas,
    required this.canvasScale,
    required this.kind,
  });

  final String name;

  /// Logical app size and safe-area insets.
  final Size screen;
  final EdgeInsets safe;

  /// Pixel ratio the app is captured at.
  final double screenScale;

  /// Logical marketing canvas; × [canvasScale] = the store size.
  final Size canvas;
  final double canvasScale;
  final DeviceKind kind;
}

enum DeviceKind { iphone, ipad, android }

/// iPhone 6.9" (16/17 Pro Max class): 440×956 pt @3x = 1320×2868.
const iphone = Device(
  name: 'iphone69',
  screen: Size(440, 956),
  safe: EdgeInsets.only(top: 62, bottom: 34),
  screenScale: 3,
  canvas: Size(440, 956),
  canvasScale: 3,
  kind: DeviceKind.iphone,
);

/// iPad 13" store canvas: 1032×1376 pt @2x = 2064×2752. The app itself is
/// laid out as an 834×1112 pt iPad (same 3:4 shape) so the UI stays legible
/// inside the frame; it is captured at 2.5× for crispness.
const ipad = Device(
  name: 'ipad13',
  screen: Size(834, 1112),
  safe: EdgeInsets.only(top: 24, bottom: 20),
  screenScale: 2.5,
  canvas: Size(1032, 1376),
  canvasScale: 2,
  kind: DeviceKind.ipad,
);

/// A large Android phone (Pixel Pro XL class, 448dp wide); canvas 360×640 @3x = 1080×1920.
const android = Device(
  name: 'play_phone',
  screen: Size(448, 996),
  safe: EdgeInsets.only(top: 36, bottom: 20),
  screenScale: 3,
  canvas: Size(360, 640),
  canvasScale: 3,
  kind: DeviceKind.android,
);

class MemoryTokenCache extends TokenCacheStore {
  MemoryTokenCache(this.tokens);
  final List<Token> tokens;
  @override
  Future<List<Token>> read(String bookId) async => tokens;
  @override
  Future<void> write(String bookId, List<Token> t) async {}
}

Future<void> loadFonts() async {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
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

/// The app's own onboarding sampler (five Aesop fables, public domain),
/// parsed into blocks: `## ` lines are chapter headings.
List<Token> sampleTokens(String locale) {
  final md = File(
    'assets/onboarding/sample_${locale == 'tr' ? 'tr' : 'en'}.md',
  ).readAsStringSync();
  final blocks = <RawBlock>[];
  var skippedIntro = false;
  for (final raw in md.split('\n')) {
    final line = raw.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('# ')) continue;
    if (!skippedIntro) {
      // The "Retold for Ka-Chaow Reader" credit line.
      skippedIntro = true;
      continue;
    }
    if (line.startsWith('## ')) {
      blocks.add(RawBlock(line.substring(3), kind: BlockKind.heading));
    } else {
      blocks.add(RawBlock(line));
    }
  }
  return Tokenizer(
    FrequencySet(const ['the', 'a', 've', 'bir']),
  ).tokenize(blocks);
}

String _norm(String s) =>
    s.toLowerCase().replaceAll(RegExp(r'[^a-zçğıöşü]'), '');

/// Index of the [nth] token reading [word] (case/punctuation-insensitive).
int tokenIndex(
  List<Token> tokens,
  String word, {
  int nth = 1,
  bool heading = false,
}) {
  var seen = 0;
  final w = _norm(word);
  for (var i = 0; i < tokens.length; i++) {
    if (tokens[i].isHeading != heading) continue;
    if (_norm(tokens[i].text) == w && ++seen == nth) return i;
  }
  throw StateError('"$word" not found');
}

/// Localised seed content.
class Content {
  const Content(this.locale);
  final String locale;
  bool get tr => locale == 'tr';

  String get sampleTitle =>
      tr ? "Ezop'tan Beş Masal" : 'Five Fables from Aesop';
  String get sampleAuthor => tr ? 'Ezop' : 'Aesop';

  /// Classic, public-domain titles for the library shelf.
  List<(String, String, String, double)> get shelf => tr
      ? const [
          ('Aşk-ı Memnu', 'Halit Ziya Uşaklıgil', 'epub', 0.62),
          ('Araba Sevdası', 'Recaizade Mahmut Ekrem', 'pdf', 0.18),
          ('Sefiller', 'Victor Hugo', 'epub', 1.0),
          ('Suç ve Ceza', 'Fyodor Dostoyevski', 'docx', 0.0),
          ('Mai ve Siyah', 'Halit Ziya Uşaklıgil', 'epub', 0.0),
          ('Eylül', 'Mehmet Rauf', 'txt', 0.0),
        ]
      : const [
          ('Pride and Prejudice', 'Jane Austen', 'epub', 0.62),
          ('Meditations', 'Marcus Aurelius', 'pdf', 0.18),
          ('Frankenstein', 'Mary Shelley', 'epub', 1.0),
          ('Moby-Dick', 'Herman Melville', 'docx', 0.0),
          ('The Odyssey', 'Homer', 'epub', 0.0),
          ("Alice's Adventures in Wonderland", 'Lewis Carroll', 'txt', 0.0),
        ];

  /// The word the Ka-Chaow hero frame lands on.
  (String, int) get heroWord => tr ? ('kaplumbağa', 2) : ('tortoise', 2);

  /// The chapter the page/guided frames open at.
  (String, int) get chapterWord => tr ? ('Kaplumbağa', 1) : ('Tortoise', 1);
}

final shotKey = GlobalKey();

Future<void> settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Boots the app on [device] with the sampler as book `b0` (opened at
/// token [at]), the classic shelf as `b1…`, and five days of reading.
Future<ProviderContainer> bootApp(
  WidgetTester tester, {
  required Device device,
  required String locale,
  required KaThemeId theme,
  required Widget Function(Book sample) home,
  AppSettings Function(AppSettings)? tweak,
  int Function(List<Token> tokens)? at,
  bool shelf = false,
  int todayMinutes = 12,
  Size? sizeOverride,
  Widget? overlay,
  List<Override> overrides = const [],
}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  final size = sizeOverride ?? device.screen;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  final pad = FakeViewPadding(top: device.safe.top, bottom: device.safe.bottom);
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final tokens = sampleTokens(locale);
  final c = Content(locale);
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      tokenCacheStoreProvider.overrideWithValue(MemoryTokenCache(tokens)),
      ...overrides,
    ],
  );
  container.read(settingsProvider.notifier).update((s) {
    final b = s.copyWith(
      themeId: theme,
      localeCode: locale,
      dailyGoalMinutes: 20,
      fullscreenHintSeen: true,
    );
    return tweak == null ? b : tweak(b);
  });
  await tester.runAsync(() async {
    final repo = container.read(libraryRepositoryProvider);
    await repo.insertBook(
      BooksCompanion.insert(
        id: 'b0',
        title: c.sampleTitle,
        author: Value(c.sampleAuthor),
        format: 'md',
        tokenCount: tokens.length,
        sentenceCount: 120,
        paragraphCount: 40,
        importedAt: DateTime(2026, 12, 1),
        currentToken: Value(at == null ? tokens.length ~/ 3 : at(tokens)),
        lastOpenedAt: Value(DateTime(2026, 12, 11)),
        language: Value(locale),
      ),
    );
    if (shelf) {
      for (final (i, (t, a, f, p)) in c.shelf.indexed) {
        const n = 90000;
        await repo.insertBook(
          BooksCompanion.insert(
            id: 'b${i + 1}',
            title: t,
            author: Value(a),
            format: f,
            tokenCount: n,
            sentenceCount: 5000,
            paragraphCount: 1200,
            importedAt: DateTime(2026, 11, 20 - i),
            currentToken: Value((n * p).round().clamp(0, n - 1)),
            lastOpenedAt: p > 0
                ? Value(DateTime(2026, 12, 9 - i))
                : const Value(null),
            language: Value(locale),
          ),
        );
      }
    }
    // Five days of reading ending today.
    final stats = StatsRepository(db);
    final now = DateTime.now();
    final minutes = [18, 26, 31, 22, todayMinutes];
    for (var i = 0; i < minutes.length; i++) {
      final d = DateTime(now.year, now.month, now.day - (4 - i), 9);
      final id = await stats.startSession(bookId: 'b0', startedAt: d);
      await stats.updateSession(id, seconds: minutes[i] * 60, words: 4000);
    }
  });
  final sample = (await tester.runAsync(
    () => container.read(libraryRepositoryProvider).getBook('b0'),
  ))!;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: shotKey,
        child: _withOverlay(
          overlay,
          Consumer(
            builder: (context, ref, _) {
              final s = ref.watch(settingsProvider);
              return MaterialApp(
                debugShowCheckedModeBanner: false,
                locale: Locale(s.localeCode),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: buildThemeData(KaTheme.forId(s.themeId)),
                // Mirrors lib/app.dart: no fallback (yellow-underlined) text.
                builder: (context, child) => AppIconScope(
                  icons: AppIconSet(s.iconStyle),
                  child: DefaultTextStyle(
                    style: Theme.of(context).textTheme.bodyMedium!.copyWith(
                      decoration: TextDecoration.none,
                    ),
                    child: child!,
                  ),
                ),
                home: home(sample),
              );
            },
          ),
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
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await settle(tester, 15);
  return container;
}

/// Captures whatever is under [shotKey].
Future<ui.Image> grab(WidgetTester tester, double scale) async {
  late ui.Image out;
  await tester.runAsync(() async {
    final b =
        shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    out = await b.toImage(pixelRatio: scale);
  });
  return out;
}

/// Encodes [image] as an opaque (RGB, no alpha) PNG at [path].
Future<void> writeOpaquePng(
  WidgetTester tester,
  ui.Image image,
  String path,
) async {
  await tester.runAsync(() async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = img.Image.fromBytes(
      width: image.width,
      height: image.height,
      bytes: data!.buffer,
      numChannels: 4,
      order: img.ChannelOrder.rgba,
    );
    final rgb = rgba.convert(numChannels: 3);
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(img.encodePng(rgb, level: 6));
  });
}

/// Raw RGBA bytes of [image] (for piping video frames to ffmpeg).
Future<Uint8List> rgbaBytes(WidgetTester tester, ui.Image image) async {
  late Uint8List out;
  await tester.runAsync(() async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    out = data!.buffer.asUint8List();
  });
  return out;
}

Widget _withOverlay(Widget? overlay, Widget app) => overlay == null
    ? app
    : Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(fit: StackFit.expand, children: [app, overlay]),
      );
