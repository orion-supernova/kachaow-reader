import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays its child out at [childSize] and shows it centred in whatever
/// space it is given, scaled down (never up) to fit.
///
/// The paged reader keeps showing the pages it already set while a window
/// is being resized (a live drag, the macOS full-screen animation, an iPad
/// rotation): re-paginating on every frame of the resize would drop frames
/// and make the text jump. When [childSize] equals the incoming size —
/// the normal case — this is a pass-through with no transform at all.
class ResizeLetterbox extends SingleChildRenderObjectWidget {
  const ResizeLetterbox({super.key, required this.childSize, super.child});

  /// The size the child was set for.
  final Size childSize;

  @override
  RenderResizeLetterbox createRenderObject(BuildContext context) =>
      RenderResizeLetterbox(childSize);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderResizeLetterbox renderObject,
  ) {
    renderObject.childSize = childSize;
  }
}

class RenderResizeLetterbox extends RenderProxyBox {
  RenderResizeLetterbox(this._childSize);

  Size _childSize;
  Size get childSize => _childSize;
  set childSize(Size value) {
    if (value == _childSize) return;
    _childSize = value;
    markNeedsLayout();
  }

  double _scale = 1;
  Offset _shift = Offset.zero;

  bool get _identity => _scale == 1 && _shift == Offset.zero;

  Matrix4 get _transform => Matrix4.identity()
    ..translateByDouble(_shift.dx, _shift.dy, 0, 1)
    ..scaleByDouble(_scale, _scale, 1, 1);

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = constraints.biggest;
    final child = this.child;
    _scale = 1;
    _shift = Offset.zero;
    if (child == null) return;
    if (_childSize == size || _childSize.isEmpty) {
      child.layout(BoxConstraints.tight(size));
      return;
    }
    child.layout(BoxConstraints.tight(_childSize));
    _scale = math.min(
      1.0,
      math.min(
        size.width / _childSize.width,
        size.height / _childSize.height,
      ),
    );
    _shift = Offset(
      (size.width - _childSize.width * _scale) / 2,
      (size.height - _childSize.height * _scale) / 2,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    if (_identity) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer is TransformLayer ? layer as TransformLayer : null,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null) return false;
    if (_identity) return child.hitTest(result, position: position);
    return result.addWithPaintTransform(
      transform: _transform,
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (!_identity) transform.multiply(_transform);
  }
}
