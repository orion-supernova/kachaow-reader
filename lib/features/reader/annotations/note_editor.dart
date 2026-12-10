import 'package:flutter/material.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/highlight_color.dart';

/// Opens the note editor for a highlighted passage and resolves to the
/// note as it stands when the sheet closes — however it closes (Done, a
/// swipe down, a tap outside). Like Apple Books, there is no Cancel: what
/// you typed is kept. Resolves to null if the text never changed.
Future<String?> showNoteEditor(
  BuildContext context, {
  required String quote,
  required HighlightColor color,
  String? initialNote,
}) async {
  final ka = KaTheme.of(context);
  String? latest;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(KaTheme.radiusSheet),
      ),
    ),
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
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + insets),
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
                    style: ka.display(size: 20),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    Haptics.tap();
                    Navigator.of(context).pop();
                  },
                  child: Text(
                    l10n.hlDone,
                    style: ka
                        .ui(size: 15, weight: FontWeight.w600)
                        .copyWith(color: ka.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // The passage, quoted with a stripe of its own ink.
            Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.18,
              ),
              padding: const EdgeInsets.fromLTRB(12, 2, 0, 2),
              decoration: BoxDecoration(
                border: Border(left: BorderSide(color: stroke, width: 3)),
              ),
              child: SingleChildScrollView(
                child: Text(
                  widget.quote,
                  style: readingTextStyle(
                    ReadingFont.serif,
                    size: 15,
                    color: ka.inkMuted,
                    style: FontStyle.italic,
                    height: 1.45,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _text,
              autofocus: true,
              minLines: 4,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              style: ka.ui(size: 15).copyWith(height: 1.45),
              decoration: InputDecoration(
                hintText: l10n.hlNoteHint,
                filled: true,
                fillColor: ka.surfaceRaised,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(KaTheme.radiusCard),
                  borderSide: BorderSide(color: ka.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(KaTheme.radiusCard),
                  borderSide: BorderSide(color: ka.hairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(KaTheme.radiusCard),
                  borderSide: BorderSide(color: ka.accent, width: 1.4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
