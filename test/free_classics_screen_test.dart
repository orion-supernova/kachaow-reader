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
  final feed = File(
    'test/fixtures/classics/gutenberg_search.xml',
  ).readAsStringSync();

  testWidgets('English lists the starter book and the Gutenberg results', (
    tester,
  ) async {
    await _pump(tester, MockClient((_) async => http.Response(feed, 200)));
    expect(find.text('Free classics'), findsWidgets);
    expect(find.text('Children’s Stories'), findsOneWidget);
    expect(find.text('POPULAR ON PROJECT GUTENBERG'), findsOneWidget);
    expect(find.text("Alice's Adventures in Wonderland"), findsWidgets);
    expect(find.text('Authors'), findsNothing);
    expect(find.textContaining('public domain in the USA'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('offline shows a friendly message and a retry', (tester) async {
    var calls = 0;
    await _pump(
      tester,
      MockClient((_) async {
        calls++;
        throw const SocketException('offline');
      }),
    );
    expect(find.textContaining("You're offline"), findsOneWidget);
    // The bundled book is still offered offline.
    expect(find.text('Children’s Stories'), findsOneWidget);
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
    expect(find.text('COLLECTIONS FROM VIKIKAYNAK'), findsOneWidget);
    expect(find.text('Dede Korkut Hikâyeleri'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
