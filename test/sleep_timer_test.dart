import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/engine/rsvp_controller.dart';
import 'package:kachaow_reader/engine/rsvp_ticker.dart';
import 'package:kachaow_reader/features/reader/sleep_timer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

Token _token(String text, {bool heading = false}) => Token(
  text: text,
  flags: heading ? TokenFlags.heading : 0,
  orpIndex: 0,
  bionicBoldEnd: 0,
);

/// A ticker the tests never advance; the controller only moves via seekTo.
class _ManualTicker implements RsvpTicker {
  bool _active = false;

  @override
  bool get isActive => _active;
  @override
  void start() => _active = true;
  @override
  void stop() => _active = false;
  @override
  void dispose() {}
}

RsvpController _controller(List<Token> tokens) => RsvpController(
  tokens: tokens,
  settings: const AppSettings(),
  tickerFactory: (_) => _ManualTicker(),
);

void main() {
  test('minute preset counts down and fires', () {
    fakeAsync((async) {
      final c = _controller([_token('a'), _token('b')]);
      var fired = 0;
      final timer = SleepTimerController(controller: c, onFire: () => fired++);

      timer.start(SleepPreset.m5);
      expect(timer.remaining.value, const Duration(minutes: 5));

      async.elapse(const Duration(minutes: 2));
      expect(timer.remaining.value, const Duration(minutes: 3));
      expect(fired, 0);

      async.elapse(const Duration(minutes: 3));
      expect(fired, 1);
      // Fired timers reset themselves to off.
      expect(timer.preset.value, SleepPreset.off);
      expect(timer.remaining.value, isNull);

      timer.dispose();
      c.dispose();
    });
  });

  test('cancel disarms without firing', () {
    fakeAsync((async) {
      final c = _controller([_token('a')]);
      var fired = 0;
      final timer = SleepTimerController(controller: c, onFire: () => fired++);

      timer.start(SleepPreset.m15);
      async.elapse(const Duration(minutes: 1));
      timer.cancel();
      async.elapse(const Duration(minutes: 30));

      expect(fired, 0);
      expect(timer.preset.value, SleepPreset.off);
      timer.dispose();
      c.dispose();
    });
  });

  test('end of chapter fires when the cursor crosses the next heading', () {
    final c = _controller([
      _token('one'),
      _token('two'),
      _token('Chapter', heading: true),
      _token('after'),
    ]);
    var fired = 0;
    final timer = SleepTimerController(controller: c, onFire: () => fired++);

    timer.start(SleepPreset.endOfChapter);
    expect(timer.preset.value, SleepPreset.endOfChapter);

    c.seekTo(1);
    expect(fired, 0);
    c.seekTo(2);
    expect(fired, 1);
    expect(timer.preset.value, SleepPreset.off);

    timer.dispose();
    c.dispose();
  });

  test('restarting replaces the previous preset', () {
    fakeAsync((async) {
      final c = _controller([_token('a')]);
      var fired = 0;
      final timer = SleepTimerController(controller: c, onFire: () => fired++);

      timer.start(SleepPreset.m30);
      timer.start(SleepPreset.m5);
      expect(timer.remaining.value, const Duration(minutes: 5));

      async.elapse(const Duration(minutes: 5));
      expect(fired, 1);
      timer.dispose();
      c.dispose();
    });
  });

  group('adjust (lock-screen / sheet ± buttons)', () {
    test('+5 from off starts a 5-minute countdown that fires', () {
      fakeAsync((async) {
        final c = _controller([_token('a')]);
        var fired = 0;
        final timer = SleepTimerController(controller: c, onFire: () => fired++);

        timer.adjust(SleepTimerController.adjustStep);
        expect(timer.mode, SleepMode.countdown);
        expect(timer.remaining.value, const Duration(minutes: 5));
        expect(timer.preset.value, SleepPreset.m5);

        async.elapse(const Duration(minutes: 5));
        expect(fired, 1);
        timer.dispose();
        c.dispose();
      });
    });

    test('± moves a running countdown without restarting its clock', () {
      fakeAsync((async) {
        final c = _controller([_token('a')]);
        var fired = 0;
        final timer = SleepTimerController(controller: c, onFire: () => fired++);

        timer.start(SleepPreset.m15);
        async.elapse(const Duration(minutes: 2));
        timer.adjust(SleepTimerController.adjustStep);
        expect(timer.remaining.value, const Duration(minutes: 18));
        timer.adjust(-SleepTimerController.adjustStep);
        timer.adjust(-SleepTimerController.adjustStep);
        expect(timer.remaining.value, const Duration(minutes: 8));
        expect(timer.preset.value, SleepPreset.m5);

        async.elapse(const Duration(minutes: 8));
        expect(fired, 1);
        timer.dispose();
        c.dispose();
      });
    });

    test('− below zero switches the timer off without firing', () {
      fakeAsync((async) {
        final c = _controller([_token('a')]);
        var fired = 0;
        final timer = SleepTimerController(controller: c, onFire: () => fired++);

        timer.start(SleepPreset.m5);
        async.elapse(const Duration(minutes: 1));
        timer.adjust(-SleepTimerController.adjustStep);
        expect(timer.mode, SleepMode.off);
        expect(timer.remaining.value, isNull);
        async.elapse(const Duration(minutes: 10));
        expect(fired, 0);
        timer.dispose();
        c.dispose();
      });
    });

    test('end of chapter + 5 becomes a countdown from the chapter time left',
        () {
      fakeAsync((async) {
        final c = _controller([_token('a'), _token('H', heading: true)]);
        final timer = SleepTimerController(controller: c, onFire: () {});
        timer.chapterRemainingEstimate = () =>
            const Duration(minutes: 6, seconds: 10);

        timer.start(SleepPreset.endOfChapter);
        timer.adjust(SleepTimerController.adjustStep);
        expect(timer.mode, SleepMode.countdown);
        // 6:10 rounds up to 7 minutes, plus 5.
        expect(timer.remaining.value, const Duration(minutes: 12));
        // The chapter watch is gone: crossing the heading no longer fires.
        c.seekTo(1);
        expect(timer.mode, SleepMode.countdown);
        timer.dispose();
        c.dispose();
      });
    });

    test('countdowns cap at four hours', () {
      fakeAsync((async) {
        final c = _controller([_token('a')]);
        final timer = SleepTimerController(controller: c, onFire: () {});
        for (var i = 0; i < 60; i++) {
          timer.adjust(SleepTimerController.adjustStep);
        }
        expect(timer.remaining.value, SleepTimerController.maxCountdown);
        timer.dispose();
        c.dispose();
      });
    });

    test('changes notifies for preset and remaining edits', () {
      fakeAsync((async) {
        final c = _controller([_token('a')]);
        final timer = SleepTimerController(controller: c, onFire: () {});
        var notified = 0;
        timer.changes.addListener(() => notified++);
        timer.adjust(SleepTimerController.adjustStep);
        expect(notified, greaterThan(0));
        final before = notified;
        async.elapse(const Duration(seconds: 1));
        expect(notified, greaterThan(before)); // the tick
        expect(
          timer.endsAt(now: DateTime(2026))!,
          DateTime(2026).add(timer.remaining.value!),
        );
        timer.dispose();
        c.dispose();
      });
    });
  });
}
