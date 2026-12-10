import 'package:flutter/material.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/highlight_color.dart';
import '../reader_sheet_kit.dart';

/// Opens the note editor for a highlighted passage and resolves to the
/// note as it stands when the sheet closes — however it closes (Done, a
/// swipe down, a tap outside). There is no Cancel: what you typed is kept.
/// Resolves to null if the text never changed.
Future<String?> showNoteEditor(
  BuildContext context, {
  required String quote,
  required HighlightColor color,
  String? initialNote,
}) async {
  String? latest;
  await showReaderPanel<void>(
    context,
    panelWidth: 520,
    placement: ReaderPanelPlacement.center,
    builder: (_) => _NoteEditor(
      quote: quote,
      color: color,
      initialNote: initialNote ?? '',
      onChanged: (t) => latest = t,
    ),
  );
  if (latest == null || latest == (initialNote ?? '')) return null;
  return latest;
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor({
    required this.quote,
    required this.color,
    required this.initialNote,
    required this.onChanged,
  });

  final String quote;
  final HighlightColor color;
  final String initialNote;
  final ValueChanged<String> onChanged;

  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialNote,
  )..addListener(() => widget.onChanged(_text.text));

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final stroke = highlightStroke(widget.color, ka.brightness);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 16, 16 + insets),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.initialNote.isEmpty
                        ? l10n.hlAddNote
                        : l10n.hlEditNote,
                    style: ka.ui(size: 19, weight: FontWeight.w700),
                  ),
                ),
                KaButton(
                  label: l10n.hlDone,
                  style: KaButtonStyle.primary,
                  onPressed: () {
                    Haptics.tap();
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
            const SizedBox(height: 14),
            // The passage, quoted on a soft card with a stripe of its ink.
            Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.18,
              ),
              decoration: BoxDecoration(
                color: highlightFill(widget.color, ka.brightness)
                    .withValues(alpha: ka.brightness == Brightness.dark
                        ? 0.14
                        : 0.18),
                borderRadius: BorderRadius.circular(KaTheme.radiusCard),
              ),
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 3.5, color: stroke),
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Text(
                          widget.quote,
                          style: readingTextStyle(
                            ReadingFont.serif,
                            size: 15.5,
                            color: ka.ink,
                            style: FontStyle.italic,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: ka.fill,
                borderRadius: BorderRadius.circular(KaTheme.radiusCard),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: TextField(
                controller: _text,
                autofocus: true,
                minLines: 4,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: ka.accent,
                style: ka.ui(size: 16).copyWith(height: 1.45),
                decoration: InputDecoration(
                  hintText: l10n.hlNoteHint,
                  hintStyle: ka.ui(size: 16, color: ka.inkFaint),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
