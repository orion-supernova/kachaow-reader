import 'dart:async';

import 'package:flutter/material.dart';

import 'ka_theme.dart';

/// A refined transient pill shown at the bottom of the screen — the app's
/// single replacement for the plain Material SnackBar. Matches the reader's
/// "Jumped position · Undo" affordance: a rounded [ka.surface] pill with a
/// hairline border, optional leading icon, and an optional accent action.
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
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return const KaToastHandle._(null);

    _active?.remove();
    _active = null;

    final lift = _chromeBelow(context, overlay);

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _KaToast(
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        lift: lift,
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
    required this.onDismiss,
  });

  final String message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;

  /// Bottom chrome to clear (see [KaToast._chromeBelow]).
  final double lift;
  final VoidCallback onDismiss;

  @override
  State<_KaToast> createState() => _KaToastState();
}

class _KaToastState extends State<_KaToast> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    reverseDuration: const Duration(milliseconds: 200),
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
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
    final hasAction = widget.actionLabel != null;
    // Above the tab bar when there is one (it already includes the system
    // inset); otherwise above the inset itself. Counted once — a SafeArea
    // here as well used to double the bottom inset.
    final bottom = widget.lift > 0
        ? widget.lift + 14
        : MediaQuery.paddingOf(context).bottom + 28;
    return Positioned(
      left: 20,
      right: 20,
      bottom: bottom,
      child: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          child: FadeTransition(
            opacity: curve,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.5),
                end: Offset.zero,
              ).animate(curve),
              child: Material(
                color: Colors.transparent,
                child: Container(
                  // With an action, its 44pt-tall hit area sets the pill
                  // height, so the vertical padding shrinks to keep the pill
                  // at the size it has always been.
                  padding: EdgeInsets.fromLTRB(
                    16,
                    hasAction ? 2 : 9,
                    hasAction ? 4 : 18,
                    hasAction ? 2 : 9,
                  ),
                  decoration: BoxDecoration(
                    color: ka.surface,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: ka.hairline),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.22),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(widget.icon, size: 16, color: ka.inkMuted),
                        const SizedBox(width: 10),
                      ],
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(size: 13).copyWith(color: ka.ink),
                        ),
                      ),
                      if (hasAction) ...[
                        const SizedBox(width: 12),
                        Container(width: 1, height: 18, color: ka.hairline),
                        InkWell(
                          onTap: _onAction,
                          borderRadius: BorderRadius.circular(22),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minWidth: 44,
                              minHeight: 44,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Center(
                                widthFactor: 1,
                                heightFactor: 1,
                                child: Text(
                                  widget.actionLabel!,
                                  style: ka
                                      .ui(size: 13, weight: FontWeight.w700)
                                      .copyWith(color: ka.accent),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
