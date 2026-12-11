import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/reader/line_guide.dart';
import 'package:kachaow_reader/features/reader/line_guide_controls.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

/// The controls over a local copy of the settings, as both hosts use them.
Future<ValueNotifier<AppSettings>> _pump(
  WidgetTester tester,
  AppSettings initial,
) async {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final settings = ValueNotifier(initial);
  addTearDown(settings.dispose);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildThemeData(KaTheme.atelier),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: settings,
            builder: (context, s, _) => LineGuideControls(
              settings: s,
              onChanged: (f, {burst = false}) => settings.value = f(s),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return settings;
}

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('style tiles and swatches change the guide and its preview', (
    tester,
  ) async {
    final settings = await _pump(
      tester,
      const AppSettings().copyWith(lineGuideEnabled: true),
    );
    expect(find.text(l10n.lg3Color), findsNothing, reason: 'dim has no tint');
    await tester.tap(find.text(l10n.lg3StyleTint));
    await tester.pumpAndSettle();
    expect(settings.value.lineGuideStyle, LineGuideStyle.tint);
    expect(
      tester.widget<LineGuideVeil>(find.byType(LineGuideVeil)).look.style,
      LineGuideStyle.tint,
    );
    expect(find.text(l10n.lg3Color), findsOneWidget);
    await tester.tap(find.byTooltip(l10n.lg3TintBlue));
    await tester.pump();
    expect(settings.value.lineGuideTint, LineGuideTint.blue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap below the band in the preview moves it down', (
    tester,
  ) async {
    await _pump(
      tester,
      const AppSettings().copyWith(lineGuideEnabled: true, lineGuideLines: 1),
    );
    final veil = find.byType(LineGuideVeil);
    final before = tester.widget<LineGuideVeil>(veil).bandTop;
    final box = tester.getRect(find.byType(LineGuidePreview));
    await tester.tapAt(Offset(box.center.dx, box.top + before + 90));
    await tester.pump();
    expect(tester.widget<LineGuideVeil>(veil).bandTop, greaterThan(before));
  });

  testWidgets('auto-advance shows a pace control and walks the preview', (
    tester,
  ) async {
    final settings = await _pump(
      tester,
      const AppSettings().copyWith(
        lineGuideEnabled: true,
        lineGuideLines: 1,
        lineGuideAutoPace: true,
      ),
    );
    expect(find.text(l10n.lg3PaceOwn), findsOneWidget);
    await tester.tap(find.text(l10n.lg3PaceOwn));
    await tester.pump();
    expect(settings.value.lineGuidePaceWpm, greaterThan(0));
    final veil = find.byType(LineGuideVeil);
    final before = tester.widget<LineGuideVeil>(veil).bandTop;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<LineGuideVeil>(veil).bandTop, isNot(before));
    // Off again: the timer stops with the widget.
    settings.value = settings.value.copyWith(lineGuideAutoPace: false);
    await tester.pump();
  });

  testWidgets('more options open the advanced settings', (tester) async {
    final settings = await _pump(
      tester,
      const AppSettings().copyWith(lineGuideEnabled: true),
    );
    expect(find.text(l10n.lg3SoftEdges), findsNothing);
    await tester.tap(find.text(l10n.lg3More));
    await tester.pumpAndSettle();
    expect(find.text(l10n.lg3SoftEdges), findsOneWidget);
    await tester.tap(find.text(l10n.lg3NewPageSame));
    await tester.pump();
    expect(settings.value.lineGuideNewPage, LineGuideNewPage.samePlace);
    expect(find.text(l10n.lg3Hints), findsOneWidget);
  });

  testWidgets('background dimming levels set the veil; strength is for '
      'the other styles', (tester) async {
    final settings = await _pump(
      tester,
      const AppSettings().copyWith(lineGuideEnabled: true),
    );
    expect(find.text(l10n.lgmDimming), findsOneWidget);
    // The dim style is all dimming: no separate strength slider.
    expect(find.text(l10n.lg3Strength), findsNothing);
    await tester.tap(find.text(l10n.lgmDimLow));
    await tester.pumpAndSettle();
    expect(settings.value.lineGuideDimming, LineGuideDimming.low);
    expect(
      tester.widget<LineGuideVeil>(find.byType(LineGuideVeil)).look.dimming,
      lineGuideDimmingAlpha(LineGuideDimming.low),
    );
    await tester.tap(find.text(l10n.lg3StyleTint));
    await tester.pumpAndSettle();
    expect(find.text(l10n.lg3Strength), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
