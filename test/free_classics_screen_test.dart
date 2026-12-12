import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart' show Book;
import 'package:kachaow_reader/features/classics/catalog_models.dart';
import 'package:kachaow_reader/features/classics/classics_catalog.dart';
import 'package:kachaow_reader/features/classics/free_classics_screen.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';

Future<void> _pump(
  WidgetTester tester,
  http.Client client, {
  CatalogLanguage language = CatalogLanguage.english,
}) async {
  tester.view.physicalSize = const Size(430, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        classicsCatalogProvider.overrideWithValue(
          ClassicsCatalog(client: client),
        ),
        booksProvider.overrideWith((ref) => Stream.value(const <Book>[])),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        home: FreeClassicsScreen(initialLanguage: language),
      ),
    ),
  );
  await _settle(tester);
}

/// Lets the mock HTTP round trip finish (it needs real async), then
/// draws the result.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('English lists the starter book and popular classics offline', (
    tester,
  ) async {
    await _pump(
      tester,
      MockClient((_) async => throw StateError('no request expected')),
    );
    expect(find.text('Free classics'), findsWidgets);
    expect(find.text('Children’s Stories'), findsOneWidget);
    expect(find.text('Popular on Project Gutenberg'), findsOneWidget);
    expect(find.text("Alice's Adventures in Wonderland"), findsWidgets);
    final note = find.textContaining('public domain in the USA');
    await tester.scrollUntilVisible(
      note,
      600,
      scrollable: find.byType(Scrollable).first,
    );
    expect(note, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline search shows a friendly message and a retry', (
    tester,
  ) async {
    var calls = 0;
    await _pump(
      tester,
      MockClient((_) async {
        calls++;
        throw const SocketException('offline');
      }),
      language: CatalogLanguage.turkish,
    );
    await tester.enterText(find.byType(TextField), 'kaftan');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await _settle(tester);
    expect(find.textContaining("You're offline"), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(calls, 2);
  });

  testWidgets('Turkish shows the curated Vikikaynak collections', (
    tester,
  ) async {
    await _pump(
      tester,
      MockClient((_) async => throw StateError('no request expected')),
      language: CatalogLanguage.turkish,
    );
    expect(find.text('Kaşağı ve Başka Hikâyeler'), findsOneWidget);
    expect(find.text('Collections from Vikikaynak'), findsOneWidget);
    expect(find.text('Dede Korkut Hikâyeleri'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
