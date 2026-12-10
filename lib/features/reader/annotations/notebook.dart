import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/dates.dart';
import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_toast.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/highlight_color.dart';
import '../../../models/token.dart';
import '../../../providers.dart';
import '../paged/book_layout.dart';
import 'lookup_service.dart';
import 'notes_export.dart';
import 'selection_menu.dart';

/// The book's notebook: every highlight and note, grouped under its
/// chapter in reading order, filterable by ink, exportable as Markdown.
/// Tapping an entry jumps there; swipe it away (or use the bin) to delete.
class NotebookView extends ConsumerStatefulWidget {
  const NotebookView({
    super.key,
    required this.bookId,
    required this.title,
    required this.author,
    required this.tokens,
    required this.chapters,
    required this.onJump,
  });

  final String bookId;
  final String title;
  final String author;
  final List<Token> tokens;
  final List<BookChapter> chapters;
  final void Function(int tokenIndex) onJump;

  @override
  ConsumerState<NotebookView> createState() => _NotebookViewState();
}

/// A row in the notebook list: a chapter heading or a highlight.
sealed class _Row {}

class _HeadingRow extends _Row {
  _HeadingRow(this.title);
  final String title;
}

class _EntryRow extends _Row {
  _EntryRow(this.highlight);
  final Highlight highlight;
}

class _NotebookViewState extends ConsumerState<NotebookView> {
  HighlightColor? _filter;

  /// Rows deleted here but not yet gone from the stream — a dismissed
  /// [Dismissible] must leave the tree on the very next build.
  final Set<int> _gone = {};

  String _markdown(AppLocalizations l10n, List<Highlight> highlights) =>
      buildNotesMarkdown(
        title: widget.title,
        author: widget.author,
        tokens: widget.tokens,
        chapters: widget.chapters,
        highlights: highlights,
        labels: NotesExportLabels(
          colorName: (c) => highlightColorName(l10n, c),
          underline: l10n.hlUnderline,
          untitledChapter: l10n.readerBeginning,
        ),
      );

  Future<void> _export(
    _ExportKind kind,
    List<Highlight> highlights,
    Rect? origin,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final md = _markdown(l10n, highlights);
    Haptics.tap();
    switch (kind) {
      case _ExportKind.share:
        await ref.read(shareTextProvider)(
          md,
          subject: widget.title,
          origin: origin,
        );
      case _ExportKind.copy:
        await Clipboard.setData(ClipboardData(text: md));
        if (mounted) {
          KaToast.show(
            context,
            message: l10n.hlExportCopied,
            icon: context.icons.copy,
          );
        }
    }
  }

  void _delete(Highlight h) {
    Haptics.tick();
    setState(() => _gone.add(h.id));
    final repo = ref.read(libraryRepositoryProvider);
    unawaited(repo.removeHighlight(h.id));
    final l10n = AppLocalizations.of(context)!;
    KaToast.show(
      context,
      message: l10n.hlHighlightRemoved,
      icon: context.icons.delete,
      actionLabel: l10n.undo,
      onAction: () => unawaited(
        repo.addHighlight(
          bookId: h.bookId,
          startToken: h.startToken,
          endToken: h.endToken,
          color: h.color,
          underline: h.underline,
          note: h.note,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final all = [
      for (final h
          in ref.watch(highlightsProvider(widget.bookId)).value ??
              const <Highlight>[])
        if (!_gone.contains(h.id)) h,
    ];
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Text(
          l10n.hlNotesEmpty,
          style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted, height: 1.5),
        ),
      );
    }
    final shown = _filter == null
        ? all
        : [
            for (final h in all)
              if (h.color == _filter) h,
          ];
    final rows = <_Row>[];
    int? chapter = -1;
    for (final h in shown) {
      final c = chapterIndexFor(widget.chapters, h.startToken);
      if (c != chapter) {
        chapter = c;
        rows.add(
          _HeadingRow(
            (c == null ? null : widget.chapters[c].title) ??
                l10n.readerBeginning,
          ),
        );
      }
      rows.add(_EntryRow(h));
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 6, 4),
          child: Row(
            children: [
              _FilterChip(
                label: l10n.hlNotesFilterAll,
                selected: _filter == null,
                onTap: () => setState(() => _filter = null),
              ),
              for (final c in HighlightColor.values)
                _FilterDot(
                  color: c,
                  selected: _filter == c,
                  label: highlightColorName(l10n, c),
                  onTap: () => setState(() => _filter = _filter == c ? null : c),
                ),
              const Spacer(),
              Builder(
                builder: (buttonContext) => PopupMenuButton<_ExportKind>(
                  tooltip: l10n.hlExport,
                  color: ka.surfaceRaised,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(KaTheme.radiusCard),
                    side: BorderSide(color: ka.hairline),
                  ),
                  icon: Icon(context.icons.share, size: 20, color: ka.ink),
                  onSelected: (kind) {
                    final box = buttonContext.findRenderObject() as RenderBox?;
                    final origin = box == null
                        ? null
                        : box.localToGlobal(Offset.zero) & box.size;
                    _export(kind, all, origin);
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: _ExportKind.share,
                      child: Text(l10n.hlExportShare, style: ka.ui(size: 14)),
                    ),
                    PopupMenuItem(
                      value: _ExportKind.copy,
                      child: Text(l10n.hlExportCopy, style: ka.ui(size: 14)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                  child: Text(
                    l10n.hlNotesFilteredEmpty,
                    style: ka
                        .ui(size: 13.5)
                        .copyWith(color: ka.inkMuted, height: 1.5),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 16),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    _HeadingRow(:final title) => Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 6),
                      child: Text(
                        title.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka
                            .ui(size: 11, weight: FontWeight.w600)
                            .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                      ),
                    ),
                    _EntryRow(:final highlight) => _NoteEntry(
                      highlight: highlight,
                      quote: passageText(
                        widget.tokens,
                        highlight.startToken,
                        highlight.endToken,
                        paragraphBreak: ' ¶ ',
                      ),
                      onTap: () => widget.onJump(highlight.startToken),
                      onDelete: () => _delete(highlight),
                    ),
                  },
                ),
        ),
      ],
    );
  }
}

