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
    VoidCallback? onBook,
    bool positionGesturesEnabled = true,
    bool positionLocked = false,
    void Function(int)? onPositionJump,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReaderGestureLayer(
            controller: c,
            onOpenBook: onBook ?? () {},
            positionGesturesEnabled: positionGesturesEnabled,
            positionLocked: positionLocked,
            onPositionJump: onPositionJump,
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

  testWidgets('vertical swipes do not change WPM (that is on the buttons)', (
    tester,
  ) async {
    final c = buildController();
    await pump(tester, c);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));

    await tester.flingFrom(center, const Offset(0, -200), 1000); // up
    await tester.pump();
    expect(c.settings.targetWpm, 300);

    c.play();
    await tester.flingFrom(center, const Offset(0, 200), 1000); // down
    await tester.pump();
    expect(c.settings.targetWpm, 300);
    c.dispose();
  });

  testWidgets('swipe down while paused opens book view', (tester) async {
    final c = buildController();
    var opened = false;
    await pump(tester, c, onBook: () => opened = true);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));
    await tester.flingFrom(center, const Offset(0, 220), 1000);
    await tester.pump();
    expect(opened, isTrue);
    c.dispose();
  });

  testWidgets('swipe down while playing does not open book view', (
    tester,
  ) async {
    final c = buildController();
    var opened = false;
    await pump(tester, c, onBook: () => opened = true);
    c.play();
    final center = tester.getCenter(find.byType(ReaderGestureLayer));
    await tester.flingFrom(center, const Offset(0, 220), 1000);
    await tester.pump();
    expect(opened, isFalse);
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

  testWidgets('position gestures are ignored when locked', (tester) async {
    final c = buildController();
    c.seekTo(5);
    await pump(tester, c, positionGesturesEnabled: false);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));

    // A sentence-flick must not move the cursor while locked.
    await tester.flingFrom(center, const Offset(-150, 0), 1200);
    await tester.pump();
    expect(c.index, 5);
    c.dispose();
  });

  testWidgets('locked: a tap cannot START playback', (tester) async {
    final c = buildController();
    await pump(tester, c, positionGesturesEnabled: false, positionLocked: true);
    expect(c.isPlaying, isFalse);
    await tester.tap(find.byType(ReaderGestureLayer));
    await tester.pump();
    expect(c.isPlaying, isFalse); // play is the button's job while locked
    c.dispose();
  });

  testWidgets('locked: a tap still PAUSES playback', (tester) async {
    final c = buildController();
    await pump(tester, c, positionGesturesEnabled: false, positionLocked: true);
    c.play();
    await tester.tap(find.byType(ReaderGestureLayer));
    await tester.pump();
    expect(c.isPlaying, isFalse);
    c.dispose();
  });

  testWidgets('locked: swipe down does not open book view', (tester) async {
    final c = buildController();
    var opened = false;
    await pump(
      tester,
      c,
      onBook: () => opened = true,
      positionGesturesEnabled: false,
      positionLocked: true,
    );
    final center = tester.getCenter(find.byType(ReaderGestureLayer));
    await tester.flingFrom(center, const Offset(0, 220), 1000);
    await tester.pump();
    expect(opened, isFalse);
    c.dispose();
  });

  testWidgets('onPositionJump fires with the pre-jump index', (tester) async {
    final c = buildController();
    c.seekTo(5);
    int? previous;
    await pump(tester, c, onPositionJump: (p) => previous = p);
    final center = tester.getCenter(find.byType(ReaderGestureLayer));

    await tester.flingFrom(center, const Offset(-150, 0), 1200);
    await tester.pump();
    expect(previous, 5);
    expect(c.index, isNot(5)); // it did move
    c.dispose();
  });
}
