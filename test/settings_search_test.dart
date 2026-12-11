import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/settings/settings_search.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        home: const SettingsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FocusNode _searchFocus(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).first).focusNode!;

void main() {
  group('SettingsSearchController', () {
    test('trailing button clears text first, then closes', () {
      final c = SettingsSearchController();
      addTearDown(c.dispose);
      c.text.text = 'warm';
      expect(c.isActive, isTrue);
      expect(c.query, 'warm');

      c.clearOrClose();
      expect(c.text.text, isEmpty);

      // Nothing focused and nothing typed: no longer searching.
      expect(c.isActive, isFalse);
      c.clearOrClose();
      expect(c.text.text, isEmpty);
    });

    test('close drops the query; dismissKeyboard keeps it', () {
      final c = SettingsSearchController();
      addTearDown(c.dispose);
      c.text.text = '  pause ';
      expect(c.query, 'pause');
      c.dismissKeyboard();
      expect(c.text.text, '  pause ');
      c.close();
      expect(c.text.text, isEmpty);
      expect(c.isActive, isFalse);
    });

    test('notifies on text changes', () {
      final c = SettingsSearchController();
      addTearDown(c.dispose);
      var n = 0;
      c.addListener(() => n++);
      c.text.text = 'a';
      expect(n, greaterThan(0));
    });
  });

  group('Settings search field', () {
    testWidgets('tap outside drops the keyboard but keeps results', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      expect(_searchFocus(tester).hasFocus, isTrue);

      await tester.enterText(find.byType(TextField).first, 'common');
      await tester.pumpAndSettle();
      expect(find.text('Common words'), findsOneWidget);

      // Tap the large title, well away from the field.
      await tester.tapAt(const Offset(450, 1500));
      await tester.pumpAndSettle();
      expect(_searchFocus(tester).hasFocus, isFalse);
      expect(find.text('Common words'), findsOneWidget);
    });

    testWidgets('dragging the page drops the keyboard', (tester) async {
      await _pump(tester);
      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      expect(_searchFocus(tester).hasFocus, isTrue);
      await tester.drag(find.text('Display'), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(_searchFocus(tester).hasFocus, isFalse);
    });

    testWidgets('Material: one close button clears, then closes', (
      tester,
    ) async {
      await _pump(tester);
      final close = find.byKey(const ValueKey('settings-search-close'));
      expect(close, findsNothing);

      await tester.tap(find.byType(TextField).first);
      await tester.pump();
      // Focused but empty: the close button is already there.
      expect(close, findsOneWidget);

      await tester.enterText(find.byType(TextField).first, 'common');
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text('Common words'), findsNothing);
      expect(_searchFocus(tester).hasFocus, isTrue, reason: 'still typing');

      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(_searchFocus(tester).hasFocus, isFalse);
      expect(close, findsNothing);
    });

    testWidgets('iOS: Cancel clears and closes in one tap', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await _pump(tester);
        final cancel = find.byKey(const ValueKey('settings-search-cancel'));
        expect(cancel, findsNothing);

        await tester.tap(find.byType(TextField).first);
        await tester.pump();
        await tester.enterText(find.byType(TextField).first, 'common');
        await tester.pumpAndSettle();
        expect(cancel, findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-search-clear')),
          findsOneWidget,
        );

        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(_searchFocus(tester).hasFocus, isFalse);
        expect(find.text('Common words'), findsNothing);
        expect(cancel, findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });
}
