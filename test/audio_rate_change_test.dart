import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/audio/speech_rate.dart';
import 'package:kachaow_reader/features/reader/audio_narrator.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

/// The speed bug: "when I speed up or down with plus/minus buttons, it's not
/// changing until I pause and play". The narrator used to read the rate only
/// when it started an utterance, so a WPM change waited for the next
/// sentence (or a pause/play). These tests pin the fix: a change is applied
/// to the sentence being spoken, at the next word boundary, from exactly
/// the word that is starting — nothing repeated, nothing skipped.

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

const _channelName = 'ka_chow_reader/tts';
const _codec = StandardMethodCodec();

class _FakeNativeTts {
  _FakeNativeTts(this.binding) {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel(_channelName),
      (call) async {
        switch (call.method) {
          case 'speak':
            speakLog.add(Map<String, dynamic>.from(call.arguments as Map));
            return true;
          case 'stop':
            stopCount++;
            return true;
          case 'getAvailableLanguages':
          case 'getVoices':
            return <dynamic>[];
          case 'measureSpeech':
            return null;
          default:
            return true;
        }
      },
    );
  }

  final TestWidgetsFlutterBinding binding;
  final speakLog = <Map<String, dynamic>>[];
  int stopCount = 0;

  Map<String, dynamic> get lastSpeak => speakLog.last;

  Future<void> emit(String method, Object? args) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      _channelName,
      _codec.encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  /// Native "about to speak word [i]" of the current utterance.
  Future<void> boundary(SpokenSentence spoken, int i) =>
      emit('onWordBoundary', {
        'start': spoken.charStartOffsets[i],
        'end': spoken.charEndOffsets[i],
        'text': spoken.text,
        'requestId': lastSpeak['requestId'],
      });
}

