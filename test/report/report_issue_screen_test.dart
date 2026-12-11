import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/features/support/report_issue_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester, {
  Locale locale = const Locale('en'),
  double textScale = 1,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final capture = img.encodeJpg(img.Image(width: 39, height: 84));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
        home: ReportIssueScreen(screenCapture: capture),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<KaButton> _sendButton(WidgetTester tester) async {
  final send = find.byKey(const ValueKey('report-send'));
  await tester.scrollUntilVisible(
    send,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  return tester.widget<KaButton>(send);
}

void main() {
  testWidgets('send waits for a description; logs are on by default', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.text('Report an issue'), findsWidgets);
    expect((await _sendButton(tester)).onPressed, isNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('report-description')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(
      find.byKey(const ValueKey('report-description')),
      'Taps stopped working after I closed a book.',
    );
    await tester.pump();
    expect((await _sendButton(tester)).onPressed, isNotNull);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('report-attach-logs')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    final logs = find.descendant(
      of: find.byKey(const ValueKey('report-attach-logs')),
      matching: find.byType(KaSwitch),
    );
    expect(tester.widget<KaSwitch>(logs).value, isTrue);
    await tester.tap(find.byKey(const ValueKey('report-attach-logs')));
    await tester.pump();
    expect(tester.widget<KaSwitch>(logs).value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the captured screen can be added and removed', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('report-add-capture')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byKey(const ValueKey('report-shot-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('report-add-capture')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report-shot-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('report-add-capture')), findsNothing);
    expect(find.bySemanticsLabel(RegExp(r'^Screenshot 1')), findsOneWidget);

    // Back toward the top, clear of the page's bar.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 150));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove screenshot 1'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('report-shot-0')), findsNothing);
    expect(find.byKey(const ValueKey('report-add-capture')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('Turkish at large text lays out without overflow', (
    tester,
  ) async {
    await _pump(tester, locale: const Locale('tr'), textScale: 1.3);
    expect(find.text('Sorun bildir'), findsWidgets);
    await tester.scrollUntilVisible(
      find.text('Bildirimi gönder'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Bildirimi gönder'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
