import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../haptics.dart';

/// The app's touch feedback, in place of Material's ink ripple: the target
/// eases down to [pressedScale] and dims slightly while held, then springs
/// back. On desktop it also shows a click cursor and a soft hover wash, and
/// it is keyboard-focusable (Space / Enter activate).
///
/// Every custom control in the kit sits on this, so the whole app answers a
/// touch the same quiet way.
class KaPressable extends StatefulWidget {
  const KaPressable({
    super.key,
    this.child,
    this.builder,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.pressedOpacity = 0.72,
    this.haptic = true,
    this.borderRadius,
    this.hoverColor,
    this.semanticLabel,
    this.selected,
    this.tooltip,
    this.behavior = HitTestBehavior.opaque,
  }) : assert(
         (child == null) != (builder == null),
         'Give a child or a builder.',
       );

  final Widget? child;

  /// Builds the content for how far into a press it is (0 at rest, 1 held
  /// down, eased), for a face that moves only a part of itself (a block
  /// dropping onto its shadow, a glow dimming). In place of [child].
  final Widget Function(BuildContext context, double pressed)? builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Scale while pressed (1 = no scale, e.g. for full-width rows).
  final double pressedScale;

  /// Opacity while pressed.
  final double pressedOpacity;

  /// Fire a light haptic on tap.
  final bool haptic;

  /// Shape of the hover / focus wash.
  final BorderRadius? borderRadius;

  /// Desktop hover wash; defaults to a faint ink tint.
  final Color? hoverColor;

  final String? semanticLabel;
  final bool? selected;
  final String? tooltip;
  final HitTestBehavior behavior;

  @override
  State<KaPressable> createState() => _KaPressableState();
}

class _KaPressableState extends State<KaPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 90),
    reverseDuration: const Duration(milliseconds: 260),
  );
  bool _hover = false;
  bool _focus = false;

  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _down() {
    if (_enabled) _press.forward();
  }

  void _up() {
    if (_press.isAnimating && _press.status == AnimationStatus.forward) {
      // Let a quick tap register visibly before springing back.
      _press.forward().whenComplete(() {
        if (mounted) _press.reverse();
      });
    } else {
      _press.reverse();
    }
  }

  void _tap() {
    if (widget.haptic) Haptics.tap();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final wash =
        widget.hoverColor ??
        DefaultTextStyle.of(context).style.color?.withValues(alpha: 0.06) ??
        const Color(0x0F000000);
    final hover = BoxDecoration(
      color: (_hover || _focus) && _enabled ? wash : null,
      borderRadius: widget.borderRadius,
    );
    Widget child = AnimatedBuilder(
      animation: _press,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_press.value);
        final scale = 1 - (1 - widget.pressedScale) * t;
        final opacity = 1 - (1 - widget.pressedOpacity) * t;
        final content = widget.builder == null
            ? child!
            : DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: hover,
                child: widget.builder!(context, t),
              );
        return Opacity(
          opacity: opacity,
          child: Transform.scale(scale: scale, child: content),
        );
      },
      child: widget.child == null
          ? null
          : DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: hover,
              child: widget.child,
            ),
    );

    child = FocusableActionDetector(
      enabled: widget.onTap != null,
      mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _tap();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: widget.behavior,
        onTapDown: (_) => _down(),
        onTapUp: (_) => _up(),
        onTapCancel: _up,
        onTap: widget.onTap == null ? null : _tap,
        onLongPress: widget.onLongPress == null
            ? null
            : () {
                Haptics.press();
                _up();
                widget.onLongPress!();
              },
        child: child,
      ),
    );

    child = Semantics(
      button: true,
      enabled: _enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: child,
    );
    if (widget.tooltip != null) {
      child = Tooltip(message: widget.tooltip, child: child);
    }
    return child;
  }
}
