import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants.dart';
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
  final label = MaterialLocalizations.of(context).modalBarrierDismissLabel;
  final reduce = KaMotion.reduced(context);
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
    barrierColor: barrierColor ?? ka.scrim,
    transitionDuration: reduce ? Duration.zero : KaMotion.base,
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
          KaAnchoredLayout(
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
                  : const EdgeInsets.all(KaSpace.xxl),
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
        curve: KaMotion.standard,
        reverseCurve: KaMotion.exit,
      );
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: !top
              ? Alignment.center
              : from != null
              ? KaAnchoredLayout.growFrom(context, from)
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

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.child});

  final Widget child;

  // The same paper as on phones ([KaSheet]), lifted off the page: the
  // popover material, a straight ruled top instead of the deckle.
  @override
  Widget build(BuildContext context) =>
      KaPopover(padding: EdgeInsets.zero, child: child);
}

/// A sheet's section caption ("Theme", "Text"): small capitals, as a
/// printed page labels its sections.
class ReaderSectionLabel extends StatelessWidget {
  const ReaderSectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: KaSpace.s),
      child: Row(
        children: [
          Expanded(child: KaSmallCaps(text, header: true, color: ka.inkMuted)),
          ?trailing,
        ],
      ),
    );
  }
}

/// A block of a sheet's controls, set like a [KaGroup]: a section rule
/// over it and a hairline under it, no fill and no rounded box.
class ReaderCard extends StatelessWidget {
  const ReaderCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.symmetric(vertical: KaSpace.xs),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaRule.section(color: ka.ink.withValues(alpha: ka.isDark ? 0.5 : 0.7)),
        Padding(
          // Rows run to the rules' ends: no inset box.
          padding: EdgeInsets.only(top: padding.top, bottom: padding.bottom),
          child: child,
        ),
        const KaRule.hairline(),
      ],
    );
  }
}

/// The quiet fill behind a selected preview or swatch on a sheet (a page
/// sample, a theme chip): the page's ink at a whisper.
Color readerCardColor(KaTheme ka) => ka.pressWash;

/// A hairline between rows inside a [ReaderCard].
class ReaderCardDivider extends StatelessWidget {
  const ReaderCardDivider({super.key, this.indent = 0});

  final double indent;

  @override
  Widget build(BuildContext context) => KaRule.hairline(indent: indent);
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

/// A sheet's empty state: the shared [KaEmptyState] (a glyph in an ink
/// ring with the dot, a display title, the guidance in italic serif),
/// centred in the space it's given and scrolling at large text.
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
    return LayoutBuilder(
      builder: (context, c) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: c.maxHeight.isFinite ? c.maxHeight * 0.8 : 0,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: KaEmptyState(
                icon: icon,
                title: title,
                message: body,
                compact: true,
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

/// A small popover menu of choices beside [anchor] (global coordinates),
/// in the shared popover material ([showKaMenu]). Resolves to the chosen
/// value, or null when dismissed.
Future<T?> showReaderChoiceMenu<T>(
  BuildContext context, {
  required Rect anchor,
  required List<ReaderChoice<T>> choices,
}) => showKaMenu<T>(
  context,
  anchor: anchor,
  width: 240,
  items: [
    for (final c in choices)
      KaMenuItem<T>(value: c.value, label: c.label, icon: c.icon),
  ],
);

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
  Widget build(BuildContext context) => KaCloseButton(
    tooltip: tooltip,
    size: 14,
    onPressed: onTap ?? () => Navigator.of(context).maybePop(),
  );
}
