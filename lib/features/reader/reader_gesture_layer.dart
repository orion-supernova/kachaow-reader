import 'package:flutter/material.dart';

import '../../engine/rsvp_controller.dart';

/// Translates touch gestures into RSVP controls:
///
///  * tap — play / pause
///  * swipe up — WPM + step
///  * swipe down — WPM − step (or open Book View when paused)
///  * horizontal drag — scrub token-by-token   *(position gesture)*
///  * quick horizontal flick — previous / next sentence   *(position gesture)*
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
    this.onPositionJump,
  });

  final RsvpController controller;
  final VoidCallback onOpenBook;
  final Widget child;

  /// When false, horizontal scrub / sentence-fling are ignored (tap and
  /// vertical swipes still work — they never move position).
  final bool positionGesturesEnabled;

  /// Called after a gesture moved the cursor, with the index it was at before
  /// the gesture, so the caller can present an "undo" affordance.
  final void Function(int previousIndex)? onPositionJump;

  @override
  State<ReaderGestureLayer> createState() => _ReaderGestureLayerState();
}

class _ReaderGestureLayerState extends State<ReaderGestureLayer> {
  static const double _scrubPixelsPerToken = 7;
  static const double _flingVelocity = 700;
  static const double _verticalSwipeVelocity = 300;

  int _scrubStartIndex = 0;
  double _dragDx = 0;
  bool _wasPlaying = false;

  @override
  Widget build(BuildContext context) {
    final positionOn = widget.positionGesturesEnabled;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.controller.toggle,
      onHorizontalDragStart: positionOn ? _onHDragStart : null,
      onHorizontalDragUpdate: positionOn ? _onHDragUpdate : null,
      onHorizontalDragEnd: positionOn ? _onHDragEnd : null,
      onVerticalDragEnd: _onVDragEnd,
      child: widget.child,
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

  void _onVDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0;
    if (velocity.abs() < _verticalSwipeVelocity) return;
    final step = widget.controller.settings.wpmStep;
    if (velocity < 0) {
      // Swipe up: faster.
      widget.controller.adjustWpm(step);
    } else {
      // Swipe down: open Book View when paused, else slow down.
      if (!widget.controller.isPlaying) {
        widget.onOpenBook();
      } else {
        widget.controller.adjustWpm(-step);
      }
    }
  }
}
