import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/dates.dart';
import '../../../core/format/letter_case.dart';
import '../../../core/haptics.dart';
import '../../../core/pro/pro.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_toast.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../../models/highlight_color.dart';
import '../../../models/token.dart';
import '../../../providers.dart';
import '../../highlights_export/export_actions.dart';
import '../../pro/pro_badge.dart';
import '../paged/book_layout.dart';
import '../reader_sheet_kit.dart';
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
      return ReaderEmptyState(
        icon: context.icons.highlighter,
        title: l10n.rs2EmptyNotesTitle,
        body: l10n.hlNotesEmpty,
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
          padding: const EdgeInsets.fromLTRB(16, 2, 10, 4),
          child: Row(
            children: [
              // Ink filter: All, then one dot per ink, on a recessed track.
              Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: ka.fill,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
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
                        onTap: () =>
                            setState(() => _filter = _filter == c ? null : c),
                      ),
                  ],
                ),
              ),
              const Spacer(),
              Builder(
                builder: (buttonContext) => Stack(
                  clipBehavior: Clip.none,
                  children: [
                    KaIconButton(
                      key: const ValueKey('notebook-export'),
                      icon: context.icons.share,
                      tooltip: l10n.hlExport,
                      size: 36,
                      iconSize: 18,
                      onPressed: () async {
                        final origin = globalRectOf(buttonContext);
                        if (origin == null) return;
                        // Exporting the whole notebook is Pro; sharing a
                        // single passage stays free.
                        if (!await ProPaywall.ensure(
                              context,
                              ref,
                              ProFeature.annotationExport,
                            ) ||
                            !mounted) {
                          return;
                        }
                        if (!context.mounted) return;
                        final kind = await showReaderChoiceMenu<Object>(
                          context,
                          anchor: origin,
                          choices: [
                            ReaderChoice(
                              _ExportKind.share,
                              l10n.hlExportShare,
                              icon: context.icons.share,
                            ),
                            ReaderChoice(
                              _ExportKind.copy,
                              l10n.hlExportCopy,
                              icon: context.icons.copy,
                            ),
                            // Plain text, CSV, Obsidian, Readwise.
                            for (final c in highlightsExportChoices(context))
                              ReaderChoice<Object>(
                                c.value,
                                c.label,
                                icon: c.icon,
                              ),
                          ],
                        );
                        if (kind == null || !mounted) return;
                        if (kind is _ExportKind) {
                          await _export(kind, all, origin);
                        } else if (kind is HighlightsExportKind &&
                            context.mounted) {
                          await runHighlightsExport(
                            context,
                            ref,
                            kind,
                            bookId: widget.bookId,
                            title: widget.title,
                            author: widget.author,
                            tokens: widget.tokens,
                            chapters: widget.chapters,
                            highlights: all,
                            origin: origin,
                          );
                        }
                      },
                    ),
                    const Positioned(
                      right: -3,
                      top: -3,
                      child: IgnorePointer(child: ProBadge(compact: true)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? ReaderEmptyState(
                  icon: context.icons.highlighter,
                  title: l10n.hlNotesFilteredEmpty,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    _HeadingRow(:final title) => Padding(
                      padding: EdgeInsets.fromLTRB(12, i == 0 ? 10 : 18, 12, 4),
                      child: Text(
                        context.upper(title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka
                            .ui(
                              size: 11.5,
                              weight: FontWeight.w700,
                              color: ka.inkFaint,
                            )
                            .copyWith(letterSpacing: 0.9),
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
    final dark = ka.brightness == Brightness.dark;
    return KaPressable(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      haptic: false,
      selected: selected,
      pressedScale: 0.92,
      hoverColor: Colors.transparent,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          color: selected
              ? (dark ? Colors.white.withValues(alpha: 0.16) : Colors.white)
              : Colors.transparent,
          boxShadow: selected && !dark
              ? const [
                  BoxShadow(
                    color: Color(0x1A000000),
                    blurRadius: 6,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: ka.ui(
            size: 13,
            weight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? ka.ink : ka.inkMuted,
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
      onTap: onTap,
      excludeSemantics: true,
      child: KaPressable(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        haptic: false,
        pressedScale: 0.85,
        hoverColor: Colors.transparent,
        tooltip: label,
        child: SizedBox(
          width: 30,
          height: 36,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              width: selected ? 22 : 16,
              height: selected ? 22 : 16,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? highlightStroke(color, ka.brightness)
                      : Colors.transparent,
                  width: 1.6,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.ink,
                  shape: BoxShape.circle,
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
    final dark = ka.brightness == Brightness.dark;
    return Dismissible(
      key: ValueKey('highlight-${h.id}'),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => onDelete(),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: ka.accent.withValues(alpha: dark ? 0.22 : 0.12),
          borderRadius: BorderRadius.circular(KaTheme.radiusCard),
        ),
        child: Icon(context.icons.delete, color: ka.accent, size: 20),
      ),
      child: KaPressable(
        onTap: onTap,
        pressedScale: 1,
        pressedOpacity: 0.6,
        borderRadius: BorderRadius.circular(KaTheme.radiusCard),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 0, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The passage, marked as it is on the page: a wash of
                    // its ink, or an ink rule beside it when underlined.
                    Container(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                      decoration: BoxDecoration(
                        color: h.underline
                            ? null
                            : highlightFill(
                                h.color,
                                ka.brightness,
                              ).withValues(alpha: dark ? 0.16 : 0.22),
                        borderRadius: BorderRadius.circular(10),
                        border: Border(
                          left: BorderSide(color: stroke, width: 3),
                        ),
                      ),
                      child: Text(
                        quote,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style:
                            readingTextStyle(
                              ReadingFont.serif,
                              size: 15,
                              color: ka.ink,
                              style: FontStyle.italic,
                              height: 1.42,
                            ).copyWith(
                              decoration: h.underline
                                  ? TextDecoration.underline
                                  : null,
                              decorationColor: stroke,
                              decorationThickness: 1.6,
                            ),
                      ),
                    ),
                    if (note != null && note.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 2, right: 8),
                              child: Icon(
                                context.icons.noteEdit,
                                size: 15,
                                color: ka.inkMuted,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                note,
                                maxLines: 6,
                                overflow: TextOverflow.ellipsis,
                                style: ka.ui(size: 14.5).copyWith(height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 2),
                      child: Text(
                        '${highlightColorName(l10n, h.color)}  ·  '
                        '${formatShortDate(context, h.updatedAt)}',
                        style: ka.ui(size: 12, color: ka.inkMuted),
                      ),
                    ),
                  ],
                ),
              ),
              KaIconButton(
                icon: context.icons.delete,
                tooltip: l10n.hlDelete,
                filled: false,
                size: 34,
                iconSize: 17,
                color: ka.inkFaint,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
