import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/audio_narrator.dart';
import 'package:kachaow_reader/features/reader/speech_engine.dart';
import 'package:kachaow_reader/features/reader/tts_service.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

/// End-to-end narration tests over a fake native TTS: the real [TtsService]
/// talks to a mocked platform channel, and "native" events are injected back
/// through the binary messenger. This is the suite that would have caught
/// the same-sentence loop (a sentence-ordinal passed where a token index was
/// expected) — the narrator must make strictly monotonic progress.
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
            return <String>[];
          case 'getVoices':
            return <dynamic>[];
          default:
            return true;
        }
      },
    );
  }

  final TestWidgetsFlutterBinding binding;

  /// Every speak call's arguments, in order.
  final speakLog = <Map<String, dynamic>>[];
  int stopCount = 0;

  Map<String, dynamic> get lastSpeak => speakLog.last;

  /// Injects a native→Dart event as the platform would deliver it.
  Future<void> emit(String method, Object? args) async {
    await binding.defaultBinaryMessenger.handlePlatformMessage(
      _channelName,
      _codec.encodeMethodCall(MethodCall(method, args)),
      (_) {},
    );
  }

  Future<void> finishUtterance() =>
      emit('onFinish', {'requestId': lastSpeak['requestId']});
}

/// A book of [count] distinct sentences ("Sen0 alpha beta end." etc. — the
/// tokenizer only splits sentences when the next token opens uppercase), so
/// any repeated or out-of-order speak is unambiguous in assertions.
List<Token> _book({int count = 30}) =>
    Tokenizer(FrequencySet.empty()).tokenize([
      RawBlock(
        [for (var i = 0; i < count; i++) 'Sen$i alpha beta end.'].join(' '),
      ),
    ]);

/// The sentence text for ordinal [sentence], derived independently of
/// SpokenSentence so the test can't share a bug with the code under test.
String _sentenceText(List<Token> tokens, int sentence) => tokens
    .where((t) => t.sentenceIndex == sentence)
    .map((t) => t.text)
    .join(' ');

int _sentenceStart(List<Token> tokens, int sentence) =>
    tokens.indexWhere((t) => t.sentenceIndex == sentence);

