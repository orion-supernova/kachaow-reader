import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../engine/rsvp_controller.dart';
import 'a11y/reader_a11y.dart';
import '../../core/theme/ka_tokens.dart';

/// The route's swipe-back gesture owns the left screen edge: drags starting
/// there are never claimed by the scrubber, so going back stays possible from
/// inside the reader — and an edge swipe can't accidentally move the reading
/// position either.
class _EdgeAwareHorizontalDragGestureRecognizer
    extends HorizontalDragGestureRecognizer {
  static const double _backGestureEdge = 32;

  @override
  bool isPointerAllowed(PointerEvent event) {
    if (event.position.dx <= _backGestureEdge) return false;
    return super.isPointerAllowed(event);
  }
}

/// Translates touch gestures into RSVP controls:
///
///  * tap — play / pause
///  * swipe down (while paused) — open Book view; the stage follows the
///    finger with a rubber-band drop and commits past a threshold
///  * horizontal drag — scrub token-by-token   *(position gesture)*
///  * quick horizontal flick — previous / next sentence   *(position gesture)*
///
/// WPM is changed with the on-screen +/− buttons (and ↑/↓ keys), not swipes.
///
/// Position gestures move the reading cursor, so they can lose your place by
/// accident. They are disabled ([positionGesturesEnabled] false) while playing
/// (Focus Mode) or when the reader's scrub lock is on; when they do move the
/// cursor, [onPositionJump] fires with the pre-gesture index so the caller can
/// offer an undo.
class ReaderGestureLayer extends StatefulWidget {
  const ReaderGestureLayer({
    super.key,
    required this.controller,
    required this.onOpenBook,
    required this.child,
    this.positionGesturesEnabled = true,
    this.positionLocked = false,
    this.onPositionJump,
    this.describeSentence = true,
  });

  final RsvpController controller;
  final VoidCallback onOpenBook;
  final Widget child;

  /// When false, horizontal scrub / sentence-fling are ignored (tap and
  /// vertical swipes still work — they never move position).
  final bool positionGesturesEnabled;

  /// The manual scrub lock. Stricter than [positionGesturesEnabled]: while
  /// locked the ONLY gesture that works is tap-to-pause — taps can't start
  /// playback (that's the play button's job) and the swipe-down-to-Book
  /// pull is off too.
  final bool positionLocked;

  /// Called after a gesture moved the cursor, with the index it was at before
  /// the gesture, so the caller can present an "undo" affordance.
  final void Function(int previousIndex)? onPositionJump;

  /// Screen readers hear the sentence at the cursor (the flash stages);
  /// false where the stage's own text is readable (Guided's book).
  final bool describeSentence;

  @override
  State<ReaderGestureLayer> createState() => _ReaderGestureLayerState();
}

