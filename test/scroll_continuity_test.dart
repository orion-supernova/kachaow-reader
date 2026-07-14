import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/cruise_mode.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopTicker implements RsvpTicker {
  @override
  bool get isActive => false;
  @override
  void start() {}
  @override
  void stop() {}
  @override
  void dispose() {}
}

/// A book long enough that the list genuinely scrolls.
List<Token> _longTokens() => Tokenizer(FrequencySet.empty()).tokenize([
  for (var i = 0; i < 40; i++)
    RawBlock('Paragraph $i sentence one is here. Sentence two follows it.'),
]);

RsvpController _controller(List<Token> tokens) => RsvpController(
  tokens: tokens,
  settings: const AppSettings(),
  tickerFactory: (_) => _NoopTicker(),
);

Future<void> _pump(
  WidgetTester tester,
  Widget child,
) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        theme: buildThemeData(KaTheme.obsidian),
        home: Scaffold(body: child),
      ),
    ),
  );
}

double _scrollPixels(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

double _listOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find
          .ancestor(
            of: find.byType(ListView),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    )
    .opacity;

void main() {
  testWidgets('a seeded offset opens at that exact spot, fully visible', (
    tester,
  ) async {
    final c = _controller(_longTokens());
    addTearDown(c.dispose);

    await _pump(
      tester,
      GuidedBookView(controller: c, initialOffset: 320),
    );
    await tester.pump();

    expect(_scrollPixels(tester), 320);
    // Seeded entry never hides the page behind the reveal loop.
    expect(_listOpacity(tester), 1);
  });

  testWidgets('a cold entry hides the list until the reveal settles', (
    tester,
  ) async {
    final c = _controller(_longTokens());
    addTearDown(c.dispose);
    c.seekTo(c.length - 2); // deep position → reveal loop must run

    await _pump(tester, GuidedBookView(controller: c));
    // First frame: reveal not yet converged → invisible.
    expect(_listOpacity(tester), 0);

    await tester.pumpAndSettle();
    // Converged: visible, and the cursor's paragraph is on screen.
    expect(_listOpacity(tester), 1);
    expect(_scrollPixels(tester), greaterThan(0));
  });

  testWidgets('scrolling reports the live offset to the host', (tester) async {
    final c = _controller(_longTokens());
    addTearDown(c.dispose);
    final reports = <(double, int)>[];

    await _pump(
      tester,
      GuidedBookView(
        controller: c,
        initialOffset: 0,
        onScrollState: (pixels, index) => reports.add((pixels, index)),
      ),
    );
    await tester.pump();

    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(reports, isNotEmpty);
    expect(reports.last.$1, greaterThan(0));
    expect(reports.last.$2, c.index);
  });

  testWidgets('the scrub lock freezes paragraph-tap seeking', (tester) async {
    final c = _controller(_longTokens());
    addTearDown(c.dispose);

    await _pump(
      tester,
      GuidedBookView(controller: c, positionLocked: true, initialOffset: 0),
    );
    await tester.pump();

    final before = c.index;
    // Tap a paragraph well below the first one.
    await tester.tapAt(
      tester.getCenter(find.byType(ListView)) + const Offset(0, 100),
    );
    await tester.pump();
    expect(c.index, before);
  });

  testWidgets('without the lock, a paragraph tap seeks', (tester) async {
    final c = _controller(_longTokens());
    addTearDown(c.dispose);

    await _pump(
      tester,
      GuidedBookView(controller: c, initialOffset: 0),
    );
    await tester.pump();

    final before = c.index;
    await tester.tapAt(
      tester.getCenter(find.byType(ListView)) + const Offset(0, 100),
    );
    await tester.pump();
    expect(c.index, isNot(before));
  });
}
