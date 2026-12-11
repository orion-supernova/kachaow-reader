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
    final grow = reduce ? Duration.zero : KaMotion.base;
    return AnimatedSize(
      duration: grow,
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : KaMotion.base,
        switchInCurve: KaMotion.standard,
        switchOutCurve: KaMotion.exit,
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

/// "Position changed" with a clearly labelled Undo, on a paper slip.
class _UndoPill extends StatelessWidget {
  const _UndoPill({required this.onUndo});

  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return KaSlip(
      liveRegion: true,
      padding: const EdgeInsetsDirectional.fromSTEB(
        KaSpace.l,
        KaSpace.xxs,
        KaSpace.s,
        KaSpace.xxs,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(context.icons.history, size: 16, color: ka.inkMuted),
          const SizedBox(width: KaSpace.s),
          Flexible(
            child: Text(
              l10n.jumpedPosition,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ka.serif(size: 14.5, style: FontStyle.italic),
            ),
          ),
          const SizedBox(width: KaSpace.s),
          KaButton(
            key: kUndoJumpButtonKey,
            label: l10n.undo,
            style: KaButtonStyle.plain,
            onPressed: onUndo,
          ),
        ],
      ),
    );
  }
}

/// Guided: snaps the page back to the paragraph being read. The one solid
/// ink action over the page, led by the dot.
class _NowReadingPill extends StatelessWidget {
  const _NowReadingPill({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KaButton(
      key: kNowReadingButtonKey,
      label: AppLocalizations.of(context)!.nowReading,
      icon: context.icons.locate,
      onPressed: onTap,
    );
  }
}

/// The one-time full-screen hint: a paper slip saying how the controls
/// come back, led by a fingertip (the pivot dot in a ring).
class _HintCapsule extends StatelessWidget {
  const _HintCapsule({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return KaSlip(
      liveRegion: true,
      padding: const EdgeInsets.symmetric(
        horizontal: KaSpace.l,
        vertical: KaSpace.m,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: KaSpace.xl,
            child: Stack(
              alignment: Alignment.center,
              children: [
                KaPivotDot(size: KaSpace.xl, hollow: true, color: ka.accent),
                const KaPivotDot(size: KaRules.dot),
              ],
            ),
          ),
          const SizedBox(width: KaSpace.m),
          Flexible(
            child: Text(
              message,
              style: ka.serif(size: 15, style: FontStyle.italic),
            ),
          ),
        ],
      ),
    );
  }
}
