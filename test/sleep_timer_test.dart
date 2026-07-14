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
}
