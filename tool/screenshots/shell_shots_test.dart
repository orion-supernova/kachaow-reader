// Design-review harness for the app shell: the floating tab bar, every
// Settings page, Stats (empty and with history), dialogs and toasts, on a
// phone and a desktop window, in Atelier (light) and Obsidian (dark).
//
//   flutter test tool/screenshots/shell_shots_test.dart
//
// Output lands in build/shots/shell_<theme>_<surface>.png.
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
import 'package:kachaow_reader/core/nav/home_tab.dart';
import 'package:kachaow_reader/core/nav/ka_route.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/theme/ka_toast.dart';
import 'package:kachaow_reader/core/widgets/ka_dialog.dart';
import 'package:kachaow_reader/core/widgets/ka_input_dialog.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/settings/voice_settings_screen.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Device voices without the platform channel.
class _FakeTts extends TtsService {
  @override
  Future<List<TtsVoice>> getVoices({String? language}) async => [
    TtsVoice(
      id: 'v1',
      name: 'Ava',
      language: 'en',
      locale: 'en-US',
      quality: 'premium',
    ),
    TtsVoice(
      id: 'v2',
      name: 'Daniel',
      language: 'en',
      locale: 'en-GB',
      quality: 'enhanced',
    ),
    TtsVoice(id: 'v3', name: 'Samantha', language: 'en', locale: 'en-US'),
  ];

