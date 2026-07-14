import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/app_localizations.dart';
import '../theme/ka_theme.dart';

/// A single-field text input dialog in the app's bordered-card language.
/// Owns (and disposes) its own controller. Returns the trimmed text, or
/// null when cancelled or empty.
Future<String?> showKaInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String? confirmLabel,
}) async {
  final result = await showDialog<String>(
    context: context,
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
    return Dialog(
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
              Text(widget.title, style: ka.display(size: 19)),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                // Long book titles wrap instead of crawling in a one-line
                // slot. Values are still single-line names: the keyboard's
                // Return stays "done" and literal newlines are filtered out.
                minLines: 1,
                maxLines: 3,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                inputFormatters: [
                  FilteringTextInputFormatter.deny(RegExp(r'\n')),
                ],
                style: ka.ui(size: 15),
                decoration: InputDecoration(
                  hintText: widget.hint,
                  hintStyle: ka.ui(size: 15).copyWith(color: ka.inkFaint),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: ka.accent),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: ka.hairline),
                  ),
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: TextButton.styleFrom(foregroundColor: ka.inkMuted),
                    child: Text(l10n.cancel),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: ka.accent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _submit,
                    child: Text(widget.confirmLabel ?? l10n.save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
