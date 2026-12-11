import 'dart:async';

import 'package:flutter/material.dart';

import '../ui/ka_ui.dart';
import 'ka_theme.dart';

/// Where a [KaToast] appears.
enum KaToastPosition { top, bottom }

/// A transient slip of paper (the popover material) that rises in from the
/// bottom (or the top) of the screen: the app's single replacement for the
/// Material SnackBar. Optional leading glyph, and an optional action (Undo)
/// set as a small-caps word led by the pivot dot.
class KaToast {
  static OverlayEntry? _active;

  /// Shows a toast, replacing any toast already on screen, and returns a
  /// handle to *this* toast — so a screen can clean up after itself (e.g. an
  /// undo toast whose action would touch disposed state) without dismissing
  /// a toast someone else raised in the meantime.
  ///
  /// The pill floats just above whatever bottom chrome the caller's
  /// [Scaffold] sits on (the tab bar, for screens inside the home shell), or
  /// above the system inset when there's none.
  static KaToastHandle show(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
    KaToastPosition position = KaToastPosition.bottom,
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return const KaToastHandle._(null);

    _active?.remove();
    _active = null;

    // Clear whatever sits at the bottom: bottom chrome of the caller's
    // Scaffold, or the caller's own bottom media padding (which inside the
    // home shell includes the floating tab bar).
    final chrome = _chromeBelow(context, overlay);
    final lift = chrome > 0
        ? chrome + 14
        : (MediaQuery.paddingOf(context).bottom + 10).clamp(
            24.0,
            double.infinity,
          );
    final topLift = MediaQuery.paddingOf(context).top + 10;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _KaToast(
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        lift: lift,
        topLift: topLift,
        position: position,
        onDismiss: () {
          if (entry.mounted) entry.remove();
          if (identical(_active, entry)) _active = null;
        },
      ),
    );
    _active = entry;
    overlay.insert(entry);
    return KaToastHandle._(entry);
  }

  /// Dismisses the current toast, if any (e.g. after its action is used).
  /// Prefer [KaToastHandle.dismiss] when only your own toast should go.
  static void dismiss() {
    _active?.remove();
    _active = null;
  }

  /// Height of the chrome between the bottom of the caller's [Scaffold] and
  /// the bottom of the overlay — a bottom navigation bar, typically. Zero
  /// when the scaffold reaches the screen edge (or can't be measured).
  static double _chromeBelow(BuildContext context, OverlayState overlay) {
    final scaffold = Scaffold.maybeOf(context);
    final box = scaffold?.context.findRenderObject();
    final overlayBox = overlay.context.findRenderObject();
    if (box is! RenderBox || overlayBox is! RenderBox) return 0;
    if (!box.attached || !box.hasSize || !overlayBox.hasSize) return 0;
    final bottom = box
        .localToGlobal(box.size.bottomLeft(Offset.zero), ancestor: overlayBox)
        .dy;
    return (overlayBox.size.height - bottom).clamp(0.0, overlayBox.size.height);
  }
}

/// A reference to one shown toast. Dismissing it is a no-op once that toast
/// has gone or been replaced by another.
class KaToastHandle {
  const KaToastHandle._(this._entry);

  final OverlayEntry? _entry;

  /// Whether this toast is still the one on screen.
  bool get isActive => _entry != null && identical(KaToast._active, _entry);

  void dismiss() {
    if (!isActive) return;
    KaToast.dismiss();
  }
}

class _KaToast extends StatefulWidget {
  const _KaToast({
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
    required this.lift,
    required this.topLift,
    required this.position,
    required this.onDismiss,
  });

  final String message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;

  /// Distance from the bottom of the overlay to the capsule.
  final double lift;

  /// Distance from the top of the overlay, for [KaToastPosition.top].
  final double topLift;
  final KaToastPosition position;
  final VoidCallback onDismiss;

  @override
  State<_KaToast> createState() => _KaToastState();
}

class _KaToastState extends State<_KaToast>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: KaMotion.page,
    reverseDuration: KaMotion.swift,
  );
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _c.forward();
    _timer = Timer(widget.duration, _dismiss);
  }

  Future<void> _dismiss() async {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    if (mounted) await _c.reverse();
    widget.onDismiss();
  }

  void _onAction() {
    widget.onAction?.call();
    _dismiss();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final fade = CurvedAnimation(
      parent: _c,
      curve: const Interval(0, 0.5, curve: Curves.easeOut),
    );
    final spring = CurvedAnimation(
      parent: _c,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    final hasAction = widget.actionLabel != null;
    final fromTop = widget.position == KaToastPosition.top;
    // A slip of paper laid over the page (the popover's material): the
    // note in serif, its glyph in ink, the action a word in small capitals
    // led by the pivot dot.
    Widget capsule = KaPopover(
      // With an action, its 44pt hit area sets the slip's height.
      padding: EdgeInsets.fromLTRB(
        KaSpace.l,
        hasAction ? KaSpace.xxs : KaSpace.m,
        hasAction ? KaSpace.xs : KaSpace.xl,
        hasAction ? KaSpace.xxs : KaSpace.m,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.icon != null) ...[
            Icon(widget.icon, size: 18, color: ka.ink),
            const SizedBox(width: KaSpace.m),
          ],
          Flexible(
            child: Text(
              widget.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka.serif(size: 15),
            ),
          ),
          if (hasAction) ...[
            const SizedBox(width: KaSpace.s),
            KaPressable(
              onTap: _onAction,
              pressedScale: 0.94,
              semanticLabel: widget.actionLabel,
              child: KaTapTarget(
                child: ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: KaSpace.m),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const KaPivotDot(size: KaRules.dot - 1),
                        const SizedBox(width: KaSpace.xs + 2),
                        Text(
                          widget.actionLabel!,
                          style: ka.smallCaps(size: 13, color: ka.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (!still) {
      capsule = AnimatedBuilder(
        animation: spring,
        builder: (context, child) {
          final t = spring.value;
          return Transform.translate(
            offset: Offset(0, (1 - t) * (fromTop ? -36 : 36)),
            child: Transform.scale(scale: 0.86 + 0.14 * t, child: child),
          );
        },
        child: capsule,
      );
    }

    return Positioned(
      left: 20,
      right: 20,
      top: fromTop ? widget.topLift : null,
      bottom: fromTop ? null : widget.lift,
      child: Align(
        alignment: fromTop ? Alignment.topCenter : Alignment.bottomCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: FadeTransition(
            opacity: fade,
            child: Semantics(
              liveRegion: true,
              container: true,
              child: Material(type: MaterialType.transparency, child: capsule),
            ),
          ),
        ),
      ),
    );
  }
}
