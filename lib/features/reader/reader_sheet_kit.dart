import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/format/letter_case.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';

/// Shared pieces for the reader's sheets (menu, Themes & Settings,
/// Contents, Search, the notebook and the note editor), built on the Ka
/// kit: one presentation helper that is a bottom sheet on phones and a
/// floating panel on wide windows, plus the small rows and states the
/// sheets have in common.

/// Where a reader panel floats on a wide window.
enum ReaderPanelPlacement {
  /// Beside the control that opened it, like a popover (above a button
  /// in the bottom bar, below one near the top). Without a known control,
  /// at the top-right of the window.
  topTrailing,

  /// Centred, for focused tasks (the note editor).
  center,
}

/// True when the reader shows its sheets as floating panels.
bool readerPanelsFloat(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;

/// Opens a reader sheet: [showKaSheet] (grabber, rounded raised card) on
/// phones and tablets in portrait; on a wide window a floating panel of
/// [panelWidth] near the reader's controls, with a hairline, a soft shadow
/// and a quick scale-and-fade entrance.
Future<T?> showReaderPanel<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double panelWidth = 420,
  double maxHeightFraction = 0.9,
  ReaderPanelPlacement placement = ReaderPanelPlacement.topTrailing,
  Color? barrierColor,
  Rect? anchor,
}) {
  // The control that opened the panel (pressed or focused just now), so
  // a popover grows out of its own button.
  final from = anchor ?? ReaderPanelAnchor.recent();
  if (!readerPanelsFloat(context)) {
    return showKaSheet<T>(
      context,
      builder: builder,
      maxHeightFraction: maxHeightFraction,
      barrierColor: barrierColor,
    );
  }
  final ka = KaTheme.of(context);
  final dark = ka.brightness == Brightness.dark;
  final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
  final reduce = MediaQuery.disableAnimationsOf(context);
  final top = placement == ReaderPanelPlacement.topTrailing;
  final alignment = top ? Alignment.topRight : Alignment.center;
  // Carry the reader's (page-themed) theme into the panel, as a bottom
  // sheet does on its own.
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context).context,
  );
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label,
    barrierColor:
        barrierColor ?? Colors.black.withValues(alpha: dark ? 0.32 : 0.12),
    transitionDuration: Duration(milliseconds: reduce ? 0 : 220),
    pageBuilder: (dialogContext, _, _) {
      final size = MediaQuery.sizeOf(dialogContext);
      final pad = MediaQuery.paddingOf(dialogContext);
      if (top && from != null) {
        final card = _PanelCard(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: builder(dialogContext),
          ),
        );
        return themes.wrap(
          ReaderAnchoredLayout(
            anchor: from,
            maxWidth: panelWidth,
            maxHeight: size.height * maxHeightFraction,
            child: card,
          ),
        );
      }
      final maxH = math.min(
        size.height * maxHeightFraction,
        size.height - pad.vertical - (top ? 76 : 48),
      );
      return themes.wrap(
        SafeArea(
          child: Align(
            alignment: alignment,
            child: Padding(
              padding: top
                  ? const EdgeInsets.fromLTRB(24, 60, 20, 20)
                  : const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: panelWidth,
                  maxHeight: maxH,
                ),
                child: _PanelCard(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: builder(dialogContext),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: !top
              ? Alignment.center
              : from != null
              ? ReaderAnchoredLayout.growFrom(context, from)
              : const Alignment(0.85, -1),
          scale: Tween(begin: 0.96, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// Marks a control that opens a reader panel or popover: a press (or
/// keyboard focus) on it records where it sits, and the next panel to open
/// floats beside it instead of in a fixed corner.
class ReaderPanelAnchor extends StatelessWidget {
  const ReaderPanelAnchor({super.key, required this.child});

  final Widget child;

  static Rect? _rect;
  static DateTime? _at;

  /// The anchor pressed within the last moment, else the focused anchor
  /// (keyboard activation), else null.
  static Rect? recent() {
    final at = _at;
    if (at != null &&
        DateTime.now().difference(at) < const Duration(seconds: 2)) {
      _at = null;
      return _rect;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused == null || !focused.mounted) return null;
    Rect? found;
    focused.visitAncestorElements((e) {
      if (e.widget is ReaderPanelAnchor) {
        found = _rectOf(e);
        return false;
      }
      return true;
    });
    return found;
  }

  static Rect? _rectOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) {
      _rect = _rectOf(context);
      _at = _rect == null ? null : DateTime.now();
    },
    child: child,
  );
}

/// Lays a popover out beside its [anchor] (global): above it when the
/// anchor sits in the lower half of the window, below it otherwise, its
/// trailing edge in line with the anchor's — and always inside the
/// window's safe area.
class ReaderAnchoredLayout extends StatelessWidget {
  const ReaderAnchoredLayout({
    super.key,
    required this.anchor,
    required this.child,
    this.maxWidth = 420,
    this.maxHeight = double.infinity,
    this.gap = 10,
  });

  final Rect anchor;
  final Widget child;
  final double maxWidth;
  final double maxHeight;
  final double gap;

  /// Where a popover beside [anchor] should grow from, for a scale-in.
  static Alignment growFrom(BuildContext context, Rect anchor) {
    final size = MediaQuery.sizeOf(context);
    if (size.isEmpty) return Alignment.center;
    final x = (anchor.center.dx / size.width) * 2 - 1;
    final above = anchor.center.dy > size.height / 2;
    return Alignment(x.clamp(-1.0, 1.0), above ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    return CustomSingleChildLayout(
      delegate: _BesideAnchor(
        anchor: anchor,
        padding: pad,
        gap: gap,
        maxWidth: math.min(maxWidth, size.width - 24),
        maxHeight: maxHeight,
      ),
      child: child,
    );
  }
}

class _BesideAnchor extends SingleChildLayoutDelegate {
  _BesideAnchor({
    required this.anchor,
    required this.padding,
    required this.gap,
    required this.maxWidth,
    required this.maxHeight,
  });

  final Rect anchor;
  final EdgeInsets padding;
  final double gap;
  final double maxWidth;
  final double maxHeight;

  static const double _margin = 12;

  bool _above(Size size) => anchor.center.dy > size.height / 2;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    final room = _above(size)
        ? anchor.top - gap - padding.top - _margin
        : size.height - padding.bottom - _margin - anchor.bottom - gap;
    return BoxConstraints(
      maxWidth: math.max(0, maxWidth),
      maxHeight: math.max(0, math.min(maxHeight, room)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final double x = (anchor.right + 4 - child.width).clamp(
      _margin,
      math.max(_margin, size.width - child.width - _margin),
    );
    final y = _above(size)
        ? anchor.top - gap - child.height
        : anchor.bottom + gap;
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(_BesideAnchor old) =>
      old.anchor != anchor ||
      old.padding != padding ||
      old.gap != gap ||
      old.maxWidth != maxWidth ||
      old.maxHeight != maxHeight;
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    const radius = BorderRadius.all(Radius.circular(22));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.5 : 0.14),
            blurRadius: 40,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? 0.3 : 0.05),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          type: MaterialType.canvas,
          color: ka.surfaceRaised,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.07),
                width: 0.6,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// A sheet's small section caption ("THEME", "TEXT").
class ReaderSectionLabel extends StatelessWidget {
  const ReaderSectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.upper(text),
              style: ka
                  .ui(size: 11.5, weight: FontWeight.w700, color: ka.inkFaint)
                  .copyWith(letterSpacing: 0.9),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A soft, borderless card: the fill the sheet's control groups sit on.
class ReaderCard extends StatelessWidget {
  const ReaderCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: readerCardColor(ka),
        borderRadius: BorderRadius.circular(KaTheme.radiusCard),
      ),
      child: child,
    );
  }
}

/// The card fill on a raised sheet: a touch darker than the sheet in light
/// themes, a touch lighter in dark ones.
Color readerCardColor(KaTheme ka) => ka.brightness == Brightness.dark
    ? Colors.white.withValues(alpha: 0.05)
    : Colors.black.withValues(alpha: 0.035);

/// A hairline between rows inside a [ReaderCard].
class ReaderCardDivider extends StatelessWidget {
  const ReaderCardDivider({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: EdgeInsets.only(left: indent),
      child: Container(height: 0.6, color: ka.hairline.withValues(alpha: 0.8)),
    );
  }
}

/// A compact switch row: label (and optional note) with a [KaSwitch]. The
/// whole row toggles.
class ReaderSwitchRow extends StatelessWidget {
  const ReaderSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.description,
    this.icon,
  });

  final String label;
  final String? description;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final desc = description;
    return MergeSemantics(
      child: KaPressable(
        onTap: () => onChanged(!value),
        pressedScale: 1,
        pressedOpacity: 0.7,
        haptic: false,
        hoverColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 19, color: ka.inkMuted),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: ka.ui(size: 15, weight: FontWeight.w500),
                      ),
                      if (desc != null && desc.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            desc,
                            style: ka
                                .ui(size: 12.5, color: ka.inkMuted)
                                .copyWith(height: 1.3),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                KaSwitch(value: value, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A labelled [KaSlider] row: the label and its value above the track.
class ReaderSliderRow extends StatelessWidget {
  const ReaderSliderRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.leading,
    this.trailing,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double> onChanged;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: ka.ui(size: 14, weight: FontWeight.w500),
                ),
              ),
              Text(
                valueLabel,
                style: ka
                    .ui(size: 13.5, weight: FontWeight.w500, color: ka.inkMuted)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            ],
          ),
          KaSlider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            semanticLabel: label,
            semanticValue: valueLabel,
            leading: leading,
            trailing: trailing,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

/// A calm empty state: a soft medallion with a glyph, a title and a line
/// of guidance, centred in the space it's given.
class ReaderEmptyState extends StatelessWidget {
  const ReaderEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.body,
  });

  final IconData icon;
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: c.maxHeight.isFinite ? c.maxHeight * 0.8 : 0,
          ),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(32, 24, 32, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: ka.accent.withValues(
                          alpha: ka.brightness == Brightness.dark ? 0.16 : 0.09,
                        ),
                      ),
                      child: Icon(icon, size: 28, color: ka.accent),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: ka.ui(size: 17, weight: FontWeight.w700),
                    ),
                    if (body != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        body!,
                        textAlign: TextAlign.center,
                        style: ka
                            .ui(size: 14, color: ka.inkMuted)
                            .copyWith(height: 1.45),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice in [showReaderChoiceMenu].
class ReaderChoice<T> {
  const ReaderChoice(this.value, this.label, {this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// A small floating menu of choices anchored under [anchor] (global
/// coordinates): a raised rounded card with full-width rows, hover washes
/// on desktop. Resolves to the chosen value, or null when dismissed.
Future<T?> showReaderChoiceMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<ReaderChoice<T>> choices,
}) {
  final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: label,
    barrierColor: Colors.transparent,
    transitionDuration: Duration(milliseconds: reduce ? 0 : 160),
    pageBuilder: (menuContext, _, _) {
      final ka = KaTheme.of(menuContext);
      final dark = ka.brightness == Brightness.dark;
      final size = MediaQuery.sizeOf(menuContext);
      const width = 240.0;
      final left = (anchor.right - width).clamp(12.0, size.width - width - 12);
      final top = math.min(anchor.bottom + 6, size.height - 160);
      return Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: dark ? 0.5 : 0.16),
                    blurRadius: 30,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Material(
                  color: ka.surfaceRaised,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.09)
                            : Colors.black.withValues(alpha: 0.08),
                        width: 0.6,
                      ),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final c in choices)
                          KaPressable(
                            onTap: () => Navigator.of(menuContext).pop(c.value),
                            pressedScale: 1,
                            borderRadius: BorderRadius.circular(10),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      c.label,
                                      style: ka.ui(
                                        size: 15,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (c.icon != null)
                                    Icon(c.icon, size: 18, color: ka.inkMuted),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: Alignment.topRight,
          scale: Tween(begin: 0.94, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// The global rect of the widget [context] belongs to.
Rect? globalRectOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// A small round close button for sheet headers.
class ReaderCloseButton extends StatelessWidget {
  const ReaderCloseButton({super.key, required this.tooltip, this.onTap});

  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaIconButton(
      icon: context.icons.close,
      tooltip: tooltip,
      size: 30,
      iconSize: 15,
      color: ka.inkMuted,
      onPressed: onTap ?? () => Navigator.of(context).maybePop(),
    );
  }
}