/// Long sentences (10 words each) so a change lands mid-sentence.
List<Token> _book() => Tokenizer(FrequencySet.empty()).tokenize([
  RawBlock(
    [
      for (var i = 0; i < 6; i++)
        'Sentence$i one two three four five six seven eight end.',
    ].join(' '),
  ),
]);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNativeTts native;
  late TtsService tts;
  late RsvpController controller;
  late AudioNarrator narrator;
  late List<Token> tokens;
  late DateTime now;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> start({
    int wpm = 200,
    Duration settle = Duration.zero,
    SpeechEngine? engine,
  }) async {
    native = _FakeNativeTts(binding);
    tts = TtsService();
    await tts.initialize();
    tokens = _book();
    now = DateTime(2026, 12, 10, 9);
    controller = RsvpController(
      tokens: tokens,
      settings: AppSettings(readingMode: ReaderMode.audio, targetWpm: wpm),
      tickerFactory: (_) => _NoopTicker(),
    );
    narrator = AudioNarrator(
      controller: controller,
      engine:
          engine ?? SystemSpeechEngine(tts: tts, selectedVoiceId: () => null),
      isActive: () => true,
      // As the reader does: the live setting, read on demand.
      speechRate: () => speechRateForWpm(controller.settings.targetWpm),
      locale: () => 'en',
      rateSettle: settle,
      clock: () => now,
    );
    controller.play();
    await narrator.start();
    await pumpEventQueue();
  }

  /// What the +/- buttons do (setTargetWpm → updateSettings → notify).
  void setWpm(int wpm) => controller.setTargetWpm(wpm);

  Future<void> finish() async {
    narrator.dispose();
    controller.dispose();
  }

  double nativeRateFor(int wpm) => iosNativeRate(speechRateForWpm(wpm));

  test('REGRESSION: a WPM change re-queues the CURRENT sentence at the next '
      'word boundary, from that word, at the new rate', () async {
    await start(wpm: 200);
    final spoken = narrator.currentSentence!;
    expect(native.speakLog, hasLength(1));
    expect(native.lastSpeak['rate'], closeTo(nativeRateFor(200), 1e-9));

    // Speech is on word 2 when the user taps +.
    await native.boundary(spoken, 2);
    await pumpEventQueue();
    setWpm(250);
    await pumpEventQueue();
    // Nothing is cut mid-word: still one utterance.
    expect(native.speakLog, hasLength(1));

    // Word 3 begins → re-queue from word 3 at the new rate.
    await native.boundary(spoken, 3);
    await pumpEventQueue();
    expect(native.speakLog, hasLength(2));
    expect(native.lastSpeak['rate'], closeTo(nativeRateFor(250), 1e-9));
    final resumeAt = spoken.tokenIndices[3];
    expect(
      native.lastSpeak['text'],
      SpokenSentence.build(tokens, resumeAt).text,
      reason: 'continues exactly at the word that was starting',
    );
    // No word repeated: the new utterance starts with word 3, not 2.
    expect(
      (native.lastSpeak['text'] as String).split(' ').first,
      tokens[resumeAt].text,
    );
    expect(controller.index, resumeAt);
    await finish();
  });

  test(
    'a burst of +/- taps restarts the voice once, after it settles',
    () async {
      await start(wpm: 200, settle: const Duration(milliseconds: 150));
      final spoken = narrator.currentSentence!;

      setWpm(225);
      now = now.add(const Duration(milliseconds: 40));
      setWpm(250);
      now = now.add(const Duration(milliseconds: 40));
      await native.boundary(spoken, 1); // too soon after the last tap
      await pumpEventQueue();
      expect(native.speakLog, hasLength(1));

      now = now.add(const Duration(milliseconds: 200));
      await native.boundary(spoken, 2);
      await pumpEventQueue();
      expect(native.speakLog, hasLength(2));
      expect(native.lastSpeak['rate'], closeTo(nativeRateFor(250), 1e-9));
      await finish();
    },
  );

  test('+ then - back to the original rate does not restart', () async {
    await start(wpm: 200);
    final spoken = narrator.currentSentence!;
    setWpm(225);
    setWpm(200);
    await native.boundary(spoken, 1);
    await native.boundary(spoken, 2);
    await pumpEventQueue();
    expect(native.speakLog, hasLength(1));
    await finish();
  });

  test('the re-queued utterance still advances to the next sentence', () async {
    await start(wpm: 200);
    final first = narrator.currentSentence!;
    setWpm(300);
    await native.boundary(first, 4);
    await pumpEventQueue();
    expect(native.speakLog, hasLength(2));
    await native.emit('onFinish', {'requestId': native.lastSpeak['requestId']});
    await pumpEventQueue();
    final next = tokens.indexWhere((t) => t.sentenceIndex == 1);
    expect(native.lastSpeak['text'], SpokenSentence.build(tokens, next).text);
    expect(native.lastSpeak['rate'], closeTo(nativeRateFor(300), 1e-9));
    await finish();
  });

  test('a change while paused simply applies on resume', () async {
    await start(wpm: 200);
    controller.pause();
    narrator.stop();
    setWpm(275);
    await pumpEventQueue();
    final before = native.speakLog.length;
    controller.play();
    await narrator.start();
    await pumpEventQueue();
    expect(native.speakLog.length, before + 1);
    expect(native.lastSpeak['rate'], closeTo(nativeRateFor(275), 1e-9));
    await finish();
  });

  test(
    'a live-retiming engine gets the new rate at once, with no restart',
    () async {
      final fake = _LiveRateEngine();
      await start(wpm: 200, engine: fake);
      expect(fake.speaks, hasLength(1));
      setWpm(260);
      await pumpEventQueue();
      expect(fake.liveRates, [closeTo(speechRateForWpm(260), 1e-9)]);
      // A later boundary must not re-queue: the rate already matches.
      fake.boundary(fake.speaks.last, 3);
      await pumpEventQueue();
      expect(fake.speaks, hasLength(1));
      expect(fake.stops, 0);
      await finish();
    },
  );

  test(
    'a live-retiming engine that declines falls back to re-queueing',
    () async {
      final fake = _LiveRateEngine(accept: false);
      await start(wpm: 200, engine: fake);
      setWpm(260);
      await pumpEventQueue();
      fake.boundary(fake.speaks.last, 3);
      await pumpEventQueue();
      expect(fake.speaks, hasLength(2));
      expect(fake.speaks.last.rate, closeTo(speechRateForWpm(260), 1e-9));
      await finish();
    },
  );

  test(
    'a prefetching engine is handed the next two sentences while one plays',
    () async {
      final fake = _LiveRateEngine();
      await start(wpm: 200, engine: fake);
      await pumpEventQueue();
      final next = tokens.indexWhere((t) => t.sentenceIndex == 1);
      final afterNext = tokens.indexWhere((t) => t.sentenceIndex == 2);
      expect(fake.prefetched, hasLength(2));
      expect(fake.prefetched[0].text, SpokenSentence.build(tokens, next).text);
      expect(
        fake.prefetched[1].text,
        SpokenSentence.build(tokens, afterNext).text,
      );
      for (final p in fake.prefetched) {
        expect(p.rate, closeTo(speechRateForWpm(200), 1e-9));
      }
      // ...and the advance speaks exactly that text.
      fake.finishLast();
      await pumpEventQueue();
      expect(fake.speaks.last.text, fake.prefetched.first.text);
      await finish();
    },
  );

  test(
    'look-ahead runs one sentence at a time and stops on pause, so a '
    'metered engine is not asked for sentences that get thrown away',
    () async {
      final fake = _LiveRateEngine()..prefetchGate = Completer<void>();
      await start(wpm: 200, engine: fake);
      await pumpEventQueue();
      // The second sentence ahead waits until the first is synthesized.
      expect(fake.prefetched, hasLength(1));
      narrator.stop(); // the listener pauses
      fake.prefetchGate!.complete();
      await pumpEventQueue();
      expect(fake.prefetched, hasLength(1));
      await finish();
    },
  );

  test(
    'REGRESSION: a rewind inside the sentence being spoken re-speaks',
    () async {
      await start(wpm: 200);
      final spoken = narrator.currentSentence!;
      await native.boundary(spoken, 6);
      await pumpEventQueue();
      final before = native.speakLog.length;
      // A 15 s rewind that lands on this sentence's own start.
      controller.seekTo(spoken.tokenIndices.first);
      await pumpEventQueue();
      expect(native.speakLog.length, before + 1);
      expect(native.lastSpeak['text'], spoken.text);
      await finish();
    },
  );
}

