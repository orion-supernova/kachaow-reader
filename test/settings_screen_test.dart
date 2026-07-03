import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('renders every section and updates a setting live', (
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

    // The top of the configuration surface builds without layout errors.
    expect(tester.takeException(), isNull);
    expect(find.text('READING SPEED'), findsOneWidget); // titles uppercased
    expect(find.text('Target speed'), findsOneWidget);

    final listFinder = find.byType(Scrollable).first;

    // Toggle bionic reading via its actual Switch, verifying the write
    // reaches the settings notifier.
    await tester.scrollUntilVisible(
      find.text('Bionic reading'),
      200,
      scrollable: listFinder,
    );
    final row = find.ancestor(
      of: find.text('Bionic reading'),
      matching: find.byType(Row),
    );
    final bionicSwitch = find.descendant(
      of: row,
      matching: find.byType(Switch),
    );
    // Bring the switch fully into the viewport so the tap can't land at a
    // clipped edge and miss.
    await tester.ensureVisible(bionicSwitch.first);
    await tester.pumpAndSettle();
    final before = capturedRef.read(settingsProvider).bionicEnabled;
    await tester.tap(bionicSwitch.first);
    await tester.pump();
    expect(capturedRef.read(settingsProvider).bionicEnabled, !before);

    // Scroll on through the rest of the surface — no section overflows.
    await tester.scrollUntilVisible(
      find.text('WELLBEING'),
      300,
      scrollable: listFinder,
    );
    expect(tester.takeException(), isNull);
  });
}
