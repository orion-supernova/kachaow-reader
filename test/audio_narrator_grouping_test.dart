import 'dart:async';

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

/// Engines that render their own audio (the on-device voices) get short
/// sentences of one paragraph grouped into one utterance, and a pause
/// context with each. These tests pin that the narrator's invariants
/// (start at the cursor, monotonic advance, external seeks re-speak, rate
/// re-queue, prefetch == what is spoken next) hold for grouped utterances.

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

class _Speak {
  _Speak(this.text, this.rate, this.requestId, this.breakAfter);
  final String text;
  final double rate;
  final int? requestId;
  final SpeechBreak breakAfter;
}

class _AudioEngine implements SpeechEngine, SpeechPrefetch, UtterancePlanning {
  _AudioEngine({this.groups = true});

  bool groups;

  @override
  bool get groupsShortSentences => groups;

  final speaks = <_Speak>[];
  final prefetched = <_Speak>[];
  int stops = 0;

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
    speaks.add(_Speak(text, rate, requestId, breakAfter));
    return true;
  }

  @override
  Future<void> prefetch(
    String text,
    double rate, {
    SpeechBreak breakAfter = SpeechBreak.sentence,
  }) async => prefetched.add(_Speak(text, rate, null, breakAfter));

  @override
  Future<void> stop() async => stops++;

  void finishLast() => _finish.add(speaks.last.requestId);

  /// The voice reaches word [word] of the last utterance.
  void boundary(int word) {
    final s = speaks.last;
    final m = RegExp(r'\S+').allMatches(s.text).toList()[word];
    _words.add(
      TtsWordBoundary(
        start: m.start,
        end: m.end,
        text: s.text,
        requestId: s.requestId,
      ),
    );
  }

  /// The voice has finished; only the trailing pause is left.
  void endOfVoice() {
    final s = speaks.last;
    _words.add(
      TtsWordBoundary(
        start: s.text.length,
        end: s.text.length,
        text: '',
        requestId: s.requestId,
      ),
    );
  }
}