class _Speak {
  _Speak(this.text, this.rate, this.requestId);
  final String text;
  final double rate;
  final int? requestId;
}

/// A [SpeechEngine] that can retime live audio (like the neural engine).
class _LiveRateEngine implements SpeechEngine, LiveRateControl, SpeechPrefetch {
  _LiveRateEngine({this.accept = true});

  final bool accept;
  final speaks = <_Speak>[];
  final liveRates = <double>[];
  final prefetched = <_Speak>[];
  int stops = 0;

  /// When set, each prefetch waits for it (a slow cloud synthesis).
  Completer<void>? prefetchGate;

  @override
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    prefetched.add(_Speak(text, rate, null));
    await prefetchGate?.future;
  }

  void finishLast() => _finish.add(speaks.last.requestId);

  final _finish = StreamController<int?>.broadcast();
  final _words = StreamController<TtsWordBoundary>.broadcast();
  final _errors = StreamController<String>.broadcast();

  @override
  Stream<int?> get onFinish => _finish.stream;
  @override
  Stream<TtsWordBoundary> get onWordBoundary => _words.stream;
  @override
  Stream<String> get onError => _errors.stream;

  @override
  Future<void> prepare(String locale) async {}

  @override
  Future<bool> speak({
    required String text,
    required double rate,
    int? requestId,
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async {
    speaks.add(_Speak(text, rate, requestId));
    return true;
  }

  @override
  Future<void> stop() async => stops++;

  @override
  Future<bool> setLiveRate(double rate) async {
    if (!accept) return false;
    liveRates.add(rate);
    return true;
  }

  void boundary(_Speak s, int word) {
    final matches = RegExp(r'\S+').allMatches(s.text).toList();
    final m = matches[word];
    _words.add(
      TtsWordBoundary(
        start: m.start,
        end: m.end,
        text: s.text,
        requestId: s.requestId,
      ),
    );
  }
}
