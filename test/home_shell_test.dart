import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/nav/home_tab.dart';
import 'package:kachaow_reader/core/nav/ka_nav_bar.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/library/library_screen.dart';
import 'package:kachaow_reader/features/stats/streak_badge.dart';
import 'package:kachaow_reader/home_shell.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pumps the home shell over an in-memory library holding one half-read
/// book, at [size]. Returns the provider container.
Future<ProviderContainer> _pumpShell(
  WidgetTester tester, {
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());

  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await db.close();
  });

  await container
      .read(libraryRepositoryProvider)
      .insertBook(
        BooksCompanion.insert(
          id: 'b1',
          title: 'Half-read Book',
          format: 'epub',
          tokenCount: 1001,
          sentenceCount: 40,
          paragraphCount: 10,
          importedAt: DateTime(2026),
          currentToken: const Value(420),
          lastOpenedAt: Value(DateTime(2026, 3, 2)),
        ),
      );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: const HomeShell(),
      ),
    ),
  );
  // Let the drift streams deliver and the grid's entrance play out.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return container;
}

/// Unmounts the tree so no stream subscriptions or timers outlive the test.
Future<void> _teardown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('phone: the tab bar switches between Library, Stats, Settings', (
    tester,
  ) async {
    final container = await _pumpShell(tester, size: const Size(390, 844));
    expect(tester.takeException(), isNull);
    expect(find.byType(KaNavBar), findsOneWidget);

    // Library is home, and offers the half-read book as a resume hero.
    expect(container.read(homeTabProvider), HomeTab.library);
    // The "You left off here" spread (its labels set in small capitals).
    expect(find.text('YOU LEFT OFF HERE'), findsOneWidget);
    expect(find.text('42% READ'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(KaNavBar),
        matching: find.bySemanticsLabel('Stats'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(homeTabProvider), HomeTab.stats);
    expect(find.text('Your reading'), findsOneWidget);
    expect(find.text('CONTINUE READING'), findsNothing); // offstage

    await tester.tap(
      find.descendant(
        of: find.byType(KaNavBar),
        matching: find.bySemanticsLabel('Settings'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(homeTabProvider), HomeTab.settings);
    expect(find.text('Goals & wellbeing'), findsOneWidget);
    // A top-level tab has nowhere to go back to.
    expect(find.byTooltip('Back'), findsNothing);

    // Back to the library: its state (the hero) is still there.
    await tester.tap(
      find.descendant(
        of: find.byType(KaNavBar),
        matching: find.bySemanticsLabel('Library'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('YOU LEFT OFF HERE'), findsOneWidget);

    // The streak badge in the library header jumps to the Stats tab.
    await tester.tap(find.byType(StreakBadge));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(homeTabProvider), HomeTab.stats);

    expect(tester.takeException(), isNull);
    await _teardown(tester);
  });

  testWidgets('desktop: the sidebar lists Stats and Settings, no tab bar', (
    tester,
  ) async {
    final container = await _pumpShell(tester, size: const Size(1200, 800));
    expect(tester.takeException(), isNull);
    expect(find.byType(KaNavBar), findsNothing);
    expect(find.byType(LibrarySidebar), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(homeTabProvider), HomeTab.settings);
    expect(find.text('Goals & wellbeing'), findsOneWidget);

    await tester.tap(find.text('Stats'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(container.read(homeTabProvider), HomeTab.stats);

    expect(tester.takeException(), isNull);
    await _teardown(tester);
  });

  testWidgets('the selected collection chip offers a visible manage menu', (
    tester,
  ) async {
    final container = await _pumpShell(tester, size: const Size(390, 844));
    await container.read(libraryRepositoryProvider).createCollection('Poetry');
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Unselected: no manage button yet. Select it and "⋯" appears.
    expect(find.byTooltip('Manage Poetry'), findsNothing);
    // Collections are set as words in small capitals.
    await tester.tap(find.text('POETRY'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Manage Poetry'), findsOneWidget);

    await tester.tap(find.byTooltip('Manage Poetry'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Rename'), findsOneWidget);
    expect(find.text('Delete collection'), findsOneWidget);

    // Dismiss the menu.
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
    await _teardown(tester);
  });

  group('library view preferences persist', () {
    test('sort order survives a restart', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final first = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      expect(first.read(librarySortProvider), LibrarySort.lastRead);
      first.read(librarySortProvider.notifier).set(LibrarySort.titleAZ);
      first.dispose();

      final second = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(second.dispose);
      expect(second.read(librarySortProvider), LibrarySort.titleAZ);
    });

    test('an unknown stored sort falls back to the default', () async {
      SharedPreferences.setMockInitialValues({kLibrarySortPrefKey: 'nope'});
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(c.dispose);
      expect(c.read(librarySortProvider), LibrarySort.lastRead);
    });

    test(
      'the collection filter survives a restart and can be cleared',
      () async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();

        final first = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        );
        first.read(selectedCollectionProvider.notifier).select('c1');
        first.dispose();

        final second = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        );
        addTearDown(second.dispose);
        expect(second.read(selectedCollectionProvider), 'c1');
        second.read(selectedCollectionProvider.notifier).select(null);
        expect(prefs.getString(kSelectedCollectionPrefKey), isNull);
      },
    );
  });
}
