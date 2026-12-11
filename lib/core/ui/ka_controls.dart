import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../haptics.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_ink.dart';
import 'ka_pressable.dart';

/// The toggle: an inked capsule. Off, a keyline with a hollow dot at rest
/// on the left; on, the capsule fills with ink and the pivot dot slides to
/// the right (on a small spring, stretching a little while held). Still
/// reads as a switch at a glance; never the platform's green pill.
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
    duration: const Duration(milliseconds: 260),
    value: widget.value ? 1 : 0,
  );
  bool _held = false;

  @override
  void didUpdateWidget(KaSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      _pos.animateTo(widget.value ? 1 : 0, curve: Curves.easeOutBack);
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
    final ka = KaTheme.of(context);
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
              builder: (context, _) {
                final t = _pos.value.clamp(0.0, 1.0);
                // An inked capsule: off, a keyline with a hollow dot at
                // rest on the left; on, filled with ink, the pivot dot
                // carried to the right.
                const w = 48.0, h = 28.0, pad = 5.0;
                final knob = h - pad * 2;
                final knobW = knob + (_held ? 5 : 0);
                final x = pad + (w - pad * 2 - knobW) * _pos.value;
                final fill = Color.lerp(
                  ka.ink.withValues(alpha: 0),
                  ka.ink,
                  t,
                )!;
                final edge = Color.lerp(ka.inkMuted, ka.ink, t)!;
                return SizedBox(
                  width: w,
                  height: h,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: fill,
                            border: Border.all(
                              color: edge,
                              width: KaRules.rule * 1.2,
                            ),
                            borderRadius: BorderRadius.circular(h / 2),
                          ),
                        ),
                      ),
                      Positioned(
                        left: x,
                        top: pad,
                        width: knobW,
                        height: knob,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: t > 0.5 ? ka.accent : null,
                            border: t > 0.5
                                ? null
                                : Border.all(color: ka.inkMuted, width: 1.4),
                            borderRadius: BorderRadius.circular(knob / 2),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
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

/// A segmented choice set as type: the options as words along a hairline,
/// the chosen one in ink with the pivot dot beneath it, gliding to a new
/// choice; the others in muted ink. Labels never truncate silently: they
/// scale down to fit.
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
    final ka = KaTheme.of(context);
    var index = options.indexWhere((o) => o.$1 == value);
    if (index < 0) index = 0;
    final n = options.length;
    // Each segment's hit area spans the platform's minimum touch target.
    final target = math.max(height, KaA11y.minTarget(context));
    return LayoutBuilder(
      builder: (context, c) {
        final segW = c.maxWidth / n;
        return SizedBox(
          height: target + KaRules.dot,
          child: Stack(
            children: [
              Positioned(
                left: 0,
                right: 0,
                bottom: KaRules.dot / 2,
                child: const KaRule.hairline(),
              ),
              AnimatedPositioned(
                duration: KaMotion.duration(context, KaMotion.slow),
                curve: KaMotion.glide,
                left: segW * index + segW / 2 - KaRules.dot / 2,
                bottom: 0,
                width: KaRules.dot,
                height: KaRules.dot,
                child: const KaPivotDot(),
              ),
              Positioned.fill(
                bottom: KaRules.dot,
                child: Row(
                  children: [
                    for (final (i, (v, label)) in options.indexed)
                      Expanded(
                        child: Semantics(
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
                                      onChanged!(v);
                                    },
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: KaSpace.xs + 2,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: AnimatedDefaultTextStyle(
                                      duration: KaMotion.duration(
                                        context,
                                        KaMotion.quick,
                                      ),
                                      style: ka.ui(
                                        size: 14,
                                        weight: i == index
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: i == index
                                            ? ka.ink
                                            : ka.inkMuted,
                                      ),
                                      child: Text(label, maxLines: 1),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Button variants for [KaButton].
enum KaButtonStyle {
  /// An ink-filled block with the label reversed out and the pivot dot
  /// before it: the one primary action on a screen.
  primary,

  /// The same ink block without the dot: a strong action that isn't the
  /// screen's main one (a dialog's confirm beside a primary elsewhere).
  ink,

  /// A ruled outline (a hairline frame, square-shouldered): secondary
  /// actions beside a primary.
  tonal,

  /// Type alone, led by the pivot dot (a ring until pressed), never
  /// underlined: quiet links ("Try a free classic").
  plain,
}

/// The app's button. Printed, not glossy: an ink block (primary), a ruled
/// frame (tonal) or a word with the dot (plain). Square shoulders with a
/// barely-there radius, the label in the UI face; presses settle instead
/// of rippling.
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
    final block = style == KaButtonStyle.primary || style == KaButtonStyle.ink;
    final Color fg = switch (style) {
      KaButtonStyle.primary || KaButtonStyle.ink => ka.canvas,
      KaButtonStyle.tonal => destructive ? ka.accent : ka.ink,
      KaButtonStyle.plain => destructive ? ka.accent : ka.ink,
    };
    final h = large ? 54.0 : 46.0;
    final leading = glyph != null
        ? IconTheme.merge(
            data: IconThemeData(color: fg, size: large ? 20 : 18),
            child: glyph!,
          )
        : icon != null
        ? Icon(icon, size: large ? 19 : 17, color: fg)
        : null;
    final dotFirst =
        style == KaButtonStyle.primary || style == KaButtonStyle.plain;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (dotFirst && leading == null) ...[
          KaPivotDot(
            size: 7,
            hollow: style == KaButtonStyle.plain && !destructive,
          ),
          const SizedBox(width: KaSpace.s + 2),
        ],
        if (leading != null) ...[leading, const SizedBox(width: KaSpace.s + 1)],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka
                .ui(size: large ? 16.5 : 15, weight: FontWeight.w600, color: fg)
                .copyWith(letterSpacing: 0.15, decoration: TextDecoration.none),
          ),
        ),
      ],
    );
    final Decoration? decoration = switch (style) {
      KaButtonStyle.primary || KaButtonStyle.ink => BoxDecoration(
        color: ka.ink,
        borderRadius: BorderRadius.circular(KaRadius.button),
      ),
      KaButtonStyle.tonal => BoxDecoration(
        borderRadius: BorderRadius.circular(KaRadius.button),
        border: Border.all(
          color: destructive ? ka.accent : ka.ink.withValues(alpha: 0.75),
          width: KaRules.rule,
        ),
      ),
      KaButtonStyle.plain => null,
    };
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: KaPressable(
        onTap: onPressed,
        pressedScale: block ? 0.97 : 0.98,
        pressedOpacity: block ? 0.88 : 0.6,
        borderRadius: BorderRadius.circular(KaRadius.button),
        semanticLabel: label,
        // The label is the whole announcement: the visible text is not read
        // a second time. The hit area reaches the platform minimum even
        // where the button is drawn smaller.
        child: KaTapTarget(
          width: false,
          child: ExcludeSemantics(
            child: Container(
              height: style == KaButtonStyle.plain ? null : h,
              constraints: style == KaButtonStyle.plain
                  ? BoxConstraints(minHeight: KaA11y.minTarget(context))
                  : null,
              padding: EdgeInsets.symmetric(
                horizontal: style == KaButtonStyle.plain
                    ? KaSpace.xs
                    : (large ? KaSpace.xxl + 2 : KaSpace.xl),
              ),
              decoration: decoration,
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon button (44pt / 48dp target). In the Ink & Light system it is a
/// glyph in ink with no disc behind it; [filled] draws a fine ring instead
/// (a control floating over art), [selected] marks it with the pivot dot
/// beneath. [background] still paints a solid disc where the glyph has to
/// sit on a photo or cover.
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
    final fg = color ?? ka.ink;
    final shown = onPressed == null ? fg.withValues(alpha: 0.35) : fg;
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
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
                border: filled && background == null
                    ? Border.all(
                        color: ka.ink.withValues(alpha: 0.28),
                        width: KaRules.hairline,
                      )
                    : null,
              ),
              alignment: Alignment.center,
              child: glyph != null
                  ? IconTheme.merge(
                      data: IconThemeData(color: shown, size: iconSize),
                      child: glyph!,
                    )
                  : Icon(icon, size: iconSize, color: shown),
            ),
            if (selected)
              Positioned(
                bottom: (target - size) / 2 - 1,
                child: const KaPivotDot(size: 5),
              ),
          ],
        ),
      ),
    );
  }
}
