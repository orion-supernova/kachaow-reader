import 'package:flutter/material.dart';

/// Accessibility helpers shared by the kit: the platform's minimum touch
/// target and a wrapper that grows a small control's hit area to it without
/// changing how the control looks.
///
/// See docs/accessibility.md for what the app checks and why.
abstract final class KaA11y {
  /// Apple's Human Interface Guidelines minimum (iOS, iPadOS, macOS).
  static const double appleTarget = 44;

  /// Material's minimum (Android and the rest).
  static const double materialTarget = 48;

  /// The smallest a tappable control may be on this platform: 44pt on
  /// Apple platforms, 48dp elsewhere.
  static double minTarget(BuildContext context) =>
      switch (Theme.of(context).platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => appleTarget,
        _ => materialTarget,
      };

  /// Whether a screen reader (VoiceOver, TalkBack) or switch control is
  /// driving the app.
  static bool assistive(BuildContext context) =>
      MediaQuery.maybeAccessibleNavigationOf(context) ?? false;
}

/// Centers [child] in a box at least [KaA11y.minTarget] on each side, so a
/// compact control (a 32pt pill, a text link) is still easy to hit. The
/// child keeps its own size and look; only the transparent hit area grows.
///
/// Put this *inside* the tappable (so the extra area receives the tap),
/// with an opaque hit test behaviour on the detector.
class KaTapTarget extends StatelessWidget {
  const KaTapTarget({
    super.key,
    required this.child,
    this.alignment = Alignment.center,
    this.width = true,
    this.height = true,
  });

  final Widget child;
  final AlignmentGeometry alignment;

  /// Which axes to grow (a full-width row only needs height).
  final bool width;
  final bool height;

  @override
  Widget build(BuildContext context) {
    final min = KaA11y.minTarget(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: width ? min : 0,
        minHeight: height ? min : 0,
      ),
      child: Align(
        alignment: alignment,
        widthFactor: 1,
        heightFactor: 1,
        child: child,
      ),
    );
  }
}
