// ignore_for_file: invalid_use_of_visible_for_testing_member
// Design-review harness for reading goals: the celebration (several frames
// of its animation and every variant), the adjust-goal wheel, the share
// card, the in-reader toast and the Stats history — on a phone with real
// safe areas and real shadows, light and dark.
//
//   flutter test tool/screenshots/goals_shots_test.dart
//
// Output lands in build/shots/goals/.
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
import 'package:kachaow_reader/core/widgets/ka_shell_glyphs.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/goals/celebration.dart';
import 'package:kachaow_reader/features/goals/celebration_screen.dart';
import 'package:kachaow_reader/features/goals/goal_toast.dart';
import 'package:kachaow_reader/features/goals/goal_wheel_picker.dart';
import 'package:kachaow_reader/features/goals/share_card.dart';
import 'package:kachaow_reader/features/stats/stats_screen.dart';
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

final _shotKey = GlobalKey();

Future<void> _snap(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary =
        _shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/goals/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _pumpFor(WidgetTester tester, int ms) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _phone = Size(390, 844);

/// Five days of reading ending today, today past a 20-minute goal.
Future<void> _seed(AppDatabase db) async {
  final stats = StatsRepository(db);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 9);
  const minutes = [12, 26, 31, 8, 24];
  for (var i = 0; i < minutes.length; i++) {
    final d = DateTime(today.year, today.month, today.day - (4 - i), 9);
    final id = await stats.startSession(bookId: 'b0', startedAt: d);
    await stats.updateSession(id, seconds: minutes[i] * 60, words: 4000);
  }
  await db
      .into(db.books)
      .insert(
        BooksCompanion.insert(
          id: 'b0',
          title: 'The Left Hand of Darkness',
          author: const Value('Ursula K. Le Guin'),
          format: 'epub',
          tokenCount: 1000,
          sentenceCount: 40,
          paragraphCount: 44,
          importedAt: DateTime(2026, 1, 1),
          currentToken: const Value(999),
        ),
      );
}

Celebration _celebration(CelebrationKind kind, {int streak = 5}) {
  final now = DateTime.now();
  return Celebration(
    kind: kind,
    dayKey: StatsRepository.dayKeyOf(now),
    at: now,
    minutes: 24,
    goalMinutes: 20,
    streak: streak,
    bookId: 'b0',
    bookTitle: 'The Left Hand of Darkness',
  );
}

