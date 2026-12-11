import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';

/// Keys for the floating actions' tap targets (tests, and anything that
/// needs to find them on screen).
const kUndoJumpButtonKey = ValueKey('reader-undo-jump');
const kNowReadingButtonKey = ValueKey('reader-now-reading');

/// Everything that floats over the page just above the reader's bottom
/// chrome, in one column so nothing ever lands on anything else:
///
///  * [hint] — the one-time full-screen hint (not tappable);
///  * "Now reading" — Guided only, once the paragraph being read has
///    scrolled off screen;
///  * "Position changed · Undo" — after any cursor jump, nearest the thumb.
///
/// Each slot grows in (and the column grows with it) and leaves the same
/// way, so the ones still showing slide aside instead of jumping; with
/// reduced motion they simply appear and go. The column is only as wide as
/// it is given, and every pill wraps its text rather than overflowing, so
/// both tap targets stay whole at 320 dp and with large text.
class ReaderFloatingActions extends StatelessWidget {
  const ReaderFloatingActions({
    super.key,
    required this.showUndo,
    required this.onUndo,
    this.showNowReading = false,
    this.onNowReading,
    this.hint,
  });

  final bool showUndo;
  final VoidCallback onUndo;
  final bool showNowReading;
  final VoidCallback? onNowReading;

  /// A message for the full-screen hint capsule; null hides it.
  final String? hint;

  /// The gap between two pills.
  static const double gap = 10;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _Slot(
          reduce: reduce,
          child: hint == null
              ? null
              : IgnorePointer(child: _HintCapsule(message: hint!)),
        ),
        _Slot(
          reduce: reduce,
          child: showNowReading && onNowReading != null
              ? _NowReadingPill(onTap: onNowReading!)
              : null,
        ),
        _Slot(
          reduce: reduce,
          child: showUndo ? _UndoPill(onUndo: onUndo) : null,
        ),
      ],
    );
  }
}

/// One place in the column: a pill (with the gap above it) or nothing.
/// The size animates so the others move rather than jump; the pill itself
/// fades and rises in.
class _Slot extends StatelessWidget {
  const _Slot({required this.reduce, required this.child});

  final bool reduce;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final grow = Duration(milliseconds: reduce ? 0 : 240);
    return AnimatedSize(
      duration: grow,
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: Duration(milliseconds: reduce ? 0 : 220),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.4),
              end: Offset.zero,
            ).animate(anim),
            child: child,
          ),
        ),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.bottomCenter,
          children: [...previous, ?current],
        ),
        child: child == null
            ? const SizedBox(width: double.infinity)
            : Padding(
                key: ValueKey(child.runtimeType),
                padding: const EdgeInsets.only(top: ReaderFloatingActions.gap),
                child: Center(child: child),
              ),
      ),
    );
  }
}

/// "Position changed" with a clearly labelled Undo button.
class _UndoPill extends StatelessWidget {
  const _UndoPill({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      container: true,
      liveRegion: true,
      child: KaGlass(
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        opacity: 0.96,
        shadow: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(context.icons.history, size: 16, color: ka.inkMuted),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  l10n.jumpedPosition,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 13.5, color: ka.ink),
                ),
              ),
              const SizedBox(width: 10),
              KaPressable(
                key: kUndoJumpButtonKey,
                onTap: onUndo,
                pressedScale: 0.94,
                borderRadius: BorderRadius.circular(KaTheme.radiusPill),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: 40,
                    minWidth: 72,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: ka.accent.withValues(alpha: 0.14),
                    border: Border.all(
                      color: ka.accent.withValues(alpha: 0.45),
                      width: 1,
                    ),
                    borderRadius: BorderRadius.circular(KaTheme.radiusPill),
                  ),
                  child: Text(
                    l10n.undo,
                    maxLines: 1,
                    style: ka.ui(
                      size: 13.5,
                      weight: FontWeight.w700,
                      color: ka.accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Guided: snaps the page back to the paragraph being read.
class _NowReadingPill extends StatelessWidget {
  const _NowReadingPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaPressable(
      key: kNowReadingButtonKey,
      onTap: onTap,
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.fromLTRB(14, 6, 16, 6),
        decoration: BoxDecoration(
          color: ka.accent,
          borderRadius: BorderRadius.circular(KaTheme.radiusPill),
          boxShadow: [
            BoxShadow(
              color: ka.accent.withValues(alpha: 0.3),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(context.icons.locate, size: 16, color: Colors.white),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                AppLocalizations.of(context)!.nowReading,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(
                  size: 13,
                  weight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The one-time full-screen hint: a frosted capsule saying how the
/// controls come back.
class _HintCapsule extends StatelessWidget {
  const _HintCapsule({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      liveRegion: true,
      child: KaGlass(
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        opacity: 0.94,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 18, 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: ka.accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  // A fingertip "ripple": a dot in a ring.
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ka.accent,
                      border: Border.all(
                        color: ka.accent.withValues(alpha: 0.35),
                        width: 3,
                        strokeAlign: BorderSide.strokeAlignOutside,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  message,
                  style: ka.ui(
                    size: 14,
                    weight: FontWeight.w500,
                    color: ka.ink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