/// The tail of a sentence, from token [from] to the sentence's last token.
String _sentenceTextFrom(List<Token> tokens, int from) {
  final sentence = tokens[from].sentenceIndex;
  final words = <String>[];
  for (var i = from; i < tokens.length && tokens[i].sentenceIndex == sentence; i++) {
    words.add(tokens[i].text);
  }
  return words.join(' ');
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeNativeTts native;
  late TtsService tts;
  late RsvpController controller;
  late AudioNarrator narrator;
  late List<Token> tokens;

  Future<void> setUpNarrator({int startSentence = 0}) async {
    native = _FakeNativeTts(binding);
    tts = TtsService();
    await tts.initialize();
    tokens = _book();
    controller = RsvpController(
      tokens: tokens,
      settings: const AppSettings(readingMode: ReaderMode.audio),
      startIndex: _sentenceStart(tokens, startSentence),
      tickerFactory: (_) => _NoopTicker(),
    );
    narrator = AudioNarrator(
      controller: controller,
      engine: SystemSpeechEngine(tts: tts, selectedVoiceId: () => null),
      isActive: () => true,
      speechRate: () => 1.0,
      locale: () => 'en',
    );
    controller.play();
    await narrator.start();
    await pumpEventQueue();
  }

  Future<void> tearDownNarrator() async {
    narrator.dispose();
    controller.dispose();
  }

  test('REGRESSION: sentences advance strictly monotonically from a deep '
      'position (the same-sentence loop)', () async {
    // Deep in the book: sentence 20 — where the old sentence-ordinal-as-
    // token-index bug rebuilt an early sentence and looped forever.
    await setUpNarrator(startSentence: 20);

    expect(native.lastSpeak['text'], _sentenceText(tokens, 20));

    for (var expected = 21; expected < 26; expected++) {
      await native.finishUtterance();
      await pumpEventQueue();
      expect(
        native.lastSpeak['text'],
        _sentenceText(tokens, expected),
        reason: 'finish of sentence ${expected - 1} must speak $expected',
      );
    }
    // No sentence was ever spoken twice.
    final spokenTexts = native.speakLog.map((s) => s['text']).toList();
    expect(spokenTexts.toSet().length, spokenTexts.length);
    await tearDownNarrator();
  });

  test('word boundaries move the cursor within the sentence and never '
      'restart speech', () async {
    await setUpNarrator(startSentence: 5);
    final speaksBefore = native.speakLog.length;
    final spoken = narrator.currentSentence!;

    // Boundary at the LAST word of the sentence.
    await native.emit('onWordBoundary', {
      'start': spoken.charStartOffsets.last,
      'end': spoken.charEndOffsets.last,
      'text': spoken.text,
      'requestId': native.lastSpeak['requestId'],
    });
    await pumpEventQueue();

    expect(controller.index, spoken.tokenIndices.last);
    expect(native.speakLog.length, speaksBefore);
    await tearDownNarrator();
  });

  test('REGRESSION: resuming after a pause continues from the cursor word, '
      'not the start of the sentence', () async {
    await setUpNarrator(startSentence: 5);
    final spoken = narrator.currentSentence!;
    expect(native.lastSpeak['text'], _sentenceText(tokens, 5));

    // Speech reaches the 3rd word; the cursor follows it there.
    await native.emit('onWordBoundary', {
      'start': spoken.charStartOffsets[2],
      'end': spoken.charEndOffsets[2],
      'text': spoken.text,
      'requestId': native.lastSpeak['requestId'],
    });
    await pumpEventQueue();
    final pausedAt = spoken.tokenIndices[2];
    expect(controller.index, pausedAt);

    // Pause, then play — as the reader does on a playback change.
    controller.pause();
    narrator.stop();
    await pumpEventQueue();
    controller.play();
    await narrator.start();
    await pumpEventQueue();

    expect(
      native.lastSpeak['text'],
      _sentenceTextFrom(tokens, pausedAt),
      reason: 'resume must speak only the remainder of the sentence',
    );
    expect(native.lastSpeak['text'], isNot(_sentenceText(tokens, 5)));
    await tearDownNarrator();
  });

  test('resuming mid-sentence still advances to the next sentence on finish',
      () async {
    await setUpNarrator(startSentence: 5);
    final spoken = narrator.currentSentence!;
    await native.emit('onWordBoundary', {
      'start': spoken.charStartOffsets[2],
      'end': spoken.charEndOffsets[2],
      'text': spoken.text,
      'requestId': native.lastSpeak['requestId'],
    });
    await pumpEventQueue();

    controller.pause();
    narrator.stop();
    controller.play();
    await narrator.start();
    await pumpEventQueue();

    // The partial utterance ends at the same sentence end, so the advance
    // target is unchanged: sentence 6, never a replay of 5.
    await native.finishUtterance();
    await pumpEventQueue();
    expect(native.lastSpeak['text'], _sentenceText(tokens, 6));
    await tearDownNarrator();
  });

  test('an external seek while speaking re-speaks at the new sentence', () async {
    await setUpNarrator(startSentence: 5);
    final speaksBefore = native.speakLog.length;

    controller.skipSentence();
    await pumpEventQueue();

    expect(native.stopCount, greaterThan(0));
    expect(native.speakLog.length, speaksBefore + 1);
    expect(native.lastSpeak['text'], _sentenceText(tokens, 6));
    await tearDownNarrator();
  });

  test('events from a superseded request are ignored', () async {
    await setUpNarrator(startSentence: 5);
    final staleId = native.lastSpeak['requestId'];

    controller.skipSentence(); // supersedes the request for sentence 5
    await pumpEventQueue();
    final speaksAfterSkip = native.speakLog.length;
    expect(native.lastSpeak['text'], _sentenceText(tokens, 6));

    // A late finish from the displaced sentence-5 utterance must not
    // advance or re-speak anything.
    await native.emit('onFinish', {'requestId': staleId});
    await pumpEventQueue();
    expect(native.speakLog.length, speaksAfterSkip);
    expect(native.lastSpeak['text'], _sentenceText(tokens, 6));
    await tearDownNarrator();
  });

  test('finishing the last sentence pauses instead of speaking again', () async {
    await setUpNarrator(startSentence: 29);
    expect(native.lastSpeak['text'], _sentenceText(tokens, 29));
    final speaksBefore = native.speakLog.length;

    await native.finishUtterance();
    await pumpEventQueue();

    expect(controller.isPlaying, isFalse);
    expect(native.speakLog.length, speaksBefore);
    expect(controller.index, controller.length - 1);
    await tearDownNarrator();
  });
}
