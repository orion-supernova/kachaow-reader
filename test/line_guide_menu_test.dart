import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/repositories/settings_repository.dart';
import 'package:kachaow_reader/features/reader/line_guide.dart';
import 'package:kachaow_reader/features/reader/line_guide_menu.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

/// A reader-like host: the title line (which shows "Line Guide: On" while
/// the guide is on) over a page, wired to the real settings provider and
/// SharedPreferences.
Future<({ProviderContainer container, SharedPreferences prefs})> _pump(
  WidgetTester tester, {
  AppSettings initial = const AppSettings(lineGuideEnabled: true),
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({'app_settings': initial.encode()});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final on = ref.watch(
                settingsProvider.select((s) => s.lineGuideEnabled),
              );
              return Align(
                alignment: Alignment.topCenter,
                child: ReaderTitleLine(
                  title: 'A Book',
                  chapter: 'One',
                  onLineGuide: on
                      ? (anchor) => showLineGuideMenu(context, anchor: anchor)
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, prefs: prefs);
}

AppSettings _stored(SharedPreferences prefs) =>
    SettingsRepository(prefs).load();

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(find.byType(LineGuideStatusLabel));
  await tester.pumpAndSettle();
  expect(find.byType(LineGuideMenuCard), findsOneWidget);
}

void main() {
  group('dimming setting', () {
    test('defaults to Medium, the guide’s long-standing look', () {
      const s = AppSettings();
      expect(s.lineGuideDimming, LineGuideDimming.medium);
      expect(lineGuideDimmingAlpha(s.lineGuideDimming), s.lineGuideDim);
    });

    test('round-trips through the stored blob', () {
      for (final level in LineGuideDimming.values) {
        final s = const AppSettings().copyWith(lineGuideDimming: level);
        expect(AppSettings.decode(s.encode()).lineGuideDimming, level);
      }
    });

    test('an older blob keeps the look it had', () {
      AppSettings from(Map<String, Object?> json) => AppSettings.fromJson({
        'schemaVersion': kSettingsSchemaVersion,
        ...json,
      });
      // Strength slider near each level → that level.
      expect(
        from({'lineGuideDim': 0.8}).lineGuideDimming,
        LineGuideDimming.high,
      );
      expect(
        from({'lineGuideDim': 0.55}).lineGuideDimming,
        LineGuideDimming.medium,
      );
      expect(
        from({'lineGuideDim': 0.25}).lineGuideDimming,
        LineGuideDimming.low,
      );
      // Tint and underline never dimmed the page.
      expect(
        from({'lineGuideStyle': 'tint', 'lineGuideDim': 0.8}).lineGuideDimming,
        LineGuideDimming.none,
      );
      // Nothing about the guide stored → the default.
      expect(from({}).lineGuideDimming, LineGuideDimming.medium);
      // A stored level wins; an unknown one falls back.
      expect(
        from({'lineGuideDimming': 'low', 'lineGuideDim': 0.8}).lineGuideDimming,
        LineGuideDimming.low,
      );
    });

    test('the veil follows the level', () {
      final ka = KaTheme.atelier;
      double veil(LineGuideDimming d) => LineGuideLook.of(
        const AppSettings().copyWith(lineGuideDimming: d),
        ka,
      ).dimming;
      expect(
        veil(LineGuideDimming.high),
        greaterThan(veil(LineGuideDimming.medium)),
      );
      expect(
        veil(LineGuideDimming.medium),
        greaterThan(veil(LineGuideDimming.low)),
      );
      expect(veil(LineGuideDimming.none), 0);
    });
  });

  group('Line Guide menu', () {
    testWidgets('the top line reads "Line Guide: On" only while it is on', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(find.byType(LineGuideStatusLabel), findsOneWidget);
      expect(
        find.textContaining(_l10n.lgmStatusLabel, findRichText: true),
        findsOneWidget,
      );
      h.container
          .read(settingsProvider.notifier)
          .update((x) => x.copyWith(lineGuideEnabled: false));
      await tester.pumpAndSettle();
      expect(find.byType(LineGuideStatusLabel), findsNothing);
    });

    testWidgets('shows the header, the four levels and Turn Off', (
      tester,
    ) async {
      await _pump(tester);
      await _openMenu(tester);
      final card = find.byType(LineGuideMenuCard);
      for (final text in [
        _l10n.lgmTitle,
        _l10n.lgmDimming,
        _l10n.lgmDimHigh,
        _l10n.lgmDimMedium,
        _l10n.lgmDimLow,
        _l10n.lgmDimNone,
        _l10n.lgmTurnOff,
      ]) {
        expect(
          find.descendant(of: card, matching: find.text(text)),
          findsOneWidget,
          reason: text,
        );
      }
      expect(find.byTooltip(_l10n.lgmCollapse), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('choosing a level updates and persists the setting', (
      tester,
    ) async {
      final h = await _pump(tester);
      await _openMenu(tester);
      // The check sits on the current level (Medium).
      double checkOpacity(String label) => tester
          .widget<AnimatedOpacity>(
            find
                .descendant(
                  of: find.ancestor(
                    of: find.text(label),
                    matching: find.byType(Row),
                  ),
                  matching: find.byType(AnimatedOpacity),
                )
                .first,
          )
          .opacity;
      expect(checkOpacity(_l10n.lgmDimMedium), 1);
      expect(checkOpacity(_l10n.lgmDimHigh), 0);

      await tester.tap(find.text(_l10n.lgmDimHigh));
      await tester.pumpAndSettle();
      expect(
        h.container.read(settingsProvider).lineGuideDimming,
        LineGuideDimming.high,
      );
      expect(_stored(h.prefs).lineGuideDimming, LineGuideDimming.high);
      // The menu stays open and the check moves.
      expect(find.byType(LineGuideMenuCard), findsOneWidget);
      expect(checkOpacity(_l10n.lgmDimHigh), 1);
      expect(checkOpacity(_l10n.lgmDimMedium), 0);

      await tester.tap(find.text(_l10n.lgmDimNone));
      await tester.pumpAndSettle();
      expect(_stored(h.prefs).lineGuideDimming, LineGuideDimming.none);
      // The guide itself stays on.
      expect(_stored(h.prefs).lineGuideEnabled, isTrue);

      // The chevron folds the menu away.
      await tester.tap(find.byTooltip(_l10n.lgmCollapse));
      await tester.pumpAndSettle();
      expect(find.byType(LineGuideMenuCard), findsNothing);
    });

    testWidgets('Turn Off Line Guide disables the guide and closes', (
      tester,
    ) async {
      final h = await _pump(tester);
      await _openMenu(tester);
      await tester.tap(find.text(_l10n.lgmTurnOff));
      await tester.pumpAndSettle();
      expect(h.container.read(settingsProvider).lineGuideEnabled, isFalse);
      expect(_stored(h.prefs).lineGuideEnabled, isFalse);
      expect(find.byType(LineGuideMenuCard), findsNothing);
      expect(find.byType(LineGuideStatusLabel), findsNothing);
    });

    testWidgets('opens and closes at once with reduced motion', (tester) async {
      final h = await _pump(tester, reduceMotion: true);
      await tester.tap(find.byType(LineGuideStatusLabel));
      await tester.pump();
      expect(find.byType(LineGuideMenuCard), findsOneWidget);
      await tester.tap(find.text(_l10n.lgmDimLow));
      await tester.pump();
      expect(
        h.container.read(settingsProvider).lineGuideDimming,
        LineGuideDimming.low,
      );
      await tester.tap(find.byTooltip(_l10n.lgmCollapse));
      await tester.pump();
      await tester.pump();
      expect(find.byType(LineGuideMenuCard), findsNothing);
    });

    testWidgets('reads naturally in Turkish', (tester) async {
      final tr = lookupAppLocalizations(const Locale('tr'));
      expect(tr.lgmStatusLabel, 'Satır kılavuzu:');
      expect(tr.lgmStatusOn, 'Açık');
      expect(tr.lgmDimming, 'Arka plan karartma');
      expect(tr.lgmTurnOff, 'Satır kılavuzunu kapat');
      expect(tr.rdAutoWarm, 'Gün batımından sonra sıcak renklere geç');
    });
  });

  testWidgets('the veil eases to a new dimming level', (tester) async {
    Widget veil(LineGuideDimming d) => MediaQuery(
      data: const MediaQueryData(),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LineGuideVeil(
          bandTop: 100,
          bandHeight: 30,
          look: LineGuideLook.of(
            const AppSettings().copyWith(lineGuideDimming: d),
            KaTheme.atelier,
          ),
        ),
      ),
    );
    double painted() =>
        (tester.widget<CustomPaint>(find.byType(CustomPaint).first).painter!
                as LineGuidePainter)
            .look
            .dimming;
    await tester.pumpWidget(veil(LineGuideDimming.low));
    expect(painted(), lineGuideDimmingAlpha(LineGuideDimming.low));
    await tester.pumpWidget(veil(LineGuideDimming.high));
    await tester.pump(const Duration(milliseconds: 80));
    final mid = painted();
    expect(mid, greaterThan(lineGuideDimmingAlpha(LineGuideDimming.low)));
    expect(mid, lessThan(lineGuideDimmingAlpha(LineGuideDimming.high)));
    await tester.pumpAndSettle();
    expect(painted(), lineGuideDimmingAlpha(LineGuideDimming.high));
  });
}
