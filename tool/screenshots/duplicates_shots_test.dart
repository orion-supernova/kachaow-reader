// Design-review harness for duplicate detection on import: the duplicate
// sheet for an exact (same-file) match and for a "looks like the same
// book" match, and the batch-import summary — in light (Atelier) and dark
// (Obsidian), in English and Turkish, with real fonts and soft shadows.
//
//   flutter test tool/screenshots/duplicates_shots_test.dart
//
// Output lands in build/shots/duplicates/*.png.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/duplicate_sheet.dart';
import 'package:kachaow_reader/features/library/import_service.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

Book _book(
  String id,
  String title,
  String author, {
  int current = 0,
  int seed = 3,
  DateTime? lastOpened,
}) => Book(
  id: id,
  title: title,
  author: author,
  format: 'epub',
  coverSeed: seed,
  tokenCount: 98000,
  sentenceCount: 5000,
  paragraphCount: 1800,
  currentToken: current,
  importedAt: DateTime(2026, 5, 3),
  lastOpenedAt: lastOpened,
  qualityJson: '{}',
);

final _leftHand = _book(
  'b1',
  'The Left Hand of Darkness',
  'Ursula K. Le Guin',
  current: 41000,
  seed: 11,
  lastOpened: DateTime(2026, 7, 12),
);
final _dune = _book('b2', 'Dune', 'Frank Herbert', seed: 4);
final _middlemarch = _book(
  'b3',
  'Middlemarch',
  'George Eliot',
  current: 97999,
  seed: 21,
  lastOpened: DateTime(2026, 6, 2),
);

final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('build/shots/duplicates/$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Boots a bare app in [theme] / [locale] and opens the sheet [open]
/// builds over it.
Future<void> _boot(
  WidgetTester tester,
  KaThemeId theme,
  Locale locale,
  Future<void> Function(BuildContext) open,
) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final ka = KaTheme.forId(theme);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: RepaintBoundary(
        key: _shotKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(ka),
          builder: (context, child) => AppIconScope(
            icons: const AppIconSet(AppIconStyle.phosphor),
            child: child!,
          ),
          home: Builder(
            builder: (context) => ColoredBox(
              color: ka.canvas,
              child: Center(
                child: TextButton(
                  onPressed: () => open(context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await _settle(tester);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    for (final locale in const [Locale('en'), Locale('tr')]) {
      final t = '${theme.name}_${locale.languageCode}';
      group(t, () {
        testWidgets('exact', (tester) async {
          await _boot(
            tester,
            theme,
            locale,
            (c) => showDuplicateSheet(
              c,
              DuplicateMatch(_leftHand, DuplicateKind.exact),
            ),
          );
          await _snap(tester, '${t}_01_exact');
        });

        testWidgets('similar', (tester) async {
          await _boot(
            tester,
            theme,
            locale,
            (c) => showDuplicateSheet(
              c,
              DuplicateMatch(_dune, DuplicateKind.similar),
            ),
          );
          await _snap(tester, '${t}_02_similar');
        });

        testWidgets('batch', (tester) async {
          SkippedDuplicate skip(String name, Book b, DuplicateKind k) =>
              SkippedDuplicate(
                file: PickedFile(name: name, bytes: Uint8List(0)),
                match: DuplicateMatch(b, k),
              );
          await _boot(
            tester,
            theme,
            locale,
            (c) => showKaSheet<int>(
              c,
              builder: (_) => BatchDuplicatesSheet(
                skipped: [
                  skip(
                    'left-hand-of-darkness.epub',
                    _leftHand,
                    DuplicateKind.exact,
                  ),
                  skip('Dune (retail).epub', _dune, DuplicateKind.similar),
                  skip('middlemarch.epub', _middlemarch, DuplicateKind.exact),
                ],
                added: 4,
                failed: 1,
              ),
            ),
          );
          await _snap(tester, '${t}_03_batch');
        });
      });
    }
  }
}
