import 'package:flutter/scheduler.dart';

/// Abstraction over the frame clock so the controller can be driven by a
/// real vsync [Ticker] in the app and by a fake in tests.
abstract interface class RsvpTicker {
  void start();
  void stop();
  bool get isActive;
  void dispose();
}

typedef TickCallback = void Function(Duration elapsed);

/// Production ticker bound to the display refresh via a [TickerProvider]
/// (60/120 Hz). This is the Flutter equivalent of iOS `CADisplayLink` /
/// Android `Choreographer`.
class FlutterRsvpTicker implements RsvpTicker {
  FlutterRsvpTicker(TickerProvider vsync, TickCallback onTick)
    : _ticker = vsync.createTicker(onTick);

  final Ticker _ticker;

  @override
  bool get isActive => _ticker.isActive;

  @override
  void start() {
    if (!_ticker.isActive) _ticker.start();
  }

  @override
  void stop() {
    if (_ticker.isActive) _ticker.stop(canceled: true);
  }

  @override
  void dispose() {
    // Ticker.dispose() asserts the ticker is not active; stop first so
    // disposing mid-playback (e.g. leaving the reader while playing) is safe.
    if (_ticker.isActive) _ticker.stop(canceled: true);
    _ticker.dispose();
  }
}
