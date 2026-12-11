import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// A page turn's drag passed its slop: where the finger went down and where
/// it is now (both local). The turn's direction is the sign of the
/// horizontal distance between them.
typedef PageDragStartCallback = void Function(Offset down, Offset at);

/// Recognizes the one-finger, mostly horizontal drag that turns a page.
///
/// Unlike [HorizontalDragGestureRecognizer] (which follows whichever finger
/// moved last and accepts any drag with enough horizontal travel), this one
/// is built for a page held between finger and thumb:
///
///  * **One finger only.** It follows the first pointer and nothing else.
///    A second finger anywhere on the surface spoils the whole touch
///    sequence: before the slop the drag quietly gives up (so a pinch never
///    starts a turn), after it [onCancel] fires (the page settles back) and
///    nothing more is reported until every finger has lifted.
///  * **Horizontal only.** The direction is decided once, when the finger
///    first leaves the slop: within 45° of horizontal it is a page turn,
///    otherwise it is rejected outright so vertical gestures go elsewhere.
///    Winning the arena by default (every rival gave up) doesn't start a
///    turn either — only a horizontal move does.
///  * **Not from the left screen edge**, which belongs to the route's
///    swipe-back gesture.
///
/// [multiTouch] tells the surface's tap and long-press handlers that the
/// current touch sequence had more than one finger, so they can ignore it.
class PageTurnDragRecognizer extends OneSequenceGestureRecognizer {
  PageTurnDragRecognizer({super.debugOwner, this.leftEdgeGuard = 22});

  /// Touches starting this close to the screen's left edge (global x) are
  /// never page turns.
  final double leftEdgeGuard;

  PageDragStartCallback? onStart;

  /// The finger moved (local position, unclamped — it may be off-screen).
  ValueChanged<Offset>? onUpdate;

  /// The finger lifted; its velocity in local pixels per second.
  ValueChanged<Velocity>? onEnd;

  /// The turn was taken away: a second finger, a cancelled pointer.
  VoidCallback? onCancel;

  int? _pointer;
  Offset _downLocal = Offset.zero;
  Offset _downGlobal = Offset.zero;
  Offset _lastLocal = Offset.zero;
  VelocityTracker? _tracker;

  /// The finger left the slop horizontally.
  bool _decided = false;

  /// The arena gave us the pointer.
  bool _won = false;

  /// [onStart] has fired; [onUpdate] / [onEnd] / [onCancel] follow.
  bool _started = false;

  /// Fingers down on the surface that are not (or no longer) the turning
  /// one. A new turn can't begin until they have all lifted.
  final Set<int> _others = {};
  bool _spoiled = false;

  /// The current (or last) touch sequence had two or more fingers.
  bool get multiTouch => _spoiled;

  /// A turn is in hand.
  bool get dragging => _started;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && (event.buttons & kPrimaryButton) != 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null || _others.isNotEmpty) {
      // A second finger: never part of a turn, and it ends the one in hand.
      _watch(event.pointer);
      _spoil();
      return;
    }
    _spoiled = false;
    if (event.position.dx <= leftEdgeGuard) {
      _watch(event.pointer); // the route's back swipe
      return;
    }
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _downLocal = event.localPosition;
    _downGlobal = event.position;
    _lastLocal = event.localPosition;
    _decided = _won = _started = false;
    _tracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.localPosition);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      _tracker?.addPosition(event.timeStamp, event.localPosition);
      _lastLocal = event.localPosition;
      if (_started) {
        invokeCallback<void>(
          'onUpdate',
          () => onUpdate?.call(event.localPosition),
        );
        return;
      }
      if (_decided) return; // waiting on the arena
      final moved = event.position - _downGlobal;
      if (moved.distance <= computeHitSlop(event.kind, gestureSettings)) {
        return;
      }
      if (moved.dx.abs() <= moved.dy.abs()) {
        // Mostly vertical: not ours.
        _drop();
        return;
      }
      _decided = true;
      if (_won) {
        _start();
      } else {
        resolve(GestureDisposition.accepted);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      final started = _started;
      final velocity = _tracker?.getVelocity() ?? Velocity.zero;
      _drop();
      if (!started) return;
      if (event is PointerCancelEvent) {
        invokeCallback<void>('onCancel', () => onCancel?.call());
      } else {
        invokeCallback<void>('onEnd', () => onEnd?.call(velocity));
      }
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer != _pointer || _won) return;
    _won = true;
    // Only a horizontal move starts a turn, never winning by default.
    if (_decided && !_started) _start();
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _pointer && !_started) _drop(reject: false);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  void _start() {
    _started = true;
    final at = _lastLocal;
    invokeCallback<void>('onStart', () => onStart?.call(_downLocal, at));
  }

  /// Lets go of the turning finger. With [reject] the arena hears we're no
  /// longer interested (so a tap or long-press can have it); harmless once
  /// the arena has been decided. Not from [rejectGesture], where the arena
  /// has already let us go.
  void _drop({bool reject = true}) {
    final p = _pointer;
    if (p == null) return;
    _pointer = null;
    _tracker = null;
    _decided = _won = _started = false;
    if (reject) resolve(GestureDisposition.rejected);
    stopTrackingPointer(p);
  }

  void _spoil() {
    _spoiled = true;
    final p = _pointer;
    if (p == null) return;
    final started = _started;
    _drop();
    _watch(p); // still down: no new turn until it lifts
    if (started) invokeCallback<void>('onCancel', () => onCancel?.call());
  }

  void _watch(int pointer) {
    if (_others.add(pointer)) {
      GestureBinding.instance.pointerRouter.addRoute(pointer, _onOther);
    }
  }

  void _onOther(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      GestureBinding.instance.pointerRouter.removeRoute(
        event.pointer,
        _onOther,
      );
      _others.remove(event.pointer);
    }
  }

  @override
  void dispose() {
    for (final p in _others) {
      GestureBinding.instance.pointerRouter.removeRoute(p, _onOther);
    }
    _others.clear();
    super.dispose();
  }

  @override
  String get debugDescription => 'page turn drag';
}
