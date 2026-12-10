import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/previews/preview_demos.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

void main() {
  testWidgets('Find your speed: tapping after the demo ends plays it again', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        home: Scaffold(
          body: SingleChildScrollView(
            child: SpeedDemo(
              // Fast, so a full run is short.
              settings: const AppSettings(targetWpm: 1000),
              onUse: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(); // post-frame autoplay
    expect(find.text('Tap to pause'), findsOneWidget);

    // Run to the end: it stops by itself.
    for (
      var i = 0;
      i < 600 && find.text('Tap to pause').evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Tap to play'), findsOneWidget);

    // Tap: it starts over and keeps playing.
    await tester.tap(find.text('Tap to play'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tap to pause'), findsOneWidget);
  });
}
