// The founder's report: with the Line Guide on, the reader menu's
// "Satır kılavuzu" row showed only a switch, and nothing led to the
// guide's settings. Now, while it's on, the row opens up to show the
// dimming levels inline and a "More settings" link; the switch still only
// toggles.
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/reader/line_guide_controls.dart';
import 'package:kachaow_reader/features/reader/reader_sheets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<(ProviderContainer, BuildContext, SharedPreferences)> _pump(
  WidgetTester tester, {
  double width = 390,
  bool guideOn = false,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      appDatabaseProvider.overrideWithValue(db),
    ],
  );
  addTearDown(container.dispose);
  container
      .read(settingsProvider.notifier)
      .update(
        (s) => s.copyWith(
          readingMode: ReaderMode.normal,
          lineGuideEnabled: guideOn,
          lineGuideDimming: LineGuideDimming.medium,
        ),
      );
  late BuildContext ctx;
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              ctx = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );
  return (container, ctx, prefs);
}

void main() {
  late AppLocalizations l10n;
  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  final dimmer = find.byType(KaSegmented<LineGuideDimming>);

  for (final width in [390.0, 320.0]) {
    testWidgets('the inline controls show only while the guide is on; the '
        'switch only toggles; the level persists ($width dp)', (tester) async {
      final (c, ctx, prefs) = await _pump(tester, width: width);
      var moreOpened = 0;
      showReaderMenu(
        ctx,
        ReaderMenuActions(
          onContents: () {},
          onSearch: () {},
          onAppearance: () {},
          onToggleLineGuide: () => c
              .read(settingsProvider.notifier)
              .update((x) => x.copyWith(lineGuideEnabled: !x.lineGuideEnabled)),
          lineGuideOn: false,
          onLineGuideSettings: () => moreOpened++,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(l10n.readerLineGuide), findsOneWidget);
      expect(dimmer, findsNothing, reason: 'off: no inline controls');
      expect(find.text(l10n.lgmMoreSettings), findsNothing);

      // The switch turns it on in place: the sheet stays, the controls
      // grow in.
      await tester.tap(find.byType(KaSwitch));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).lineGuideEnabled, isTrue);
      expect(find.text(l10n.readerContents), findsOneWidget);
      expect(dimmer, findsOneWidget);
      expect(find.text(l10n.lgmMoreSettings), findsOneWidget);
      expect(moreOpened, 0, reason: 'the switch never opens settings');
      expect(tester.takeException(), isNull, reason: 'no overflow');

      // Pick a level: applied and saved.
      await tester.tap(find.text(l10n.lgmDimLow));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).lineGuideDimming, LineGuideDimming.low);
      expect(c.read(settingsProvider).lineGuideEnabled, isTrue);
      final reopened = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      );
      addTearDown(reopened.dispose);
      expect(
        reopened.read(settingsProvider).lineGuideDimming,
        LineGuideDimming.low,
        reason: 'persisted',
      );

      // Off again: the controls fold away.
      await tester.tap(find.byType(KaSwitch));
      await tester.pumpAndSettle();
      expect(c.read(settingsProvider).lineGuideEnabled, isFalse);
      expect(dimmer, findsNothing);
      expect(moreOpened, 0);
    });
  }

  testWidgets('"More settings" closes the menu and opens the full Line '
      'Guide settings, scrolled into view', (tester) async {
    final (c, ctx, _) = await _pump(tester, guideOn: true);
    final sheetHost = ctx;
    showReaderMenu(
      ctx,
      ReaderMenuActions(
        onContents: () {},
        onSearch: () {},
        onAppearance: () {},
        onToggleLineGuide: () {},
        lineGuideOn: true,
        onLineGuideSettings: () => showAppearanceSheet(
          sheetHost,
          readMode: true,
          focusLineGuide: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(dimmer, findsOneWidget);
    await tester.tap(find.text(l10n.lgmMoreSettings));
    await tester.pumpAndSettle();
    expect(find.text(l10n.readerContents), findsNothing, reason: 'menu shut');
    expect(find.byType(LineGuideControls), findsOneWidget);
    // On screen without any scrolling by hand.
    final controls = tester.getRect(find.byType(LineGuideControls));
    expect(controls.top, lessThan(844));
    expect(controls.top, greaterThanOrEqualTo(0));
    expect(c.read(settingsProvider).lineGuideEnabled, isTrue);
  });

  test('Turkish copy', () async {
    final tr = await AppLocalizations.delegate.load(const Locale('tr'));
    expect(tr.readerLineGuide, 'Satır kılavuzu');
    expect(tr.lgmMoreSettings, 'Diğer ayarlar');
    expect(
      [tr.lgmDimHigh, tr.lgmDimMedium, tr.lgmDimLow, tr.lgmDimNone],
      ['Yüksek', 'Orta', 'Düşük', 'Yok'],
    );
  });
}
