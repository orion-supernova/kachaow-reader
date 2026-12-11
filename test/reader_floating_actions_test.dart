// The founder's TestFlight report (1.0.0 (25)): in Guided, after a jump,
// "Position changed · Undo" and the red "Now reading" pill floated at the
// same spot above the speed panel — the red one on top — so Undo couldn't
// be tapped. They now share one column above the bottom chrome; these pin
// both tap targets whole, apart and working, at 320 dp and with large
// text too.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/features/reader/reader_chrome.dart';
import 'package:kachaow_reader/features/reader/reader_floating_actions.dart';
import 'package:kachaow_reader/features/reader/book_typography.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';

import 'helpers/reader_harness.dart';

late AppLocalizations en;

Future<void> _pumpActions(
  WidgetTester tester, {
  required double width,
  required double textScale,
  required VoidCallback onUndo,
  required VoidCallback onNowReading,
  String? hint,
  Locale locale = const Locale('tr'),
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: buildThemeData(KaTheme.atelier),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
      ),
      home: Scaffold(
        body: Stack(
          children: [
            Positioned(
              left: 12,
              right: 12,
              bottom: 120,
              child: ReaderFloatingActions(
                hint: hint,
                showUndo: true,
                onUndo: onUndo,
                showNowReading: true,
                onNowReading: onNowReading,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Both rects fully on screen, apart, and each tap target at least 40 tall.
void _expectApart(WidgetTester tester, double width) {
  final undo = tester.getRect(find.byKey(kUndoJumpButtonKey));
  final now = tester.getRect(find.byKey(kNowReadingButtonKey));
  expect(
    undo.overlaps(now),
    isFalse,
    reason: 'Undo $undo must not sit under Now reading $now',
  );
  expect(now.bottom, lessThanOrEqualTo(undo.top), reason: 'stacked');
  for (final r in [undo, now]) {
    expect(r.left, greaterThanOrEqualTo(0));
    expect(r.right, lessThanOrEqualTo(width));
    expect(r.height, greaterThanOrEqualTo(40));
  }
}

RsvpController _cursor(WidgetTester tester) =>
    tester.widget<GuidedBookView>(find.byType(GuidedBookView)).controller;

void main() {
  setUpAll(() async {
    en = await AppLocalizations.delegate.load(const Locale('en'));
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.0), (320.0, 2.0)]) {
    testWidgets('both pills stack apart and both tap ($width dp, '
        'text ×$scale)', (tester) async {
      var undos = 0, jumps = 0;
      await _pumpActions(
        tester,
        width: width,
        textScale: scale,
        onUndo: () => undos++,
        onNowReading: () => jumps++,
        hint: 'Kontrolleri göstermek için sayfanın ortasına dokun',
      );
      expect(tester.takeException(), isNull, reason: 'no overflow');
      // Undo is a labelled button, not just an icon.
      final tr = await AppLocalizations.delegate.load(const Locale('tr'));
      expect(
        find.descendant(
          of: find.byKey(kUndoJumpButtonKey),
          matching: find.text(tr.undo),
        ),
        findsOneWidget,
      );
      expect(tr.undo, 'Geri al');
      _expectApart(tester, width);

      await tester.tap(find.byKey(kUndoJumpButtonKey));
      await tester.tap(find.byKey(kNowReadingButtonKey));
      expect(undos, 1);
      expect(jumps, 1);
    });
  }

  testWidgets('with reduced motion the pills appear and leave at once', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpActions(
      tester,
      width: 390,
      textScale: 1,
      onUndo: () {},
      onNowReading: () {},
    );
    expect(find.byKey(kUndoJumpButtonKey), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  for (final width in [390.0, 320.0]) {
    testWidgets('Guided: after a jump with the page scrolled away, Undo and '
        'Now reading are both up, apart, above the speed panel, and Undo '
        'works ($width dp)', (tester) async {
      await pumpHarnessReader(
        tester,
        size: Size(width, 844),
        startToken: 200,
        tweak: (s) => s.copyWith(
          readingMode: ReaderMode.kaChaow,
          kaChaowStyle: KaChaowStyle.book,
          fullscreenHintSeen: true,
          localeCode: 'en',
        ),
      );
      final c = _cursor(tester);
      final view = tester.getRect(find.byType(GuidedBookView));
      // A tap near the top of the page: an earlier paragraph — a jump.
      await tester.tapAt(Offset(width / 2, view.top + kBookHeaderBand + 12));
      await settleFrames(tester);
      final jumped = c.index;
      expect(jumped, lessThan(200));
      expect(find.byKey(kUndoJumpButtonKey), findsOneWidget);

      // Scroll the read paragraph away: "Now reading" floats in too.
      await tester.dragFrom(
        Offset(width / 2, view.top + 400),
        const Offset(0, -1600),
      );
      await settleFrames(tester);
      expect(find.byKey(kNowReadingButtonKey), findsOneWidget);
      expect(find.byKey(kUndoJumpButtonKey), findsOneWidget);
      _expectApart(tester, width);

      // Both clear the speed panel and the toolbar.
      final panel = tester.getRect(find.byType(ReaderControls));
      final bar = tester.getRect(find.byType(ReaderActionBar));
      for (final key in [kUndoJumpButtonKey, kNowReadingButtonKey]) {
        final r = tester.getRect(find.byKey(key));
        expect(r.bottom, lessThanOrEqualTo(panel.top), reason: '$key');
        expect(r.overlaps(bar), isFalse);
      }

      // Undo is hittable and takes the cursor back.
      await tester.tap(find.byKey(kUndoJumpButtonKey));
      await settleFrames(tester);
      expect(c.index, 200);
      expect(find.byKey(kUndoJumpButtonKey), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  test('the Undo label is a word in both languages', () async {
    final tr = await AppLocalizations.delegate.load(const Locale('tr'));
    expect(en.undo, 'Undo');
    expect(tr.undo, 'Geri al');
    expect(tr.jumpedPosition, 'Konum değişti');
  });
}
