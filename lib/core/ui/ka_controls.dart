import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../haptics.dart';
import '../theme/ka_theme.dart';
import '../theme/ka_tokens.dart';
import 'ka_a11y.dart';
import 'ka_pressable.dart';

/// A switch with Apple proportions (51 × 31) in the app's colours: the
/// track fills with the accent, the white knob slides on a soft spring and
/// stretches a little while held.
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
    final off = ka.brightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.10);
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
                final track = Color.lerp(off, ka.accent, t)!;
                const w = 51.0, h = 31.0, pad = 2.0;
                final knobH = h - pad * 2;
                final knobW = knobH + (_held ? 7 : 0);
                final x = pad + (w - pad * 2 - knobW) * _pos.value;
                return SizedBox(
                  width: w,
                  height: h,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: track,
                            borderRadius: BorderRadius.circular(h / 2),
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 140),
                        left: x,
                        top: pad,
                        width: knobW,
                        height: knobH,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(knobH / 2),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x26000000),
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                              BoxShadow(
                                color: Color(0x0F000000),
                                blurRadius: 1,
                                offset: Offset(0, 1),
                              ),
                            ],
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

/// A segmented control with a sliding thumb (Apple's design, the app's
/// palette): a recessed track, the selected segment on a raised card that
/// glides between options. Labels never truncate silently: they scale down
/// to fit.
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
    final dark = ka.brightness == Brightness.dark;
    final trackColor = dark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    // Dark: a lit pane of the raised surface (a white wash reads grey and
    // flat); light: paper white with a soft lift.
    final thumbColor = dark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.1),
            ka.surfaceRaised,
          )
        : Colors.white;
    var index = options.indexWhere((o) => o.$1 == value);
    if (index < 0) index = 0;
    final n = options.length;
    // The track is drawn [height] tall; each segment's hit area spans the
    // platform's minimum touch target around it.
    final target = math.max(height, KaA11y.minTarget(context));
    return LayoutBuilder(
      builder: (context, c) {
        final segW = (c.maxWidth - 4) / n;
        return SizedBox(
          height: target,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: height,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: trackColor,
                  borderRadius: BorderRadius.circular(height / 2.6),
                ),
                child: Stack(
                  children: [
                    AnimatedPositioned(
                      duration: KaMotion.duration(context, KaMotion.slow),
                      curve: KaMotion.glide,
                      left: segW * index,
                      top: 0,
                      bottom: 0,
                      width: segW,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: thumbColor,
                          borderRadius: BorderRadius.circular(height / 2.6 - 2),
                          border: dark
                              ? Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  width: 0.6,
                                )
                              : null,
                          boxShadow: dark
                              ? null
                              : const [
                                  BoxShadow(
                                    color: Color(0x1F000000),
                                    blurRadius: 8,
                                    offset: Offset(0, 3),
                                  ),
                                  BoxShadow(
                                    color: Color(0x0A000000),
                                    blurRadius: 1,
                                    offset: Offset(0, 1),
                                  ),
                                ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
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
                                    horizontal: 6,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: AnimatedDefaultTextStyle(
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      style: ka.ui(
                                        size: 13,
                                        weight: i == index
                                            ? FontWeight.w600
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
  /// Solid accent: the one primary action on a screen.
  primary,

  /// Solid ink (inverted): a strong neutral action.
  ink,

  /// A soft tinted fill: secondary actions.
  tonal,

  /// Text only, accent coloured.
  plain,
}

/// The app's button: a rounded capsule with an optional leading icon, in
/// one of [KaButtonStyle]'s weights. Presses scale instead of rippling.
class KaButton extends StatelessWidget {
  const KaButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = KaButtonStyle.primary,
    this.large = false,
    this.expand = false,
    this.destructive = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final KaButtonStyle style;

  /// 54pt tall (hero actions) instead of 44.
  final bool large;

  /// Fill the available width.
  final bool expand;

  /// Tint tonal / plain variants with the accent as a warning.
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final (Color bg, Color fg) = switch (style) {
      KaButtonStyle.primary => (ka.accentFill, Colors.white),
      KaButtonStyle.ink => (ka.ink, ka.canvas),
      KaButtonStyle.tonal => (
        destructive
            ? ka.accent.withValues(alpha: dark ? 0.18 : 0.10)
            : (dark
                  ? Colors.white.withValues(alpha: 0.09)
                  : Colors.black.withValues(alpha: 0.055)),
        destructive ? ka.accent : ka.ink,
      ),
      KaButtonStyle.plain => (Colors.transparent, ka.accent),
    };
    final h = large ? 54.0 : 44.0;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[
          Icon(icon, size: large ? 20 : 18, color: fg),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ka.ui(
              size: large ? 16.5 : 15,
              weight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: KaPressable(
        onTap: onPressed,
        pressedScale: 0.96,
        pressedOpacity: 0.85,
        borderRadius: BorderRadius.circular(h / 2),
        semanticLabel: label,
        // The label is the whole announcement: the visible text is not read
        // a second time. The hit area reaches the platform minimum even
        // where the capsule is drawn smaller.
        child: KaTapTarget(
          width: false,
          child: ExcludeSemantics(
            child: Container(
              height: h,
              padding: EdgeInsets.symmetric(horizontal: large ? 26 : 18),
              decoration: BoxDecoration(
                color: bg,
                // The primary action is lit from above: the fill settles a
                // shade deeper toward its foot, so it reads as a pressable
                // object, not a printed stripe. It only ever darkens from
                // [accentFill], so white text keeps AA everywhere on it.
                gradient: style == KaButtonStyle.primary
                    ? LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [bg, bg, Color.lerp(bg, Colors.black, 0.1)!],
                        stops: const [0, 0.4, 1],
                      )
                    : null,
                borderRadius: BorderRadius.circular(h / 2),
                boxShadow: style == KaButtonStyle.primary
                    ? KaShadows.glow(ka.accent, strength: dark ? 0.55 : 0.85)
                    : null,
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// A round icon button (44pt / 48dp target) with an optional soft fill: the
/// toolbar control everywhere (library header, reader chrome, sheets).
class KaIconButton extends StatelessWidget {
  const KaIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.filled = true,
    this.size = 38,
    this.iconSize = 19,
    this.color,
    this.background,
    this.selected = false,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;

  /// Sit on a soft circular fill (the default) or bare.
  final bool filled;

  /// Visible circle diameter; the hit target is never below the platform
  /// minimum (44pt on Apple platforms, 48dp elsewhere).
  final double size;
  final double iconSize;
  final Color? color;
  final Color? background;

  /// Selected toggles show in accent.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final bg =
        background ??
        (selected
            ? ka.accent.withValues(alpha: dark ? 0.22 : 0.12)
            : dark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.05));
    final fg = color ?? (selected ? ka.accent : ka.ink);
    final target = math.max(KaA11y.minTarget(context), size);
    return KaPressable(
      onTap: onPressed,
      pressedScale: 0.9,
      tooltip: tooltip,
      semanticLabel: tooltip,
      selected: selected,
      hoverColor: Colors.transparent,
      child: SizedBox(
        width: target,
        height: target,
        child: Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: filled ? bg : null,
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: iconSize,
              color: onPressed == null ? fg.withValues(alpha: 0.35) : fg,
            ),
          ),
        ),
      ),
    );
  }
}