enum _ExportKind { share, copy }

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
        onTap: () {
          Haptics.tick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(KaTheme.radiusPill),
            color: selected
                ? ka.accent.withValues(alpha: 0.14)
                : Colors.transparent,
            border: Border.all(
              color: selected ? ka.accent.withValues(alpha: 0.5) : ka.hairline,
            ),
          ),
          child: Text(
            label,
            style: ka
                .ui(size: 12, weight: FontWeight.w600)
                .copyWith(color: selected ? ka.accent : ka.inkMuted),
          ),
        ),
      ),
    );
  }
}

class _FilterDot extends StatelessWidget {
  const _FilterDot({
    required this.color,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final HighlightColor color;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        radius: 18,
        onTap: () {
          Haptics.tick();
          onTap();
        },
        child: SizedBox(
          width: 32,
          height: 32,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: selected ? 20 : 16,
              height: selected ? 20 : 16,
              decoration: BoxDecoration(
                color: color.ink,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? highlightStroke(color, ka.brightness)
                      : Colors.transparent,
                  width: 2,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoteEntry extends StatelessWidget {
  const _NoteEntry({
    required this.highlight,
    required this.quote,
    required this.onTap,
    required this.onDelete,
  });

  final Highlight highlight;
  final String quote;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final h = highlight;
    final note = h.note?.trim();
    final stroke = highlightStroke(h.color, ka.brightness);
    return Dismissible(
      key: ValueKey('highlight-${h.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: ka.accent.withValues(alpha: 0.14),
        child: Icon(context.icons.delete, color: ka.accent, size: 20),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The ink chip: a stripe of the highlight's own colour, drawn
              // as an underline-style bar when that's how it's marked.
              Container(
                width: 4,
                height: 40,
                margin: const EdgeInsets.only(top: 2, right: 13),
                decoration: BoxDecoration(
                  color: h.underline
                      ? Colors.transparent
                      : h.color.ink.withValues(alpha: 0.85),
                  border: h.underline
                      ? Border(right: BorderSide(color: stroke, width: 2))
                      : null,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      quote,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: readingTextStyle(
                        ReadingFont.serif,
                        size: 14.5,
                        color: ka.ink,
                        style: FontStyle.italic,
                        height: 1.4,
                      ),
                    ),
                    if (note != null && note.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 1, right: 6),
                            child: Icon(
                              context.icons.noteEdit,
                              size: 14,
                              color: stroke,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              note,
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                              style: ka.ui(size: 13.5).copyWith(height: 1.4),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(
                      '${highlightColorName(l10n, h.color)} · '
                      '${formatShortDate(context, h.updatedAt)}',
                      style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l10n.hlDelete,
                onPressed: onDelete,
                icon: Icon(context.icons.delete, size: 18, color: ka.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
