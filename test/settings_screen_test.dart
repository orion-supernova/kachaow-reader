import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('index lists categories, opens one, and updates a setting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          theme: buildThemeData(KaTheme.obsidian),
          home: Consumer(
            builder: (context, ref, _) {
              capturedRef = ref;
              return const SettingsScreen();
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The surface is a short index of categories, not one long form.
    expect(tester.takeException(), isNull);
    expect(find.text('Reading modes'), findsOneWidget);
    expect(find.text('Readability'), findsOneWidget);
    expect(find.text('Wellbeing'), findsOneWidget);

    // Open Readability and toggle bionic reading via its actual Switch,
    // verifying the write reaches the settings notifier.
    await tester.tap(find.text('Readability'));
    await tester.pumpAndSettle();
    expect(find.text('Bionic reading'), findsOneWidget);

    final row = find.ancestor(
      of: find.text('Bionic reading'),
      matching: find.byType(Row),
    );
    final bionicSwitch = find.descendant(
      of: row,
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(bionicSwitch.first);
    await tester.pumpAndSettle();
    final before = capturedRef.read(settingsProvider).bionicEnabled;
    await tester.tap(bionicSwitch.first);
    await tester.pump();
    expect(capturedRef.read(settingsProvider).bionicEnabled, !before);

    // Let the debounced undo toast arm, appear, and auto-dismiss so no
    // timers remain pending at teardown.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
