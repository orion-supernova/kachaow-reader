import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/reader_gesture_layer.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';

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

void main() {
  RsvpController buildController() => RsvpController(
    tokens: Tokenizer(FrequencySet.empty()).tokenize([
      RawBlock('One two three. Four five six seven. Eight nine ten.'),
    ]),
    settings: const AppSettings(targetWpm: 300, wpmStep: 25),
    tickerFactory: (_) => _NoopTicker(),
  );

  Future<void> pump(
    WidgetTester tester,
    RsvpController c, {
    VoidCallback? onCruise,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderGestureLayer(
            controller: c,
            onOpenCruise: onCruise ?? () {},
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }

  testWidgets('tap toggles play/pause', (tester) async {
    final c = buildController();
    await pump(tester, c);
    expect(c.isPlaying, isFalse);
    await tester.tap(find.byType(ReaderGestureLayer));
    await tester.pump();
    expect(c.isPlaying, isTrue);
    c.dispose();
  });

  testWidgets('swipe up increases WPM; swipe down while playing decreases', (
    tester,
  ) async {
    final c = buildController();
    await pump(tester, c);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));

    await tester.flingFrom(center, const Offset(0, -200), 1000);
    await tester.pump();
    expect(c.settings.targetWpm, 325);

    c.play(); // now playing → swipe down slows instead of opening cruise
    await tester.flingFrom(center, const Offset(0, 200), 1000);
    await tester.pump();
    expect(c.settings.targetWpm, 300);
    c.dispose();
  });

  testWidgets('swipe down while paused opens cruise mode', (tester) async {
    final c = buildController();
    var opened = false;
    await pump(tester, c, onCruise: () => opened = true);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));
    await tester.flingFrom(center, const Offset(0, 220), 1000);
    await tester.pump();
    expect(opened, isTrue);
    c.dispose();
  });

  testWidgets('quick horizontal flick navigates sentences', (tester) async {
    final c = buildController();
    c.seekTo(5); // middle of the second sentence
    await pump(tester, c);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));

    // Flick left (negative x) → skip to next sentence start.
    await tester.flingFrom(center, const Offset(-150, 0), 1200);
    await tester.pump();
    expect(c.currentToken!.indexInSentence, 0);
    expect(c.currentToken!.text, 'Eight');
    c.dispose();
  });
}