  @override
  Future<bool> stop() async => true;
}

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
    final out = File('build/shots/shell_$name.png')
      ..createSync(recursive: true);
    out.writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _settle(WidgetTester tester, [int frames = 14]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Seeds three weeks of sessions: a six-day streak up to today (today
/// short of the goal), a gap, and older reading, across two books.
Future<void> _seedSessions(ProviderContainer c) async {
  final repo = c.read(statsRepositoryProvider);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 9);
  const minutes = [
    9,
    22,
    18,
    31,
    16,
    24,
    0,
    0,
    12,
    27,
    0,
    19,
    8,
    35,
    14,
    0,
    21,
    17,
    26,
    11,
  ];
  for (final (i, m) in minutes.indexed) {
    if (m == 0) continue;
    final id = await repo.startSession(
      bookId: i.isEven ? 'b0' : 'b1',
      startedAt: today.subtract(Duration(days: i)),
    );
    await repo.updateSession(id, seconds: m * 60, words: m * 265);
  }
}

Future<(ProviderContainer, AppDatabase)> _boot(
  WidgetTester tester, {
  required Size size,
  required KaThemeId theme,
  bool sessions = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
      ttsServiceProvider.overrideWithValue(_FakeTts()),
    ],
  );
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(themeId: theme));
  final repo = container.read(libraryRepositoryProvider);
  const titles = [
    ('The Left Hand of Darkness', 'Ursula K. Le Guin', 'epub', 0.42),
    ('Meditations', 'Marcus Aurelius', 'pdf', 0.08),
    ('A Wizard of Earthsea', 'Ursula K. Le Guin', 'epub', 1.0),
    ('Thinking, Fast and Slow', 'Daniel Kahneman', 'epub', 0.0),
    ('Notes on Design', null, 'md', 0.63),
    ('The Name of the Rose', 'Umberto Eco', 'mobi', 0.0),
  ];
  for (final (i, (t, a, f, p)) in titles.indexed) {
    await repo.insertBook(
      BooksCompanion.insert(
        id: 'b$i',
        title: t,
        author: a == null ? const Value.absent() : Value(a),
        format: f,
        tokenCount: 1000,
        sentenceCount: 40,
        paragraphCount: 44,
        importedAt: DateTime(2026, 1, i + 1),
        currentToken: Value((1000 * p).round()),
        lastOpenedAt: p > 0
            ? Value(DateTime(2026, 3, 2 + i))
            : const Value(null),
      ),
    );
  }
  if (sessions) await _seedSessions(container);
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
          scrollBehavior: const KaScrollBehavior(),
          builder: (context, child) => AppIconScope(
            icons: AppIconSet(container.read(settingsProvider).iconStyle),
            child: child!,
          ),
          home: const HomeShell(),
        ),
      ),
    ),
  );
  addTearDown(() async {
    KaToast.dismiss();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await _settle(tester);
  return (container, db);
}

NavigatorState _nav(WidgetTester tester) =>
    tester.state<NavigatorState>(find.byType(Navigator).first);

const _phone = Size(390, 844);
const _desktop = Size(1280, 820);

void main() {
  setUpAll(_loadFonts);

  for (final theme in [KaThemeId.atelier, KaThemeId.obsidian]) {
    final t = theme.name;
    group(t, () {
      for (final (device, size) in [('phone', _phone), ('desktop', _desktop)]) {
        testWidgets('$device tabs', (tester) async {
          final (c, _) = await _boot(tester, size: size, theme: theme);
          if (device == 'phone') await _snap(tester, '${t}_${device}_library');
          c.read(homeTabProvider.notifier).select(HomeTab.stats);
          await _settle(tester);
          await _snap(tester, '${t}_${device}_stats_empty');
          c.read(homeTabProvider.notifier).select(HomeTab.settings);
          await _settle(tester);
          await _snap(tester, '${t}_${device}_settings');
          if (device == 'phone') {
            // Scrolled: the compact bar frosts over the rows.
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, -260),
            );
            await _settle(tester, 6);
            await _snap(tester, '${t}_${device}_settings_scrolled');
          }
        });

        testWidgets('$device stats with history', (tester) async {
          final (c, _) = await _boot(
            tester,
            size: size,
            theme: theme,
            sessions: true,
          );
          c.read(homeTabProvider.notifier).select(HomeTab.stats);
          await _settle(tester, 16);
          await _snap(tester, '${t}_${device}_stats');
          if (device == 'phone') {
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, -700),
            );
            await _settle(tester, 8);
            await _snap(tester, '${t}_${device}_stats_lower');
          }
        });
      }

      for (final cat in SettingsCategory.values) {
        testWidgets('page ${cat.name}', (tester) async {
          await _boot(tester, size: _phone, theme: theme);
          unawaited(
            _nav(tester).push(
              KaPageRoute<void>(
                builder: (_) => SettingsCategoryScreen(category: cat),
              ),
            ),
          );
          await _settle(tester, 10);
          await _snap(tester, '${t}_phone_page_${cat.name}');
          if (cat == SettingsCategory.display ||
              cat == SettingsCategory.reading ||
              cat == SettingsCategory.pages) {
            await tester.drag(
              find.byType(CustomScrollView).last,
              const Offset(0, -620),
            );
            await _settle(tester, 8);
            await _snap(tester, '${t}_phone_page_${cat.name}_lower');
          }
        });
      }

      testWidgets('desktop page display', (tester) async {
        await _boot(tester, size: _desktop, theme: theme);
        unawaited(
          _nav(tester).push(
            KaPageRoute<void>(
              builder: (_) => const SettingsCategoryScreen(
                category: SettingsCategory.display,
              ),
            ),
          ),
        );
        await _settle(tester, 10);
        await _snap(tester, '${t}_desktop_page_display');
      });

      testWidgets('page voice', (tester) async {
        await _boot(tester, size: _phone, theme: theme);
        unawaited(
          _nav(tester).push(
            KaPageRoute<void>(builder: (_) => const VoiceSettingsScreen()),
          ),
        );
        await _settle(tester, 10);
        await _snap(tester, '${t}_phone_page_voice');
      });

      testWidgets('dialogs and toast', (tester) async {
        final (c, _) = await _boot(tester, size: _phone, theme: theme);
        c.read(homeTabProvider.notifier).select(HomeTab.settings);
        await _settle(tester);
        final ctx = tester.element(find.byType(SettingsScreen));
        final l10n = AppLocalizations.of(ctx)!;

        unawaited(
          showKaDialog(
            ctx,
            title: l10n.deleteVoiceTitle,
            message: l10n.deleteVoiceMessage,
            destructive: true,
          ),
        );
        await _settle(tester, 6);
        await _snap(tester, '${t}_phone_dialog');
        _nav(tester).pop();
        await _settle(tester, 6);

        unawaited(
          showKaInputDialog(
            ctx,
            title: l10n.statsDailyGoalTitle,
            initial: '15',
            hint: '5–120',
            confirmLabel: l10n.statsSetGoal,
          ),
        );
        await _settle(tester, 6);
        await _snap(tester, '${t}_phone_input_dialog');
        _nav(tester).pop();
        await _settle(tester, 6);

        KaToast.show(
          ctx,
          message: l10n.settingChanged,
          icon: ctx.icons.history,
          actionLabel: l10n.undo,
          duration: const Duration(seconds: 30),
          onAction: () {},
        );
        await _settle(tester, 6);
        await _snap(tester, '${t}_phone_toast');
        KaToast.dismiss();
        await _settle(tester, 3);
      });

      testWidgets('desktop dialog', (tester) async {
        final (c, _) = await _boot(tester, size: _desktop, theme: theme);
        c.read(homeTabProvider.notifier).select(HomeTab.settings);
        await _settle(tester);
        final ctx = tester.element(find.byType(SettingsScreen));
        final l10n = AppLocalizations.of(ctx)!;
        unawaited(
          showKaDialog(
            ctx,
            title: l10n.deleteVoiceTitle,
            message: l10n.deleteVoiceMessage,
            destructive: true,
          ),
        );
        await _settle(tester, 6);
        await _snap(tester, '${t}_desktop_dialog');
        _nav(tester).pop();
        await _settle(tester, 6);
      });
    });
  }
}