/// Paragraph 1: three short sentences, then a long one. Paragraph 2: two
/// short ones. A heading before paragraph 2.
List<Token> _book() => Tokenizer(FrequencySet.empty()).tokenize([
  RawBlock('Hiç iyi değil. Neden geldin? Bilmem.'),
  RawBlock(
    'Sonra kapıyı yavaşça açtı ve uzun koridorun sonundaki odaya doğru '
    'hiç acele etmeden, adımlarını sayarak yürümeye başladı, çünkü '
    'karanlıkta ne bulacağını bilmiyordu ve bu belirsizlik onu hem '
    'korkutuyor hem de merakla dolduruyordu.',
  ),
  RawBlock('İkinci Bölüm', kind: BlockKind.heading, level: 1),
  RawBlock('Sabah oldu. Kuşlar öttü.'),
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Token> tokens;
  late RsvpController controller;
  AudioNarrator? narrator;
  late _AudioEngine engine;
  var wpm = 200;

  int startOf(String word) => tokens.indexWhere((t) => t.text == word);

  Future<void> start({int at = 0, bool groups = true}) async {
    tokens = _book();
    engine = _AudioEngine(groups: groups);
    controller = RsvpController(
      tokens: tokens,
      settings: AppSettings(readingMode: ReaderMode.audio, targetWpm: wpm),
      startIndex: at,
      tickerFactory: (_) => _NoopTicker(),
    );
    narrator = AudioNarrator(
      controller: controller,
      engine: engine,
      isActive: () => true,
      speechRate: () => controller.settings.targetWpm / 350,
      locale: () => 'tr',
      rateSettle: Duration.zero,
    );
    controller.play();
    await narrator!.start();
    await pumpEventQueue();
  }

  tearDown(() {
    narrator?.dispose();
    narrator = null;
    wpm = 200;
  });

  group('SpokenSentence.build grouping', () {
    test('short sentences of one paragraph become one utterance', () {
      tokens = _book();
      final s = SpokenSentence.build(tokens, 0, groupShortSentences: true);
      expect(s.text, 'Hiç iyi değil. Neden geldin? Bilmem.');
      expect(s.breakAfter, SpeechBreak.paragraph);
      // Without grouping: one sentence, another sentence follows.
      final one = SpokenSentence.build(tokens, 0);
      expect(one.text, 'Hiç iyi değil.');
      expect(one.breakAfter, SpeechBreak.sentence);
    });

    test('never across a paragraph, never into or out of a heading', () {
      tokens = _book();
      final bilmem = startOf('Bilmem.');
      final s = SpokenSentence.build(tokens, bilmem, groupShortSentences: true);
      expect(s.text, 'Bilmem.');
      final heading = startOf('İkinci');
      final h = SpokenSentence.build(
        tokens,
        heading,
        groupShortSentences: true,
      );
      expect(h.text, 'İkinci Bölüm');
      expect(h.breakAfter, SpeechBreak.heading);
      // The long paragraph's sentence is followed by a heading: a section
      // break, the longest pause.
      final long = SpokenSentence.build(
        tokens,
        startOf('Sonra'),
        groupShortSentences: true,
      );
      expect(long.breakAfter, SpeechBreak.section);
    });

    test('the budget is respected: a long sentence is never appended', () {
      final ts = Tokenizer(FrequencySet.empty()).tokenize([
        RawBlock(
          'Evet. Sonra kapıyı yavaşça açtı ve uzun koridorun sonundaki '
          'odaya doğru hiç acele etmeden, adımlarını sayarak yürümeye '
          'başladı, çünkü karanlıkta ne bulacağını bilmiyordu ve bu '
          'belirsizlik onu hem korkutuyor hem de merakla dolduruyordu, '
          'üstelik ayak sesleri taş duvarlarda yankılanıyordu.',
        ),
      ]);
      final s = SpokenSentence.build(ts, 0, groupShortSentences: true);
      expect(s.text, 'Evet.');
      expect(s.text.length, lessThanOrEqualTo(SpokenSentence.groupMaxChars));
    });

    test('a group built from mid-sentence starts at the cursor', () {
      tokens = _book();
      final neden = startOf('Neden');
      final s = SpokenSentence.build(
        tokens,
        neden + 1,
        groupShortSentences: true,
      );
      expect(s.text, 'geldin? Bilmem.');
      expect(s.tokenIndices.first, neden + 1);
    });

    test('char offsets map back to the right tokens across sentences', () {
      tokens = _book();
      final s = SpokenSentence.build(tokens, 0, groupShortSentences: true);
      final bilmem = s.text.indexOf('Bilmem.');
      expect(s.findTokenIndexForCharOffset(bilmem), startOf('Bilmem.'));
    });
  });

  group('narration with grouping', () {
    test('speaks the group, then advances past ALL of it', () async {
      await start();
      expect(engine.speaks.single.text, 'Hiç iyi değil. Neden geldin? Bilmem.');
      expect(engine.speaks.single.breakAfter, SpeechBreak.paragraph);
      engine.finishLast();
      await pumpEventQueue();
      expect(engine.speaks.last.text, startsWith('Sonra kapıyı'));
      expect(controller.index, startOf('Sonra'));
    });

    test(
      'word boundaries inside the group walk the cursor monotonically',
      () async {
        await start();
        final seen = <int>[];
        for (var w = 0; w < 6; w++) {
          engine.boundary(w);
          await pumpEventQueue();
          seen.add(controller.index);
        }
        for (var i = 1; i < seen.length; i++) {
          expect(seen[i], greaterThan(seen[i - 1]));
        }
        // The second sentence's words light their own tokens.
        expect(seen[3], startOf('Neden'));
        expect(engine.speaks, hasLength(1)); // no restart
      },
    );

    test('pause mid-group resumes from the cursor word (regrouped)', () async {
      await start();
      engine.boundary(4); // "geldin?"
      await pumpEventQueue();
      controller.pause();
      narrator!.stop();
      controller.play();
      await narrator!.start();
      await pumpEventQueue();
      expect(engine.speaks.last.text, 'geldin? Bilmem.');
    });

    test('pausing in the trailing pause resumes at the next utterance, '
        'not on the last word again', () async {
      await start();
      engine.boundary(5); // "Bilmem."
      engine.endOfVoice();
      await pumpEventQueue();
      controller.pause();
      narrator!.stop();
      expect(controller.index, startOf('Sonra'));
      controller.play();
      await narrator!.start();
      await pumpEventQueue();
      expect(engine.speaks.last.text, startsWith('Sonra kapıyı'));
    });

    test(
      'an external seek into the middle of the group re-speaks from there',
      () async {
        await start();
        controller.seekTo(startOf('Neden'));
        await pumpEventQueue();
        expect(engine.speaks.last.text, 'Neden geldin? Bilmem.');
      },
    );

    test(
      'an external seek in the trailing pause is honoured, not overridden',
      () async {
        await start();
        engine.endOfVoice();
        await pumpEventQueue();
        final target = startOf('Sabah');
        controller.seekTo(target);
        await pumpEventQueue();
        expect(engine.speaks.last.text, 'Sabah oldu. Kuşlar öttü.');
        expect(controller.index, target);
      },
    );

    test(
      'a rate change re-queues the rest of the group at the next word',
      () async {
        await start();
        engine.boundary(2); // "değil."
        await pumpEventQueue();
        controller.setTargetWpm(260);
        await pumpEventQueue();
        engine.boundary(3); // "Neden" starts
        await pumpEventQueue();
        expect(engine.speaks.last.text, 'Neden geldin? Bilmem.');
        expect(engine.speaks.last.rate, closeTo(260 / 350, 1e-9));
      },
    );

    test('the prefetch is exactly what is spoken next', () async {
      await start();
      expect(engine.prefetched, hasLength(2));
      expect(engine.prefetched[0].text, startsWith('Sonra kapıyı'));
      expect(engine.prefetched[0].breakAfter, SpeechBreak.section);
      expect(engine.prefetched[1].text, 'İkinci Bölüm');
      expect(engine.prefetched[1].breakAfter, SpeechBreak.heading);
      engine.finishLast();
      await pumpEventQueue();
      expect(engine.speaks.last.text, engine.prefetched.first.text);
      expect(engine.speaks.last.breakAfter, engine.prefetched.first.breakAfter);
    });

    test(
      'engines that do not ask for grouping get one sentence at a time',
      () async {
        await start(groups: false);
        expect(engine.speaks.single.text, 'Hiç iyi değil.');
        expect(engine.speaks.single.breakAfter, SpeechBreak.sentence);
      },
    );

    test('progress is strictly monotonic through the whole book', () async {
      await start();
      var last = -1;
      var guard = 0;
      while (controller.isPlaying && guard++ < 50) {
        final spoken = narrator!.currentSentence!;
        expect(spoken.tokenIndices.first, greaterThan(last));
        last = spoken.tokenIndices.last;
        engine.finishLast();
        await pumpEventQueue();
      }
      expect(last, tokens.length - 1);
      expect(controller.isPlaying, isFalse);
    });
  });
}
