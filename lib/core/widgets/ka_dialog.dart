import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/ka_theme.dart';
import '../ui/ka_ui.dart';

/// A confirm dialog in the app's own alert-card language: a raised card
/// with a centred Fraunces title and message, two kit buttons, a soft
/// scale-in and a blurred dim behind. Returns true when the user confirms.
///
/// [destructive] marks a confirm that throws something away: a warning
/// medallion sits above the title, the confirm button turns accent red, and
/// its label defaults to "Delete". A non-destructive confirm stays neutral
/// (an ink button), so red is reserved for the moments it should mean
/// "careful".
Future<bool> showKaDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final result = await showKaCardDialog<bool>(
    context,
    builder: (dialogContext) {
      final ka = KaTheme.of(dialogContext);
      return KaDialogCard(
        icon: destructive ? dialogContext.icons.warning : null,
        title: title,
        body: Text(
          message,
          textAlign: TextAlign.center,
          style: ka.ui(size: 14.5, color: ka.inkMuted).copyWith(height: 1.45),
        ),
        actions: [
          KaButton(
            label: cancelLabel ?? l10n.cancel,
            style: KaButtonStyle.tonal,
            expand: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          KaButton(
            label: confirmLabel ?? (destructive ? l10n.delete : l10n.ok),
            style: destructive ? KaButtonStyle.primary : KaButtonStyle.ink,
            expand: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

/// Opens [builder]'s card centred over a blurred, dimmed backdrop, scaling
/// in with a gentle overshoot. Tapping outside dismisses with null.
Future<T?> showKaCardDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final ka = KaTheme.of(context);
  final dim = ka.brightness == Brightness.dark ? 0.55 : 0.28;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (dialogContext, _, _) => SafeArea(
      child: Center(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(dialogContext).bottom,
          ),
          child: builder(dialogContext),
        ),
      ),
    ),
    transitionBuilder: (context, animation, _, child) {
      final still = MediaQuery.disableAnimationsOf(context);
      final fade = CurvedAnimation(parent: animation, curve: Curves.easeOut);
      final pop = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutBack,
        reverseCurve: Curves.easeInCubic,
      );
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: fade,
                builder: (context, _) {
                  final t = fade.value;
                  return BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 10 * t, sigmaY: 10 * t),
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dim * t),
                    ),
                  );
                },
              ),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: still
                ? child
                : ScaleTransition(
                    scale: Tween<double>(begin: 0.9, end: 1).animate(pop),
                    child: child,
                  ),
          ),
        ],
      );
    },
  );
}

/// The alert card itself: optional glyph medallion, centred title, a body
/// and a row of actions (stacked when a label would not fit side by side).
class KaDialogCard extends StatelessWidget {
  const KaDialogCard({
    super.key,
    required this.title,
    required this.body,
    required this.actions,
    this.icon,
  });

  final String title;
  final Widget body;
  final List<Widget> actions;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Material(
          type: MaterialType.transparency,
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 26, 22, 18),
            decoration: BoxDecoration(
              color: ka.surfaceRaised,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: dark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.black.withValues(alpha: 0.04),
                width: 0.6,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? 0.45 : 0.12),
                  blurRadius: 36,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: ka.accent.withValues(alpha: dark ? 0.18 : 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, size: 22, color: ka.accent),
                  ),
                  const SizedBox(height: 14),
                ],
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: ka.display(size: 21).copyWith(height: 1.2),
                ),
                const SizedBox(height: 8),
                body,
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, c) {
                    final stacked = _needsStack(ka, c.maxWidth);
                    if (stacked) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, a) in actions.reversed.indexed) ...[
                            if (i > 0) const SizedBox(height: 8),
                            a,
                          ],
                        ],
                      );
                    }
                    return Row(
                      children: [
                        for (final (i, a) in actions.indexed) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: a),
                        ],
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Side by side unless a button label would have to ellipsize.
  bool _needsStack(KaTheme ka, double width) {
    if (actions.length < 2) return false;
    final slot = (width - 10 * (actions.length - 1)) / actions.length - 36;
    final style = ka.ui(size: 15, weight: FontWeight.w600);
    for (final a in actions) {
      if (a is! KaButton) continue;
      final tp = TextPainter(
        text: TextSpan(text: a.label, style: style),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final w = tp.width;
      tp.dispose();
      if (w > slot) return true;
    }
    return false;
  }
}