Future<ProviderContainer> _boot(
  WidgetTester tester, {
  required KaThemeId theme,
  required Widget home,
  List<Celebration> history = const [],
}) async {
  debugDisableShadows = false;
  addTearDown(() => debugDisableShadows = true);
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: 47, bottom: 34);
  tester.view.viewPadding = const FakeViewPadding(top: 47, bottom: 34);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final ledger = CelebrationLedger(prefs);
  history.forEach(ledger.record);
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await tester.runAsync(() => _seed(db));
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(themeId: theme, dailyGoalMinutes: 20));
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
    await tester.pump(const Duration(seconds: 3));
    container.dispose();
    await db.close();
  });
  // Let the stream providers land.
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
  return container;
}

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      testWidgets('celebration frames', (tester) async {
        await _boot(
          tester,
          theme: theme,
          home: CelebrationScreen(
            celebration: _celebration(CelebrationKind.dailyGoal),
          ),
        );
        for (final (ms, label) in [
          (300, 'a'),
          (750, 'b'),
          (450, 'c'),
          (500, 'd'),
          (1400, 'e'),
        ]) {
          await _pumpFor(tester, ms);
          await _snap(tester, '${t}_01_goal_$label');
        }
        // Adjust goal: the inline wheel.
        await tester.tap(find.text('Adjust goal'));
        await _pumpFor(tester, 900);
        await tester.drag(find.byType(KaWheelPicker), const Offset(0, -92));
        await _pumpFor(tester, 900);
        await _snap(tester, '${t}_02_adjust_goal');
      });

      for (final (kind, streak, name) in [
        (CelebrationKind.streak, 7, '03_streak_7'),
        (CelebrationKind.streak, 30, '04_streak_30'),
        (CelebrationKind.streak, 100, '05_streak_100'),
        (CelebrationKind.bookFinished, 5, '06_book_finished'),
      ]) {
        testWidgets(name, (tester) async {
          await _boot(
            tester,
            theme: theme,
            home: CelebrationScreen(
              celebration: _celebration(kind, streak: streak),
            ),
          );
          await _pumpFor(tester, 1500);
          await _snap(tester, '${t}_${name}_burst');
          await _pumpFor(tester, 1500);
          await _snap(tester, '${t}_$name');
        });
      }

      testWidgets('share card', (tester) async {
        await _boot(tester, theme: theme, home: const SizedBox());
        final view = tester.view;
        for (final (kind, streak, book, name) in [
          (CelebrationKind.dailyGoal, 5, true, 'goal_book'),
          (CelebrationKind.dailyGoal, 5, false, 'goal'),
          (CelebrationKind.streak, 30, false, 'streak'),
          (CelebrationKind.bookFinished, 12, true, 'book'),
        ]) {
          final data = ShareCardData(
            kind: kind,
            glyph: kind == CelebrationKind.streak
                ? const ShellGlyphs(AppIconStyle.phosphor).flame
                : null,
            eyebrow: switch (kind) {
              CelebrationKind.dailyGoal => 'Daily goal',
              CelebrationKind.streak => 'Streak milestone',
              CelebrationKind.bookFinished => 'Book finished',
            },
            headline: switch (kind) {
              CelebrationKind.dailyGoal => 'Goal reached',
              CelebrationKind.streak => 'A month of reading',
              CelebrationKind.bookFinished => 'You finished it',
            },
            dateLabel: 'Dec 10',
            bookTitle: book ? 'The Left Hand of Darkness' : null,
            bookAuthor: book ? 'Ursula K. Le Guin' : null,
            stats: [
              if (kind == CelebrationKind.bookFinished)
                ('612', 'min with this book')
              else
                ('24', 'min today'),
              ('$streak', 'day streak'),
              ('20', 'min goal'),
            ],
          );
          await tester.runAsync(() async {
            final png = await renderShareCard(
              data,
              ka: KaTheme.forId(theme),
              view: view,
            );
            File('build/shots/goals/${t}_07_share_$name.png')
              ..createSync(recursive: true)
              ..writeAsBytesSync(png);
          });
        }
      });

      testWidgets('goal picker sheet', (tester) async {
        await _boot(
          tester,
          theme: theme,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showGoalPickerSheet(context, ref),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await _pumpFor(tester, 600);
        await _snap(tester, '${t}_08_picker_sheet');
      });

      testWidgets('toast', (tester) async {
        final ka = KaTheme.forId(theme);
        await _boot(
          tester,
          theme: theme,
          home: Scaffold(
            backgroundColor: ka.readerCanvas,
            body: Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(28, 120, 28, 0),
                  child: Text(
                    'It was a bright cold day in April, and the clocks were '
                    'striking thirteen. Winston Smith, his chin nuzzled into '
                    'his breast in an effort to escape the vile wind, slipped '
                    'quickly through the glass doors of Victory Mansions, '
                    'though not quickly enough to prevent a swirl of gritty '
                    'dust from entering along with him.',
                    style: TextStyle(
                      fontFamily: 'Literata',
                      fontSize: 19,
                      height: 1.6,
                      color: ka.readerInk,
                    ),
                  ),
                ),
                Positioned(
                  top: 55,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: GoalToast(
                      celebration: _celebration(CelebrationKind.dailyGoal),
                      onTap: () {},
                      onDismiss: () {},
                    ),
                  ),
                ),
                Positioned(
                  top: 130 + 200,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: GoalToast(
                      celebration: _celebration(
                        CelebrationKind.streak,
                        streak: 7,
                      ),
                      onTap: () {},
                      onDismiss: () {},
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
        await _pumpFor(tester, 1300);
        await _snap(tester, '${t}_09_toast');
      });

      testWidgets('stats history', (tester) async {
        final now = DateTime.now();
        Celebration at(int daysAgo, CelebrationKind k, {int streak = 0}) =>
            Celebration(
              kind: k,
              dayKey: StatsRepository.dayKeyOf(
                DateTime(now.year, now.month, now.day - daysAgo),
              ),
              at: DateTime(now.year, now.month, now.day - daysAgo, 21),
              minutes: 20 + daysAgo * 3,
              goalMinutes: 20,
              streak: streak,
              bookId: 'b0',
              bookTitle: 'The Left Hand of Darkness',
            );
        await _boot(
          tester,
          theme: theme,
          home: const StatsScreen(),
          history: [
            at(9, CelebrationKind.dailyGoal),
            at(7, CelebrationKind.bookFinished),
            at(3, CelebrationKind.dailyGoal),
            at(2, CelebrationKind.dailyGoal),
            at(0, CelebrationKind.dailyGoal),
            at(0, CelebrationKind.streak, streak: 7),
          ],
        );
        await _pumpFor(tester, 1200);
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
        await _pumpFor(tester, 800);
        await _snap(tester, '${t}_10_stats_history');
      });
    });
  }
}
