import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/core/constants.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/settings/settings_screen.dart';
import 'package:kachaow_reader/features/settings/settings_widgets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pumps the settings index, returning a ref for reading settings back.
Future<WidgetRef> _pumpSettings(
  WidgetTester tester, {
  Size size = const Size(900, 1600),
  Locale? locale,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  late WidgetRef capturedRef;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: locale,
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
  return capturedRef;
}

/// Lets the debounced undo toast arm, appear, and auto-dismiss so no timers
/// remain pending at teardown.
Future<void> _drainUndoToast(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 7));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('index lists categories, opens one, and updates a setting', (
    tester,
  ) async {
    final ref = await _pumpSettings(tester);

    // The surface is a short index of categories, not one long form.
    expect(tester.takeException(), isNull);
    for (final title in [
      'Reading',
      'Pages',
      'Pacing',
      'Display',
      'Audio',
      'Goals & wellbeing',
      'About',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }

    // Open Display (the flash-word typography lives there as a labelled
    // group) and toggle bionic reading via its actual Switch, verifying the
    // write reaches the settings notifier.
    await tester.tap(find.text('Display'));
    await tester.pumpAndSettle();
    expect(find.text('Flash word'), findsOneWidget);
    // The app language control lives here (and in the index's App
    // section): System default / English / Türkçe.
    await tester.scrollUntilVisible(
      find.text('App language'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    expect(find.text('App language'), findsOneWidget);
    await tester.ensureVisible(find.text('Bionic reading'));
    await tester.pumpAndSettle();

    final row = find.ancestor(
      of: find.text('Bionic reading'),
      matching: find.byType(Row),
    );
    final bionicSwitch = find.descendant(
      of: row,
      matching: find.byType(KaSwitch),
    );
    await tester.ensureVisible(bionicSwitch.first);
    await tester.pumpAndSettle();
    final before = ref.read(settingsProvider).bionicEnabled;
    await tester.tap(bionicSwitch.first);
    await tester.pump();
    expect(ref.read(settingsProvider).bionicEnabled, !before);

    await _drainUndoToast(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders in Turkish when the locale is tr', (tester) async {
    await _pumpSettings(tester, locale: const Locale('tr'));

    expect(find.text('Ayarlar'), findsOneWidget);
    // The goals category uses the natural "healthy reading" phrasing, not
    // the old "Denge" (balance).
    expect(find.text('Hedefler ve sağlıklı okuma'), findsOneWidget);
    expect(find.text('Denge'), findsNothing);
  });

  testWidgets('four-option rows wrap as chips and fit a 320pt phone', (
    tester,
  ) async {
    final ref = await _pumpSettings(tester, size: const Size(320, 900));

    // Display sits in the App section, below the fold (and past the
    // list's build extent) on a small phone.
    await tester.scrollUntilVisible(
      find.text('Display'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Display')),
      alignment: 0.5,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Display'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // Colour overlay has four options: wrapping words, not a squeezed
    // segmented bar.
    expect(find.byType(SettingChoiceChips<IrlenTint>), findsOneWidget);
    await tester.ensureVisible(find.text('Mint'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mint'));
    await tester.pump();
    expect(ref.read(settingsProvider).irlenTint, IrlenTint.mint);

    await _drainUndoToast(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reading shows the resume ramp in seconds', (tester) async {
    await _pumpSettings(tester);
    await tester.tap(find.text('Reading'));
    await tester.pumpAndSettle();
    // The resume knobs live behind Advanced at the foot of the page.
    expect(find.text('Resume ramp'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Advanced'),
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    // Let the page settle (the editorial rows are taller, so the scroll
    // runs on a little) before tapping the disclosure.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Advanced'));
    await tester.pumpAndSettle();
    // The rows are taller in the editorial list: scroll to the ramp, it
    // may not be built yet.
    await tester.scrollUntilVisible(
      find.text('Resume ramp'),
      200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
    // Default rampSeconds is 2.0 — it used to be labelled "2.0 min".
    expect(find.text('2.0 s'), findsOneWidget);
    expect(find.text('2.0 min'), findsNothing);
  });

  testWidgets('Pages binds the book typography and Line Guide', (tester) async {
    final ref = await _pumpSettings(tester);
    await tester.tap(find.text('Pages'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Scroll'));
    await tester.pump();
    expect(ref.read(settingsProvider).pageTurnStyle, PageTurnStyle.scroll);

    // Pages on screen and the reader's light are mirrored here.
    await tester.tap(find.text('Two'));
    await tester.pump();
    expect(ref.read(settingsProvider).pageSpread, PageSpread.double);
    final warm = find.ancestor(
      of: find.text('Switch to warm colors after sunset'),
      matching: find.byType(Row),
    );
    final warmSwitch = find.descendant(
      of: warm,
      matching: find.byType(KaSwitch),
    );
    await tester.ensureVisible(warmSwitch.first);
    await tester.pumpAndSettle();
    await tester.tap(warmSwitch.first);
    await tester.pumpAndSettle();
    expect(ref.read(settingsProvider).autoWarm, isTrue);
    expect(find.text('Brightness'), findsOneWidget);
    expect(find.text('Warm light'), findsOneWidget);

    // The band's own controls appear only once the guide is on.
    expect(find.text('Lines'), findsNothing);
    // The guide sits below the page, font and type groups.
    await tester.scrollUntilVisible(
      find.text('A reading ruler: keeps a band of lines lit and dims the rest.'),
      300,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    final guideRow = find.ancestor(
      of: find.text(
        'A reading ruler: keeps a band of lines lit and dims the rest.',
      ),
      matching: find.byType(Row),
    );
    final guideSwitch = find.descendant(
      of: guideRow,
      matching: find.byType(KaSwitch),
    );
    await tester.ensureVisible(guideSwitch.first);
    await tester.pumpAndSettle();
    await tester.tap(guideSwitch.first);
    await tester.pumpAndSettle();
    expect(ref.read(settingsProvider).lineGuideEnabled, isTrue);
    expect(find.text('Lines'), findsOneWidget);

    await _drainUndoToast(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('About shows the version and a licenses entry', (tester) async {
    await _pumpSettings(tester);
    await tester.ensureVisible(find.text('About'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text(kAppVersion), findsOneWidget);
    // Further down the page once Support and debug tools sit above it.
    await tester.ensureVisible(find.text('Licenses'));
    await tester.pumpAndSettle();
    expect(find.text('Licenses'), findsOneWidget);
  });
}
