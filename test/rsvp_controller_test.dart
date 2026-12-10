import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/pacing.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/engine/speed_ramp.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

class FakeTicker implements RsvpTicker {
  FakeTicker(this.onTick);
  final TickCallback onTick;
  bool _active = false;
  Duration _elapsed = Duration.zero;

  @override
  bool get isActive => _active;
  @override
  void start() {
    _active = true;
    _elapsed = Duration.zero;
  }

  @override
  void stop() => _active = false;
  @override
  void dispose() {}

  /// Emits a frame [ms] after the previous one.
  void advanceMs(double ms) {
    if (!_active) return;
    _elapsed += Duration(microseconds: (ms * 1000).round());
    onTick(_elapsed);
  }
}

List<Token> tokensFrom(String text) => Tokenizer(
  FrequencySet(const ['the', 'a', 'of', 'and']),
).tokenize([RawBlock(text)]);

void main() {
  group('pacing math', () {
    const settings = AppSettings(targetWpm: 300);
    const pacing = PacingCalculator(settings);

    test('base duration is 60000 / wpm', () {
      expect(PacingCalculator.baseMillis(300), 200);
      expect(PacingCalculator.baseMillis(600), 100);
    });

    test('sentence-ending punctuation stretches the word', () {
      final tokens = tokensFrom('cat dog.');
      final plain = pacing.durationMillis(tokens[0], 300);
      final ending = pacing.durationMillis(tokens[1], 300);
      // "dog." carries the 2.2x sentence-end multiplier.
      expect(ending / plain, closeTo(2.2, 0.001));
    });

    test('long words stretch by the length multiplier', () {
      final long = tokensFrom('extraordinary').first; // 13 letters
      // 1.5x length * (sentence-end 2.2x, last token) = 3.3x base.
      final base = PacingCalculator.baseMillis(300);
      expect(pacing.durationMillis(long, 300), closeTo(base * 1.5 * 2.2, 0.01));
    });

    test('frequent words are faster', () {
      final tokens = tokensFrom('the cat');
      final freqMul = pacing.multiplierFor(tokens[0]); // "the" is frequent
      expect(freqMul, closeTo(0.75, 0.001));
    });
  });

  group('speed ramp', () {
    test('starts at half target (min 100) and eases to target', () {
      final ramp = SpeedRamp(targetWpm: 400, rampSeconds: 2);
      expect(ramp.startWpm, 200);
      expect(ramp.wpmAt(0), 200);
      expect(ramp.wpmAt(2), 400);
      expect(ramp.wpmAt(1), lessThan(400));
      expect(ramp.wpmAt(1), greaterThan(200));
    });

    test('floor of 100 wpm for slow targets', () {
      final ramp = SpeedRamp(targetWpm: 150, rampSeconds: 2);
      expect(ramp.startWpm, 100);
    });

    test('targets below the floor start at target (no inverted ramp)', () {
      final ramp = SpeedRamp(targetWpm: 80, rampSeconds: 2);
      expect(ramp.startWpm, 80);
      expect(ramp.wpmAt(0), 80);
      expect(ramp.wpmAt(1), 80);
    });
  });

  group('controller playback', () {
    late FakeTicker ticker;
    RsvpController build(String text, {AppSettings? settings}) {
      return RsvpController(
        tokens: tokensFrom(text),
        settings: settings ?? const AppSettings(targetWpm: 300, rampSeconds: 0),
        tickerFactory: (cb) => ticker = FakeTicker(cb),
      );
    }

    test('advances one token after its duration elapses', () {
      final c = build('one two three four five six');
      c.play();
      expect(c.index, 0);
      // At 300 WPM, "one" (frequent? no) plain word ≈ 200ms.
      ticker.advanceMs(60000 / 300); // 200ms
      expect(c.index, 1);
      c.dispose();
    });

    test('user WPM changes write through so they persist', () {
      final c = build('one two three');
      AppSettings? persisted;
      c.onUserSettingsChange = (s) => persisted = s;

      c.adjustWpm(50); // 300 → 350
      expect(c.settings.targetWpm, 350);
      expect(persisted?.targetWpm, 350, reason: 'host is told to persist it');

      // A settings push from the store (not a user action) must NOT re-fire
      // the write-through — that would loop.
      persisted = null;
      c.updateSettings(c.settings.copyWith(themeId: KaThemeId.velocity));
      expect(persisted, isNull);
      c.dispose();
    });

    test('remainder carries across advances (no drift)', () {
      final c = build(
        'aa bb cc dd ee ff gg hh',
        settings: const AppSettings(targetWpm: 300, rampSeconds: 0),
      );
      c.play();
      // 250ms frames vs 200ms words: every 4 frames = 5 words.
      for (var i = 0; i < 4; i++) {
        ticker.advanceMs(250);
      }
      // 1000ms of budget / 200ms per word = 5 advances.
      expect(c.index, 5);
      c.dispose();
    });

    test('pause stops advancing and zeroes budget', () {
      final c = build('one two three four');
      c.play();
      ticker.advanceMs(100); // half a word of budget
      c.pause();
      expect(c.isPlaying, isFalse);
      ticker.advanceMs(1000); // ignored while paused
      expect(c.index, 0);
      c.dispose();
    });

    test('reaches the end and finishes', () {
      final c = build('alpha beta gamma');
      c.play();
      for (var i = 0; i < 10; i++) {
        ticker.advanceMs(300);
      }
      expect(c.index, c.length - 1);
      expect(c.isFinished, isTrue);
      expect(c.isPlaying, isFalse);
      c.dispose();
    });

    test('resume rewinds by the lookback count', () {
      // Plain 5-letter words: no number/frequency/length multipliers.
      final c = build(
        'alpha bravo cargo delta ergot flint given honor izmir',
        settings: const AppSettings(
          targetWpm: 600,
          rampSeconds: 0,
          lookbackWords: 3,
        ),
      );
      c.play();
      for (var i = 0; i < 5; i++) {
        ticker.advanceMs(100); // 600 WPM → 100ms/word
      }
      final before = c.index;
      expect(before, 5);
      c.pause();
      c.play(); // should rewind 3
      expect(c.index, before - 3);
      c.dispose();
    });

    test('sentence navigation jumps to boundaries', () {
      final c = build('One two three. Four five six. Seven eight.');
      // Move into the middle of the second sentence.
      c.seekTo(4); // "five"
      c.rewindSentence();
      expect(c.currentToken!.indexInSentence, 0);
      expect(c.currentToken!.text, 'Four');
      c.skipSentence();
      expect(c.currentToken!.text, 'Seven');
      c.dispose();
    });

    test('currentIndex notifier fires once per advance', () {
      final c = build('a b c d e');
      var fires = 0;
      c.currentIndex.addListener(() => fires++);
      c.play();
      ticker.advanceMs(200);
      ticker.advanceMs(200);
      expect(fires, 2);
      c.dispose();
    });
  });
}
