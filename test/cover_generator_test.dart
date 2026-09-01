import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/library/cover_generator.dart';

/// The cover is drawn at everything from a grid thumbnail to a full detail
/// screen, so its title has to fit the box it is given.
Future<void> pumpCover(WidgetTester tester, Size size, {String? title}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: buildThemeData(KaTheme.obsidian),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: size.width,
            height: size.height,
            child: GeneratedCover(
              title:
                  title ?? 'Dungeon Crawler Carl: A LitRPG/Gamelit Adventure',
              author: 'Matt Dinniman',
              seed: 7,
              format: 'epub',
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a long title does not overflow a grid-thumbnail cover', (
    tester,
  ) async {
    await pumpCover(tester, const Size(106, 134.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the title fits covers from thumbnail to full screen', (
    tester,
  ) async {
    for (final height in [90.0, 134.5, 200.0, 320.0, 600.0]) {
      await pumpCover(tester, Size(height * 0.66, height));
      expect(
        tester.takeException(),
        isNull,
        reason: 'overflowed at height $height',
      );
    }
  });

  testWidgets('a cover with no author still lays out', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(KaTheme.obsidian),
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 106,
              height: 134.5,
              child: GeneratedCover(
                title: 'A Title With No Byline Underneath It At All',
                author: '',
                seed: 3,
                format: 'pdf',
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the title still fits at the largest supported text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildThemeData(KaTheme.obsidian),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 1.3,
          maxScaleFactor: 1.3,
          child: child!,
        ),
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 106,
              height: 134.5,
              child: GeneratedCover(
                title: 'Dungeon Crawler Carl: A LitRPG/Gamelit Adventure',
                author: 'Matt Dinniman',
                seed: 7,
                format: 'epub',
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
