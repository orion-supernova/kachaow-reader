import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/audio/listen_media_bridge.dart';
import 'package:kachaow_reader/features/audio/listen_session.dart';
import 'package:kachaow_reader/features/reader/sleep_timer.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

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

class _FakeBridge implements ListenMediaBridge {
  final commandsIn = StreamController<ListenCommand>.broadcast(sync: true);
  final started = <ListenSnapshot>[];
  final updates = <ListenSnapshot>[];
  ListenLabels? labels;
  int stops = 0;

  @override
  Stream<ListenCommand> get commands => commandsIn.stream;

  @override
  Future<void> start(ListenSnapshot snapshot, ListenLabels labels) async {
    started.add(snapshot);
    this.labels = labels;
  }

  @override
  Future<void> update(ListenSnapshot snapshot) async => updates.add(snapshot);

  @override
  Future<void> stop() async => stops++;

  @override
  void dispose() => commandsIn.close();

  ListenSnapshot get last => updates.isEmpty ? started.last : updates.last;
}

/// 40 sentences of 10 words: two "chapters" split at sentence 20.
List<Token> _book() => Tokenizer(FrequencySet.empty()).tokenize([
  RawBlock(
    [
      for (var i = 0; i < 40; i++)
        'Sentence$i one two three four five six seven eight end.',
    ].join(' '),
  ),
]);

