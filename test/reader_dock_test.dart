import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/home_tab.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/goals/goal_notifications.dart'
    show rootNavigatorKey;
import 'package:kachaow_reader/features/player/mini_player.dart';
import 'package:kachaow_reader/features/player/reader_dock.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book _book() => Book(
  id: 'b1',
  title: 'The Left Hand of Darkness',
  author: 'Ursula K. Le Guin',
  format: 'epub',
  coverSeed: 1,
  tokenCount: 1000,
  sentenceCount: 50,
  paragraphCount: 10,
  currentToken: 420,
  importedAt: DateTime(2026),
  qualityJson: '{}',
);

Future<void> _pump(
  WidgetTester tester, {
  required Widget home,
  bool host = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  container
      .read(settingsProvider.notifier)
      .update((s) => s.copyWith(readingMode: ReaderMode.audio));
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: host ? rootNavigatorKey : null,
        navigatorObservers: host ? [ReaderDock.instance.rootObserver] : [],
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: host
              ? ReaderDockHost(
                  readerBuilder: (b) => Scaffold(
                    body: Center(
                      child: Builder(
                        builder: (context) => TextButton(
                          onPressed: ReaderDock.instance.minimize,
                          child: Text('reading ${b.title}'),
                        ),
                      ),
                    ),
                  ),
                  child: child!,
                )
              : child!,
        ),
        home: home,
      ),
    ),
  );
  addTearDown(() async {
    ReaderDock.instance.debugShowMinimized(null);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    container.dispose();
    await db.close();
  });
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _frames(WidgetTester tester, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('the mini-player floats over the tabs while a book is '
      'minimized, and the tabs make room for it', (tester) async {
    await _pump(tester, home: const HomeShell());
    expect(find.byType(MiniPlayer), findsNothing);
    final ctx = tester.element(find.byType(IndexedStack));
    final before = HomeShellScope.bottomInsetOf(ctx);

    ReaderDock.instance.debugShowMinimized(_book());
    await _frames(tester);
    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.text('The Left Hand of Darkness'), findsOneWidget);
    expect(
      HomeShellScope.bottomInsetOf(tester.element(find.byType(IndexedStack))),
      before + MiniPlayer.clearance,
    );
    // Listen mode: transport and stop are labelled for screen readers.
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(find.byTooltip('Back 15 seconds'), findsOneWidget);
    expect(find.byTooltip('Stop listening'), findsOneWidget);

    ReaderDock.instance.debugShowMinimized(null);
    await _frames(tester);
    expect(find.byType(MiniPlayer), findsNothing);
  });

  testWidgets('stop calls back; the capsule opens the player', (tester) async {
    var stopped = 0;
    var expanded = 0;
    await _pump(
      tester,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomCenter,
          child: MiniPlayer(
            book: _book(),
            session: null,
            onExpand: () => expanded++,
            onStop: () => stopped++,
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Stop listening'));
    await tester.tap(find.text('The Left Hand of Darkness'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(stopped, 1);
    expect(expanded, 1);
  });

  testWidgets('the dock opens, minimizes, expands and closes a book', (
    tester,
  ) async {
    await _pump(
      tester,
      home: const Scaffold(body: Text('library')),
      host: true,
    );
    final dock = ReaderDock.instance;
    expect(dock.attached, isTrue);

    expect(dock.open(_book()), isTrue);
    await _frames(tester);
    expect(dock.state, ReaderDockState.expanded);
    expect(find.text('reading The Left Hand of Darkness'), findsOneWidget);

    // Minimize: the page stays mounted but leaves the screen.
    await tester.tap(find.text('reading The Left Hand of Darkness'));
    await _frames(tester);
    expect(dock.state, ReaderDockState.minimized);
    expect(dock.showsMiniPlayer, isTrue);
    expect(find.text('reading The Left Hand of Darkness'), findsNothing);
    expect(
      find.text('reading The Left Hand of Darkness', skipOffstage: false),
      findsOneWidget,
    );

    // Opening the same book again expands it.
    dock.open(_book());
    await _frames(tester);
    expect(dock.state, ReaderDockState.expanded);
    expect(find.text('reading The Left Hand of Darkness'), findsOneWidget);

    // The system back reaches the docked page and closes it.
    await tester.binding.handlePopRoute();
    await _frames(tester, 14);
    expect(dock.state, ReaderDockState.idle);
    expect(dock.book, isNull);
    expect(find.text('library'), findsOneWidget);
  });

  testWidgets('a book closed from the reader opens again (Continue after exit)', (
    tester,
  ) async {
    var taps = 0;
    await _pump(
      tester,
      home: Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => taps++,
            child: const Text('library'),
          ),
        ),
      ),
      host: true,
    );
    final dock = ReaderDock.instance;
    for (var round = 1; round <= 3; round++) {
      expect(dock.open(_book()), isTrue);
      await _frames(tester);
      expect(dock.state, ReaderDockState.expanded, reason: 'round $round');
      expect(
        find.text('reading The Left Hand of Darkness'),
        findsOneWidget,
        reason: 'round $round: the reader shows',
      );
      // Exit the reader (its close/back).
      await tester.binding.handlePopRoute();
      await _frames(tester, 14);
      expect(dock.state, ReaderDockState.idle, reason: 'round $round');
      expect(tester.takeException(), isNull, reason: 'round $round');
      // The library under it still takes taps.
      await tester.tap(find.text('library'));
      await tester.pump();
      expect(taps, round, reason: 'round $round: library responds');
    }
  });
}
