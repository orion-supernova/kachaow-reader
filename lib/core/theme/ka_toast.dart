import 'dart:async';

import 'package:flutter/material.dart';

import 'ka_theme.dart';

/// A refined transient pill shown at the bottom of the screen — the app's
/// single replacement for the plain Material SnackBar. Matches the reader's
/// "Jumped position · Undo" affordance: a rounded [ka.surface] pill with a
/// hairline border, optional leading icon, and an optional accent action.
class KaToast {
  static OverlayEntry? _active;

  static void show(
    BuildContext context, {
    required String message,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
  }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    _active?.remove();
    _active = null;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _KaToast(
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        onDismiss: () {
          if (entry.mounted) entry.remove();
          if (identical(_active, entry)) _active = null;
        },
      ),
    );
    _active = entry;
    overlay.insert(entry);
  }

  /// Dismisses the current toast, if any (e.g. after its action is used).
  static void dismiss() {
    _active?.remove();
    _active = null;
  }
}

class _KaToast extends StatefulWidget {
  const _KaToast({
    required this.message,
    required this.icon,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
    required this.onDismiss,
  });

  final String message;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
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
    return Positioned(
      left: 20,
      right: 20,
      bottom: MediaQuery.paddingOf(context).bottom + 28,
      child: SafeArea(
        top: false,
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
                  padding: EdgeInsets.fromLTRB(
                    16,
                    9,
                    widget.actionLabel != null ? 8 : 18,
                    9,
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
                      if (widget.actionLabel != null) ...[
                        const SizedBox(width: 12),
                        Container(width: 1, height: 18, color: ka.hairline),
                        InkWell(
                          onTap: _onAction,
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: Text(
                              widget.actionLabel!,
                              style: ka
                                  .ui(size: 13, weight: FontWeight.w700)
                                  .copyWith(color: ka.accent),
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