class _ReaderGestureLayerState extends State<ReaderGestureLayer>
    with SingleTickerProviderStateMixin {
  static const double _scrubPixelsPerToken = 7;
  static const double _flingVelocity = 700;
  static const double _verticalSwipeVelocity = 300;

  /// Finger travel (raw px) past which releasing opens the Book view.
  static const double _openThreshold = 110;

  int _scrubStartIndex = 0;
  double _dragDx = 0;
  bool _wasPlaying = false;

  /// Raw downward finger travel of the current pull; 0 when idle.
  double _pull = 0;

  /// Whether the pull has crossed the commit threshold (for the one-shot
  /// haptic as the finger arms/disarms it).
  bool _armed = false;

  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: KaMotion.base,
  );
  Animatable<double>? _settleTween;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final tween = _settleTween;
      if (tween != null) {
        setState(() => _pull = tween.evaluate(_settle));
      }
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final positionOn = widget.positionGesturesEnabled;
    // Rubber-band: the stage trails the finger and eases off as it travels,
    // fading slightly so the gesture reads as "peeling away to the book".
    final drop = 44 * (1 - math.exp(-_pull / 160));
    final fade = (1 - _pull / 600).clamp(0.6, 1.0);
    // The horizontal scrubber uses a raw, edge-aware recognizer so left-edge
    // drags fall through to the route's swipe-back gesture instead of being
    // claimed in the arena and silently eaten.
    // Screen readers get the stage's actions by name from [StageSemantics];
    // the raw drags would only surface as unlabelled scroll actions.
    return StageSemantics(
      controller: widget.controller,
      onOpenBook: widget.onOpenBook,
      describeSentence: widget.describeSentence,
      positionLocked: widget.positionLocked,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          if (positionOn)
            _EdgeAwareHorizontalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  _EdgeAwareHorizontalDragGestureRecognizer
                >(
                  _EdgeAwareHorizontalDragGestureRecognizer.new,
                  (recognizer) => recognizer
                    ..onStart = _onHDragStart
                    ..onUpdate = _onHDragUpdate
                    ..onEnd = _onHDragEnd,
                ),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: () {
            // Locked: a tap may only pause. Starting playback is reserved for
            // the explicit play button.
            if (widget.positionLocked && !widget.controller.isPlaying) return;
            Haptics.press();
            widget.controller.toggle();
          },
          onVerticalDragStart: _onVDragStart,
          onVerticalDragUpdate: _onVDragUpdate,
          onVerticalDragEnd: _onVDragEnd,
          child: Transform.translate(
            offset: Offset(0, drop),
            child: Opacity(opacity: fade, child: widget.child),
          ),
        ),
      ),
    );
  }

  void _onHDragStart(DragStartDetails d) {
    _wasPlaying = widget.controller.isPlaying;
    if (_wasPlaying) widget.controller.pause();
    _scrubStartIndex = widget.controller.index;
    _dragDx = 0;
  }

  void _onHDragUpdate(DragUpdateDetails d) {
    _dragDx += d.delta.dx;
    final tokenDelta = (_dragDx / _scrubPixelsPerToken).round();
    widget.controller.seekTo(_scrubStartIndex + tokenDelta);
  }

  void _onHDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    // Fast release velocity = a flick → sentence navigation, regardless of
    // distance covered. A slow, controlled drag keeps its scrubbed
    // position. This is the standard scrub-vs-swipe disambiguation.
    if (velocity.abs() > _flingVelocity) {
      Haptics.tick();
      widget.controller.seekTo(_scrubStartIndex); // undo the live scrub
      if (velocity > 0) {
        widget.controller.rewindSentence();
      } else {
        widget.controller.skipSentence();
      }
    }
    // Announce any net move so the reader can offer an undo.
    if (widget.controller.index != _scrubStartIndex) {
      widget.onPositionJump?.call(_scrubStartIndex);
    }
    if (_wasPlaying) widget.controller.play();
  }

  // ---- Swipe down → Book view -----------------------------------------

  bool get _pullEnabled =>
      !widget.controller.isPlaying && !widget.positionLocked;

  void _onVDragStart(DragStartDetails d) {
    if (!_pullEnabled) return;
    _settle.stop();
    _settleTween = null;
    _armed = false;
  }

  void _onVDragUpdate(DragUpdateDetails d) {
    if (!_pullEnabled) return;
    final next = math.max(0.0, _pull + d.delta.dy);
    final nowArmed = next >= _openThreshold;
    if (nowArmed != _armed) {
      _armed = nowArmed;
      Haptics.tick(); // detent as the pull arms (or slides back under)
    }
    setState(() => _pull = next);
  }

  void _onVDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    if (_pullEnabled &&
        (_pull >= _openThreshold || velocity > _verticalSwipeVelocity)) {
      Haptics.press();
      setState(() => _pull = 0);
      _armed = false;
      widget.onOpenBook(); // the mode switcher animates the book in
      return;
    }
    _springBack();
  }

  void _springBack() {
    if (_pull == 0) return;
    _armed = false;
    _settleTween = Tween(
      begin: _pull,
      end: 0.0,
    ).chain(CurveTween(curve: Curves.easeOutCubic));
    _settle.forward(from: 0);
  }
}
