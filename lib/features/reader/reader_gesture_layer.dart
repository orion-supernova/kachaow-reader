import 'package:flutter/material.dart';

import '../../engine/rsvp_controller.dart';

/// Translates touch gestures into RSVP controls:
///
///  * tap — play / pause
///  * swipe up / down — WPM ± step (down while paused opens Cruise Mode)
///  * horizontal drag — scrub token-by-token
///  * quick horizontal flick — jump to previous / next sentence
class ReaderGestureLayer extends StatefulWidget {
  const ReaderGestureLayer({
    super.key,
    required this.controller,
    required this.onOpenCruise,
    required this.child,
  });

  final RsvpController controller;
  final VoidCallback onOpenCruise;
  final Widget child;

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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.controller.toggle,
      onHorizontalDragStart: _onHDragStart,
      onHorizontalDragUpdate: _onHDragUpdate,
      onHorizontalDragEnd: _onHDragEnd,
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
      // Swipe down: slower, or open Cruise Mode when paused.
      if (!widget.controller.isPlaying) {
        widget.onOpenCruise();
      } else {
        widget.controller.adjustWpm(-step);
      }
    }
  }
}
