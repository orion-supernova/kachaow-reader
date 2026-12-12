import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../haptics.dart';
import '../theme/ka_skin.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_pressable.dart';

/// The toggle. The component owns the state, the spring (stretching a
/// little while held), the drag and the semantics; the face is the
/// style's ([KaSkin.switchFace]): an inked capsule carrying the pivot dot
/// in Letterpress, a soft capsule that fills with the accent in Lamplit.
class KaSwitch extends StatefulWidget {
  const KaSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  State<KaSwitch> createState() => _KaSwitchState();
}

class _KaSwitchState extends State<KaSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pos = AnimationController(
    vsync: this,
    duration: KaMotion.ease,
    value: widget.value ? 1 : 0,
  );
  bool _held = false;

  @override
  void didUpdateWidget(KaSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      final d = KaMotion.duration(context, KaMotion.ease);
      if (d == Duration.zero) {
        _pos.value = widget.value ? 1 : 0;
      } else {
        _pos.animateTo(
          widget.value ? 1 : 0,
          duration: d,
          curve: Curves.easeOutBack,
        );
      }
    }
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _toggle() {
    final cb = widget.onChanged;
    if (cb == null) return;
    Haptics.tick();
    cb(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: GestureDetector(
          onTapDown: (_) => setState(() => _held = true),
          onTapCancel: () => setState(() => _held = false),
          onTapUp: (_) => setState(() => _held = false),
          onTap: _toggle,
          onHorizontalDragStart: (_) => setState(() => _held = true),
          onHorizontalDragEnd: (d) {
            setState(() => _held = false);
            final v = d.primaryVelocity ?? 0;
            if ((v > 0 && !widget.value) || (v < 0 && widget.value)) {
              _toggle();
            }
          },
          child: Opacity(
            opacity: enabled ? 1 : 0.4,
            child: AnimatedBuilder(
              animation: _pos,
              builder: (context, _) => KaTheme.of(context).skin.switchFace(
                context,
                KaSwitchSpec(t: _pos.value, held: _held, enabled: enabled),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A slider in the Apple manner: a thin rounded track, accent fill, and a
/// large white knob with a soft shadow. Snaps to [divisions] with a haptic
/// detent per step. Optional [leading] / [trailing] widgets sit at the ends
/// (e.g. small and large "A", or dim and bright suns).
class KaSlider extends StatefulWidget {
  const KaSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.leading,
    this.trailing,
    this.onChangeEnd,
    this.semanticLabel,
    this.semanticValue,
    this.semanticFormat,
    this.color,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Widget? leading;
  final Widget? trailing;
  final String? semanticLabel;
  final String? semanticValue;

  /// Spells a value for screen readers (the value after a step up or down
  /// is announced in the same words as [semanticValue]).
  final String Function(double value)? semanticFormat;

  /// Fill colour; defaults to the accent.
  final Color? color;

  @override
  State<KaSlider> createState() => _KaSliderState();
}

class _KaSliderState extends State<KaSlider> {
  bool _dragging = false;

  double _snap(double v) {
    final d = widget.divisions;
    final clamped = v.clamp(widget.min, widget.max);
    if (d == null || d <= 0) return clamped;
    final step = (widget.max - widget.min) / d;
    return widget.min + ((clamped - widget.min) / step).round() * step;
  }

  void _update(double dx, double width) {
    const knob = 28.0;
    final usable = math.max(1.0, width - knob);
    final f = ((dx - knob / 2) / usable).clamp(0.0, 1.0);
    final v = _snap(widget.min + f * (widget.max - widget.min));
    if (v != widget.value) {
      if (widget.divisions != null) Haptics.tick();
      widget.onChanged?.call(v);
    }
  }

  double _stepped(int dir) {
    final d = widget.divisions ?? 20;
    final step = (widget.max - widget.min) / d;
    return _snap(widget.value + step * dir);
  }

  void _nudge(int dir) {
    final v = _stepped(dir);
    widget.onChanged?.call(v);
    widget.onChangeEnd?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final enabled = widget.onChanged != null;
    final fill = widget.color ?? ka.accent;
    final rest = ka.brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.09);
    final span = widget.max - widget.min;
    final f = span == 0
        ? 0.0
        : ((widget.value - widget.min) / span).clamp(0.0, 1.0);

    final track = LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        const knob = 28.0;
        final x = (w - knob) * f;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (d) => _update(d.localPosition.dx, w) : null,
          onTapUp: enabled
              ? (_) => widget.onChangeEnd?.call(widget.value)
              : null,
          onHorizontalDragStart: enabled
              ? (d) {
                  setState(() => _dragging = true);
                  _update(d.localPosition.dx, w);
                }
              : null,
          onHorizontalDragUpdate: enabled
              ? (d) => _update(d.localPosition.dx, w)
              : null,
          onHorizontalDragEnd: enabled
              ? (_) {
                  setState(() => _dragging = false);
                  widget.onChangeEnd?.call(widget.value);
                }
              : null,
          child: SizedBox(
            height: KaA11y.minTarget(context),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  left: knob / 2,
                  right: knob / 2,
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: rest,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Positioned(
                  left: knob / 2,
                  width: math.max(0, x),
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Positioned(
                  left: x,
                  child: AnimatedScale(
                    scale: _dragging ? 1.12 : 1,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    child: Container(
                      width: knob,
                      height: knob,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x29000000),
                            blurRadius: 10,
                            offset: Offset(0, 3),
                          ),
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 1,
                            offset: Offset(0, 0.5),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    // Flutter needs a value with each step preview; callers that spell the
    // value ("250 wpm") pass [semanticFormat] so the previews match it.
    final format = widget.semanticFormat ?? (v) => v.toStringAsFixed(1);
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: widget.semanticValue ?? format(widget.value),
      increasedValue: enabled ? format(_stepped(1)) : null,
      decreasedValue: enabled ? format(_stepped(-1)) : null,
      onIncrease: enabled ? () => _nudge(1) : null,
      onDecrease: enabled ? () => _nudge(-1) : null,
      child: Focus(
        canRequestFocus: enabled,
        onKeyEvent: (node, e) {
          if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
            return KeyEventResult.ignored;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
            _nudge(1);
            return KeyEventResult.handled;
          }
          if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _nudge(-1);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: IconTheme.merge(
            data: IconThemeData(color: ka.inkMuted, size: 18),
            child: Row(
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 10),
                ],
                Expanded(child: track),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 10),
                  widget.trailing!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A choice among two to four options. The component owns the choice,
/// targets and semantics; the face is the style's ([KaSkin.segmented]):
/// words over a hairline with the pivot dot gliding under the chosen one
/// in Letterpress, a soft track with a raised thumb in Lamplit. Labels
/// never truncate silently: they scale down to fit.
class KaSegmented<T> extends StatelessWidget {
  const KaSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.height = 36,
  });

  final T value;
  final List<(T, String)> options;
  final ValueChanged<T>? onChanged;
  final double height;

  @override
  Widget build(BuildContext context) {
    var index = options.indexWhere((o) => o.$1 == value);
    if (index < 0) index = 0;
    // Each segment's hit area spans the platform's minimum touch target.
    final target = math.max(height, KaA11y.minTarget(context));
    return KaTheme.of(context).skin.segmented(
      context,
      KaSegmentedSpec(
        labels: [for (final o in options) o.$2],
        index: index,
        height: height,
        target: target,
        enabled: onChanged != null,
        segment: (i, face) => Semantics(
          button: true,
          selected: i == index,
          inMutuallyExclusiveGroup: true,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onChanged == null || i == index
                  ? null
                  : () {
                      Haptics.tick();
                      onChanged!(options[i].$1);
                    },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: target),
                child: face,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's button, in four weights ([KaButtonStyle]): primary (the one
/// main action on a screen), ink, tonal and plain. The component owns the
/// press (it settles instead of rippling), the target and the label; the
/// face is the style's ([KaSkin.button]): a glowing accent capsule in
/// Lamplit, an ink block led by the pivot dot in Letterpress.
class KaButton extends StatelessWidget {
  const KaButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.glyph,
    this.style = KaButtonStyle.primary,
    this.large = false,
    this.expand = false,
    this.destructive = false,
  });

  final String label;
  final IconData? icon;

  /// A drawn mark instead of [icon] (the Ask mark, the Pro seal).
  final Widget? glyph;
  final VoidCallback? onPressed;
  final KaButtonStyle style;

  /// 54pt tall (hero actions) instead of 46.
  final bool large;

  /// Fill the available width.
  final bool expand;

  /// Tint tonal / plain variants with the accent as a warning.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final skin = ka.skin;
    final feel = skin.buttonPress(ka, style);
    final Widget Function(Color, double)? lead = glyph != null
        ? (color, size) => IconTheme.merge(
            data: IconThemeData(color: color, size: size),
            child: glyph!,
          )
        : icon != null
        ? (color, size) => Icon(icon, size: size, color: color)
        : null;
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: KaPressable(
        onTap: onPressed,
        pressedScale: feel.scale,
        pressedOpacity: feel.opacity,
        borderRadius: BorderRadius.circular(ka.tokens.shape.control),
        semanticLabel: label,
        // The label is the whole announcement: the visible text is not read
        // a second time. The hit area reaches the platform minimum even
        // where the button is drawn smaller. The face hears how far into
        // the press it is (a block can drop onto its shadow).
        builder: (context, pressed) => KaTapTarget(
          width: false,
          child: ExcludeSemantics(
            child: skin.button(
              context,
              KaButtonSpec(
                label: label,
                style: style,
                leading: lead,
                large: large,
                expand: expand,
                destructive: destructive,
                enabled: onPressed != null,
                pressed: onPressed == null ? 0 : pressed,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon button (44pt / 48dp target). [filled] marks a control that
/// floats over art (a fine ring, a soft disc), [selected] a toggle that is
/// on (the pivot dot beneath, an accent disc), [background] paints a solid
/// disc where the glyph has to sit on a photo or cover. The face is the
/// style's ([KaSkin.iconButton]).
class KaIconButton extends StatelessWidget {
  const KaIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.glyph,
    this.filled = false,
    this.size = 38,
    this.iconSize = 20,
    this.color,
    this.background,
    this.selected = false,
  });

  final IconData icon;

  /// A drawn mark instead of [icon] (the Ask mark, the Pro seal).
  final Widget? glyph;
  final VoidCallback? onPressed;
  final String tooltip;

  /// A fine ring around the glyph.
  final bool filled;

  /// Visible ring diameter; the hit target is never below the platform
  /// minimum (44pt on Apple platforms, 48dp elsewhere).
  final double size;
  final double iconSize;
  final Color? color;
  final Color? background;

  /// A selected toggle: the pivot dot sits under the glyph.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final target = math.max(KaA11y.minTarget(context), size);
    return KaPressable(
      onTap: onPressed,
      pressedScale: 0.88,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: selected,
      hoverColor: Colors.transparent,
      child: SizedBox(
        width: target,
        height: target,
        child: Center(
          child: ka.skin.iconButton(
            context,
            KaIconButtonSpec(
              glyph: glyph != null
                  ? (color, size) => IconTheme.merge(
                      data: IconThemeData(color: color, size: size),
                      child: glyph!,
                    )
                  : (color, size) => Icon(icon, size: size, color: color),
              size: size,
              iconSize: iconSize,
              color: color,
              background: background,
              filled: filled,
              selected: selected,
              enabled: onPressed != null,
              target: target,
              band: KaBandScope.of(context),
            ),
          ),
        ),
      ),
    );
  }
}
