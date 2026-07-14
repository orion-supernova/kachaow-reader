import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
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
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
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
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Wellbeing'), findsOneWidget);

    // Open Appearance (readability now lives there as a labelled group) and
    // toggle bionic reading via its actual Switch, verifying the write
    // reaches the settings notifier.
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('READABILITY'), findsOneWidget);
    await tester.ensureVisible(find.text('Bionic reading'));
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

  testWidgets('renders in Turkish when the locale is tr', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          locale: const Locale('tr'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.obsidian),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ayarlar'), findsOneWidget);
    // The wellbeing category uses the user-approved natural translation.
    expect(find.text('Denge'), findsOneWidget);
    expect(find.text('İyilik hali'), findsNothing);
  });
}
