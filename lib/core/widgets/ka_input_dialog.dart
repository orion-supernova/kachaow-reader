import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../theme/ka_theme.dart';
import '../ui/ka_ui.dart';
import 'ka_dialog.dart';

/// A single-field text input dialog on the app's alert card (see
/// [showKaCardDialog]).
/// Owns (and disposes) its own controller. Returns the trimmed text, or
/// null when cancelled or empty.
Future<String?> showKaInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String? confirmLabel,
}) async {
  final result = await showKaCardDialog<String>(
    context,
    builder: (_) => _KaInputDialog(
      title: title,
      initial: initial,
      hint: hint,
      confirmLabel: confirmLabel,
    ),
  );
  final trimmed = result?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

class _KaInputDialog extends StatefulWidget {
  const _KaInputDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.confirmLabel,
  });

  final String title;
  final String initial;
  final String hint;
  final String? confirmLabel;

  @override
  State<_KaInputDialog> createState() => _KaInputDialogState();
}

class _KaInputDialogState extends State<_KaInputDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return KaDialogCard(
      title: widget.title,
      body: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TextField(
          controller: _controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          // Long book titles wrap instead of crawling in a one-line slot.
          // Values are still single-line names: the keyboard's Return stays
          // "done" and literal newlines are filtered out.
          minLines: 1,
          maxLines: 3,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\n'))],
          style: ka.ui(size: 16),
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: ka.ui(size: 16, color: ka.inkFaint),
            filled: true,
            fillColor: ka.fill,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                color: ka.accent.withValues(alpha: 0.7),
                width: 1.4,
              ),
            ),
          ),
          onSubmitted: (_) => _submit(),
        ),
      ),
      actions: [
        KaButton(
          label: l10n.cancel,
          style: KaButtonStyle.tonal,
          expand: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
        KaButton(
          label: widget.confirmLabel ?? l10n.save,
          expand: true,
          onPressed: _submit,
        ),
      ],
    );
  }
}
