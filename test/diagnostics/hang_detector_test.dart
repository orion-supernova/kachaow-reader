import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/log/hang_detector.dart';

void main() {
  test('reports a gap over the threshold while in the foreground', () {
    var now = DateTime(2026, 12, 12);
    final hangs = <Duration>[];
    final d = HangDetector(clock: () => now, onHang: hangs.add)
      ..foreground = true;
    addTearDown(d.dispose);

    now = now.add(const Duration(milliseconds: 500));
    d.beat();
    now = now.add(const Duration(milliseconds: 1900));
    d.beat();
    expect(hangs, isEmpty);

    now = now.add(const Duration(milliseconds: 3200));
    d.beat();
    expect(hangs, [const Duration(milliseconds: 3200)]);

    // The next gap is measured from the late beat.
    now = now.add(const Duration(milliseconds: 400));
    d.beat();
    expect(hangs, hasLength(1));
  });

  test('ignores time spent in the background', () {
    var now = DateTime(2026, 12, 12);
    final hangs = <Duration>[];
    final d = HangDetector(clock: () => now, onHang: hangs.add)
      ..foreground = true;
    addTearDown(d.dispose);

    d.foreground = false;
    now = now.add(const Duration(minutes: 10));
    d.beat(); // a frame while hidden: not measured
    d.foreground = true;
    now = now.add(const Duration(milliseconds: 300));
    d.beat();
    expect(hangs, isEmpty);
  });

  test('its own tick keeps beating without frames', () {
    fakeAsync((async) {
      final hangs = <Duration>[];
      final d = HangDetector(
        clock: () => async.getClock(DateTime(2026)).now(),
        onHang: hangs.add,
      )..foreground = true;
      async.elapse(const Duration(seconds: 10));
      expect(hangs, isEmpty);
      d.dispose();
    });
  });
}