void main() {
  late List<Token> tokens;
  late RsvpController controller;
  late SleepTimerController sleep;
  late _FakeBridge bridge;
  late ListenSession session;
  late int wpm;
  late bool pro;
  late DateTime now;

  int sentenceStart(int s) => tokens.indexWhere((t) => t.sentenceIndex == s);

  void setUpSession({int startSentence = 0}) {
    tokens = _book();
    wpm = 200;
    pro = true;
    now = DateTime(2026, 12, 10, 22);
    controller = RsvpController(
      tokens: tokens,
      settings: const AppSettings(readingMode: ReaderMode.audio),
      startIndex: sentenceStart(startSentence),
      tickerFactory: (_) => _NoopTicker(),
    );
    sleep = SleepTimerController(
      controller: controller,
      onFire: controller.pause,
    );
    bridge = _FakeBridge();
    final mid = sentenceStart(20);
    session = ListenSession(
      controller: controller,
      sleepTimer: sleep,
      bridge: bridge,
      bookId: 'b1',
      title: 'The Lighthouse',
      author: 'A. Keeper',
      coverPath: null,
      chapters: [
        ListenChapter(title: 'One', startToken: 0, endToken: mid),
        ListenChapter(title: 'Two', startToken: mid, endToken: tokens.length),
      ],
      wpm: () => wpm,
      wpmStep: () => 25,
      setWpm: (v) => wpm = v,
      richControls: () => pro,
      strings: () => ListenStrings.english,
      clock: () => now,
    );
  }

  void tearDownSession() {
    session.dispose();
    sleep.dispose();
    controller.dispose();
    bridge.dispose();
  }

  test('activate starts the surfaces with the current state and labels', () {
    setUpSession(startSentence: 21);
    session.activate();
    expect(bridge.started, hasLength(1));
    final s = bridge.started.single;
    expect(s.title, 'The Lighthouse');
    expect(s.chapterTitle, 'Two');
    expect(s.chapterLabel, 'Chapter 2 of 2');
    expect(s.speedLabel, '200 wpm');
    expect(s.isPlaying, isFalse);
    expect(s.sleepMode, 'off');
    expect(s.richControls, isTrue);
    expect(bridge.labels!.skipBack, 'Back 15 seconds');
    // 19 sentences × 10 words left in chapter two at 200 wpm = 57 s.
    expect(s.chapterRemaining.inSeconds, 57);
    final map = s.toMap();
    expect(
      map['chapterEndsAtMs'],
      now.add(s.chapterRemaining).millisecondsSinceEpoch,
    );
    expect(map['sleepEndsAtMs'], isNull);

    session.deactivate();
    expect(bridge.stops, 1);
    tearDownSession();
  });

  test('play/pause from the lock screen drive the controller and confirm', () {
    setUpSession();
    session.activate();
    bridge.commandsIn.add(ListenCommand.toggle);
    expect(controller.isPlaying, isTrue);
    expect(bridge.last.isPlaying, isTrue);
    bridge.commandsIn.add(ListenCommand.pause);
    expect(controller.isPlaying, isFalse);
    // A redundant pause still re-confirms the paused state.
    final n = bridge.updates.length;
    bridge.commandsIn.add(ListenCommand.pause);
    expect(bridge.updates.length, n + 1);
    expect(bridge.last.isPlaying, isFalse);
    tearDownSession();
  });

  test('15 s skips move ~15 s of words and land on sentence starts', () {
    setUpSession(startSentence: 10);
    session.activate();
    // 200 wpm × 15 s = 50 words = 5 sentences of 10.
    final from = controller.index;
    bridge.commandsIn.add(ListenCommand.skipForward);
    expect(controller.index, from + 50);
    expect(tokens[controller.index].indexInSentence, 0);

    // From mid-sentence, back lands on a sentence start before the cursor.
    controller.seekTo(sentenceStart(12) + 4);
    bridge.commandsIn.add(ListenCommand.skipBackward);
    expect(controller.index, sentenceStart(7));
    expect(tokens[controller.index].indexInSentence, 0);
    tearDownSession();
  });

  test('a short forward skip never stays in the same sentence', () {
    setUpSession(startSentence: 3);
    wpm = 20; // 15 s = 5 words, still inside this sentence
    session.activate();
    bridge.commandsIn.add(ListenCommand.skipForward);
    expect(controller.index, sentenceStart(4));
    tearDownSession();
  });

  test('speed buttons step and cycle within the narration range', () {
    setUpSession();
    session.activate();
    bridge.commandsIn.add(ListenCommand.speedUp);
    expect(wpm, 225);
    bridge.commandsIn.add(ListenCommand.speedDown);
    bridge.commandsIn.add(ListenCommand.speedDown);
    expect(wpm, 175);
    bridge.commandsIn.add(ListenCommand.cycleSpeed);
    expect(wpm, 200);
    wpm = 400;
    bridge.commandsIn.add(ListenCommand.cycleSpeed);
    expect(wpm, ListenSession.speedPresets.first);
    wpm = ListenSession.maxWpm;
    bridge.commandsIn.add(ListenCommand.speedUp);
    expect(wpm, ListenSession.maxWpm);
    tearDownSession();
  });

  test('lock-screen sleep ± edits the one shared sleep timer', () {
    fakeAsync((async) {
      setUpSession();
      session.activate();
      bridge.commandsIn.add(ListenCommand.sleepPlus);
      expect(sleep.mode, SleepMode.countdown);
      expect(sleep.remaining.value, const Duration(minutes: 5));
      expect(bridge.last.sleepMode, 'countdown');
      expect(bridge.last.sleepLabel, 'Sleep in 5 min');
      expect(bridge.last.sleepEndsAt, now.add(const Duration(minutes: 5)));

      bridge.commandsIn.add(ListenCommand.sleepPlus);
      expect(sleep.remaining.value, const Duration(minutes: 10));
      bridge.commandsIn.add(ListenCommand.sleepMinus);
      bridge.commandsIn.add(ListenCommand.sleepMinus);
      expect(sleep.mode, SleepMode.off);
      expect(bridge.last.sleepMode, 'off');
      tearDownSession();
    });
  });

  test('an in-app sleep change reaches the surfaces at once', () {
    fakeAsync((async) {
      setUpSession();
      session.activate();
      sleep.start(SleepPreset.endOfChapter);
      expect(bridge.last.sleepMode, 'endOfChapter');
      expect(bridge.last.sleepLabel, 'Sleeps at chapter end');
      // End-of-chapter + 5 → countdown from the chapter's time left.
      bridge.commandsIn.add(ListenCommand.sleepPlus);
      expect(sleep.mode, SleepMode.countdown);
      // Chapter one at 200 wpm: 200 words = 60 s → 1 min + 5.
      expect(sleep.remaining.value, const Duration(minutes: 6));
      tearDownSession();
    });
  });

  test('without Pro the sleep-edit commands are ignored', () {
    setUpSession();
    pro = false;
    session.activate();
    expect(bridge.started.single.richControls, isFalse);
    bridge.commandsIn.add(ListenCommand.sleepPlus);
    bridge.commandsIn.add(ListenCommand.sleepEndOfChapter);
    expect(sleep.mode, SleepMode.off);
    // Transport still works.
    bridge.commandsIn.add(ListenCommand.play);
    expect(controller.isPlaying, isTrue);
    // Unlocking Pro pushes the richer state.
    pro = true;
    session.refresh();
    expect(bridge.last.richControls, isTrue);
    tearDownSession();
  });

  test('progress-only changes are throttled; state changes are not', () {
    fakeAsync((async) {
      setUpSession();
      session.activate();
      controller.play();
      final afterPlay = bridge.updates.length;
      // Narration walks the cursor word by word.
      for (var i = 1; i <= 30; i++) {
        controller.seekTo(i);
      }
      expect(bridge.updates.length, afterPlay);
      now = now.add(const Duration(seconds: 15));
      async.elapse(const Duration(seconds: 15));
      expect(bridge.updates.length, afterPlay + 1);
      expect(bridge.last.bookProgress, closeTo(30 / (tokens.length - 1), 1e-9));

      // Crossing into chapter two is a state change: immediate.
      controller.seekTo(sentenceStart(20));
      expect(bridge.last.chapterTitle, 'Two');
      tearDownSession();
    });
  });

  test('interruptions pause and resume only what they paused', () {
    setUpSession();
    session.activate();
    bridge.commandsIn.add(ListenCommand.interruptionBegan);
    bridge.commandsIn.add(ListenCommand.interruptionEnded);
    expect(controller.isPlaying, isFalse, reason: 'was paused before');

    controller.play();
    bridge.commandsIn.add(ListenCommand.interruptionBegan);
    expect(controller.isPlaying, isFalse);
    bridge.commandsIn.add(ListenCommand.interruptionEnded);
    expect(controller.isPlaying, isTrue);
    tearDownSession();
  });

  test('commands are ignored outside Listen mode', () {
    setUpSession();
    bridge.commandsIn.add(ListenCommand.play);
    expect(controller.isPlaying, isFalse);
    tearDownSession();
  });

  test('iOS Now Playing skip arrows arrive as remote commands', () {
    tokens = _book();
    final remote = StreamController<String>.broadcast(sync: true);
    final c = RsvpController(
      tokens: tokens,
      settings: const AppSettings(readingMode: ReaderMode.audio),
      startIndex: sentenceStart(10),
      tickerFactory: (_) => _NoopTicker(),
    );
    final t = SleepTimerController(controller: c, onFire: () {});
    final b = _FakeBridge();
    final s = ListenSession(
      controller: c,
      sleepTimer: t,
      bridge: b,
      bookId: 'b',
      title: 't',
      author: 'a',
      coverPath: null,
      chapters: const [],
      wpm: () => 200,
      wpmStep: () => 25,
      setWpm: (_) {},
      richControls: () => true,
      strings: () => ListenStrings.english,
      remoteCommands: remote.stream,
    )..activate();
    remote.add('skipForward');
    expect(c.index, sentenceStart(15));
    remote.add('next'); // the reader's own command: not ours
    expect(c.index, sentenceStart(15));
    s.dispose();
    t.dispose();
    c.dispose();
    b.dispose();
    remote.close();
  });

  group('MethodChannelListenMediaBridge', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel(MethodChannelListenMediaBridge.channelName);

    test('sends snapshots and decodes commands', () async {
      final calls = <MethodCall>[];
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        return true;
      });
      final bridge = MethodChannelListenMediaBridge(supported: true);
      setUpSession();
      await bridge.start(session.snapshot(), ListenStrings.english.labels);
      expect(calls.single.method, 'start');
      final args = calls.single.arguments as Map;
      expect(args['title'], 'The Lighthouse');
      expect((args['labels'] as Map)['play'], 'Play');

      final received = <ListenCommand>[];
      bridge.commands.listen(received.add);
      await binding.defaultBinaryMessenger.handlePlatformMessage(
        MethodChannelListenMediaBridge.channelName,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('onCommand', {'command': 'sleepPlus'}),
        ),
        (_) {},
      );
      await pumpEventQueue();
      expect(received, [ListenCommand.sleepPlus]);
      bridge.dispose();
      tearDownSession();
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    test('is silent where the platform has no native side', () async {
      final bridge = MethodChannelListenMediaBridge(supported: false);
      setUpSession();
      await bridge.start(session.snapshot(), ListenStrings.english.labels);
      await bridge.update(session.snapshot());
      await bridge.stop();
      bridge.dispose();
      tearDownSession();
    });
  });
}
