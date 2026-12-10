import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../theme/app_icons.dart';
import '../theme/ka_theme.dart';

/// A confirm dialog in the app's bordered-card language (surface fill,
/// hairline border, Fraunces title). Returns true when the user confirms.
///
/// [destructive] marks a confirm that throws something away: the title gets
/// a warning glyph, the confirm button turns accent red, and its label
/// defaults to "Delete". A non-destructive confirm stays neutral (an ink
/// button), so red is reserved for the moments it should mean "careful".
Future<bool> showKaDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool destructive = false,
}) async {
  final ka = KaTheme.of(context);
  final l10n = AppLocalizations.of(context)!;
  final confirmBg = destructive ? ka.accent : ka.ink;
  final confirmFg = destructive ? Colors.white : ka.canvas;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => Dialog(
      backgroundColor: ka.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: ka.hairline),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (destructive) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        context.icons.warning,
                        size: 20,
                        color: ka.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: Text(title, style: ka.display(size: 19))),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                message,
                style: ka.ui(size: 13.5).copyWith(
                  color: ka.inkMuted,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(false),
                    style: TextButton.styleFrom(foregroundColor: ka.inkMuted),
                    child: Text(cancelLabel ?? l10n.cancel),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: confirmBg,
                      foregroundColor: confirmFg,
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop(true),
                    child: Text(
                      confirmLabel ?? (destructive ? l10n.delete : l10n.ok),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return result ?? false;
}
