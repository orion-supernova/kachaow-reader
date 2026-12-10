import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../settings/settings_screen.dart';
import '../settings/settings_widgets.dart';
import 'annotations/notebook.dart';
import 'book_search.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';

/// The reader's sheets: the menu, Contents & Bookmarks, Search, and
/// Themes & Settings. They share one visual vocabulary with the rest of the
/// app — surface sheet, drag handle, letter-spaced section caps.

ShapeBorder get _sheetShape => const RoundedRectangleBorder(
  borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
);

Widget _caps(KaTheme ka, String text) => Text(
  text.toUpperCase(),
  style: ka
      .ui(size: 11, weight: FontWeight.w600)
      .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
);

// ---- Menu ----------------------------------------------------------------

/// What the reader menu can do; null entries are hidden.
class ReaderMenuActions {
  const ReaderMenuActions({
    required this.onContents,
    required this.onSearch,
    required this.onAppearance,
    this.onToggleLineGuide,
    this.lineGuideOn = false,
  });

  final VoidCallback onContents;
  final VoidCallback onSearch;
  final VoidCallback onAppearance;
  final VoidCallback? onToggleLineGuide;
  final bool lineGuideOn;
}

/// The reader menu: big, thumb-reachable tiles for the four things you
/// reach for mid-book, then a way into every setting.
Future<void> showReaderMenu(BuildContext context, ReaderMenuActions a) {
  final ka = KaTheme.of(context);
  final l10n = AppLocalizations.of(context)!;
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    shape: _sheetShape,
    builder: (sheet) {
      void run(VoidCallback f) {
        Haptics.tap();
        Navigator.of(sheet).pop();
        f();
      }

      final tiles = <Widget>[
        _MenuTile(
          icon: sheet.icons.contents,
          label: l10n.readerContents,
          onTap: () => run(a.onContents),
        ),
        _MenuTile(
          icon: sheet.icons.search,
          label: l10n.readerSearch,
          onTap: () => run(a.onSearch),
        ),
        _MenuTile(
          icon: sheet.icons.catReadability,
          label: l10n.readerAppearance,
          onTap: () => run(a.onAppearance),
        ),
        if (a.onToggleLineGuide != null)
          _MenuTile(
            icon: sheet.icons.lineGuide,
            label: l10n.readerLineGuide,
            active: a.lineGuideOn,
            onTap: () => run(a.onToggleLineGuide!),
          ),
      ];
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, c) {
                  final perRow = c.maxWidth < 340 ? 2 : tiles.length;
                  final w = (c.maxWidth - (perRow - 1) * 10) / perRow;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final t in tiles) SizedBox(width: w, child: t),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                leading: Icon(sheet.icons.tune, color: ka.inkMuted, size: 20),
                title: Text(l10n.readerAllSettings, style: ka.ui(size: 14)),
                trailing: Icon(
                  sheet.icons.chevronRight,
                  color: ka.inkFaint,
                  size: 18,
                ),
                onTap: () => run(
                  () => Navigator.of(context).push(
                    KaPageRoute<void>(builder: (_) => const SettingsScreen()),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _MenuTile extends StatelessWidget {
  const _MenuTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Material(
      color: active ? ka.accent.withValues(alpha: 0.12) : ka.surfaceRaised,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          // Two label lines at the app's 1.3× text-scale cap still fit.
          height: 90,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: active ? ka.accent.withValues(alpha: 0.45) : ka.hairline,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 22, color: active ? ka.accent : ka.ink),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: ka
                    .ui(size: 12, weight: FontWeight.w600)
                    .copyWith(color: active ? ka.accent : ka.ink, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Contents, Bookmarks & Notes ------------------------------------------

/// The Contents sheet's three faces.
enum ContentsTab { contents, bookmarks, notes }

/// Chapters, bookmarks and the notebook (highlights & notes) in one sheet,
/// like the contents page of a book with its ribbon list and margin notes
/// on the facing pages.
Future<void> showContentsSheet(
  BuildContext context, {
  required String bookId,
  required String title,
  required String author,
  required List<Token> tokens,
  required List<BookChapter> chapters,
  required int currentToken,
  required void Function(int tokenIndex) onJump,
  int? Function(int chapter)? pageForChapter,
  int? Function(int token)? pageForToken,
  ContentsTab initialTab = ContentsTab.contents,
}) {
  final ka = KaTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    isScrollControlled: true,
    shape: _sheetShape,
    builder: (sheet) => _ContentsSheet(
      bookId: bookId,
      title: title,
      author: author,
      tokens: tokens,
      chapters: chapters,
      currentToken: currentToken,
      pageForChapter: pageForChapter,
      pageForToken: pageForToken,
      initialTab: initialTab,
      onJump: (t) {
        Haptics.tap();
        Navigator.of(sheet).pop();
        onJump(t);
      },
    ),
  );
}

class _ContentsSheet extends ConsumerStatefulWidget {
  const _ContentsSheet({
    required this.bookId,
    required this.title,
    required this.author,
    required this.tokens,
    required this.chapters,
    required this.currentToken,
    required this.onJump,
    required this.pageForChapter,
    required this.pageForToken,
    required this.initialTab,
  });

  final String bookId;
  final String title;
  final String author;
  final List<Token> tokens;
  final List<BookChapter> chapters;
  final int currentToken;
  final void Function(int) onJump;
  final int? Function(int chapter)? pageForChapter;

  /// 0-based page of a token, once paginated (sub-entries' page numbers).
  final int? Function(int token)? pageForToken;
  final ContentsTab initialTab;

  @override
  ConsumerState<_ContentsSheet> createState() => _ContentsSheetState();
}

/// One row of the contents list: a chapter, or a deeper heading inside it.
class _TocEntry {
  const _TocEntry({
    required this.chapter,
    required this.title,
    required this.startToken,
    this.depth = 0,
  });

  final int chapter;
  final String? title;
  final int startToken;

  /// 0 for a chapter; 1+ for sub-entries, by how much deeper they are.
  final int depth;

  bool get isChapter => depth == 0;
}

class _ContentsSheetState extends ConsumerState<_ContentsSheet> {
  late ContentsTab _tab = widget.initialTab;
  final ScrollController _scroll = ScrollController();

  static const double _chapterExtent = 56;
  static const double _subExtent = 44;

  /// Chapters with their sub-headings, flattened in reading order.
  late final List<_TocEntry> _entries = [
    for (final c in widget.chapters) ...[
      _TocEntry(chapter: c.index, title: c.title, startToken: c.startToken),
      for (final h in c.subheadings)
        _TocEntry(
          chapter: c.index,
          title: h.title,
          startToken: h.startToken,
          depth: (h.level - c.level).clamp(1, 4),
        ),
    ],
  ];

  /// The entry being read: the last one starting at or before the cursor.
  int get _currentEntry {
    var i = 0;
    while (i + 1 < _entries.length &&
        _entries[i + 1].startToken <= widget.currentToken) {
      i++;
    }
    return i;
  }

  @override
  void initState() {
    super.initState();
    // Open with the current chapter in view, not the top of a long list.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _tab != ContentsTab.contents) {
        return;
      }
      var target = 0.0;
      final current = _currentEntry;
      for (var i = 0; i < current - 2 && i < _entries.length; i++) {
        target += _entries[i].isChapter ? _chapterExtent : _subExtent;
      }
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: SizedBox(
                width: double.infinity,
                child: SegmentedButton<ContentsTab>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                      value: ContentsTab.contents,
                      label: Text(l10n.readerContents),
                    ),
                    ButtonSegment(
                      value: ContentsTab.bookmarks,
                      label: Text(l10n.readerBookmarks),
                    ),
                    ButtonSegment(
                      value: ContentsTab.notes,
                      label: Text(l10n.hlNotesTab),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) {
                    Haptics.tick();
                    setState(() => _tab = s.first);
                  },
                ),
              ),
            ),
            Expanded(
              child: switch (_tab) {
                ContentsTab.contents => _chapterList(ka, l10n),
                ContentsTab.bookmarks => _bookmarkList(ka, l10n),
                ContentsTab.notes => NotebookView(
                  bookId: widget.bookId,
                  title: widget.title,
                  author: widget.author,
                  tokens: widget.tokens,
                  chapters: widget.chapters,
                  onJump: widget.onJump,
                ),
              },
            ),
          ],
        ),
      ),
    );
  }

  /// The table of contents: chapters, with deeper headings nested under
  /// them (indented by level, a step dimmer), each with its page number
  /// once the paged layout knows it.
  Widget _chapterList(KaTheme ka, AppLocalizations l10n) {
    final titled = _entries.where((e) => e.title != null).length;
    if (titled == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Text(
          l10n.readerNoChapters,
          style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted, height: 1.5),
        ),
      );
    }
    final current = _currentEntry;
    return ListView.builder(
      controller: _scroll,
      itemExtentBuilder: (i, _) => i >= _entries.length
          ? null
          : _entries[i].isChapter
          ? _chapterExtent
          : _subExtent,
      itemCount: _entries.length,
      itemBuilder: (context, i) {
        final e = _entries[i];
        final here = i == current;
        final page = e.isChapter
            ? widget.pageForChapter?.call(e.chapter)
            : widget.pageForToken?.call(e.startToken);
        final title = e.title ?? (e.chapter == 0 ? l10n.readerBeginning : '—');
        final color = here
            ? ka.accent
            : e.isChapter
            ? ka.ink
            : ka.inkMuted;
        return InkWell(
          onTap: () => widget.onJump(e.startToken),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: e.isChapter ? 22 : 16,
                  decoration: BoxDecoration(
                    color: here ? ka.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                SizedBox(width: 12.0 + 16.0 * e.depth),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka
                            .ui(
                              size: e.isChapter ? 14 : 13,
                              weight: here ? FontWeight.w600 : FontWeight.w400,
                            )
                            .copyWith(color: color),
                      ),
                      if (here && e.isChapter)
                        Text(
                          l10n.readerYouAreHere,
                          style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
                        ),
                    ],
                  ),
                ),
                if (page != null)
                  Text(
                    '${page + 1}',
                    style: ka
                        .mono(size: e.isChapter ? 12 : 11)
                        .copyWith(
                          color: e.isChapter ? ka.inkMuted : ka.inkFaint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _bookmarkList(KaTheme ka, AppLocalizations l10n) {
    final bookmarks =
        ref.watch(bookmarksProvider(widget.bookId)).value ?? const <Bookmark>[];
    if (bookmarks.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Text(
          l10n.noBookmarksYet,
          style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted, height: 1.5),
        ),
      );
    }
    final sorted = [...bookmarks]
      ..sort((a, b) => a.tokenIndex.compareTo(b.tokenIndex));
    return ListView.separated(
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: sorted.length,
      separatorBuilder: (_, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Divider(height: 1, color: ka.hairline),
      ),
      itemBuilder: (context, i) {
        final b = sorted[i];
        return InkWell(
          onTap: () => widget.onJump(b.tokenIndex),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    context.icons.bookmarkFilled,
                    size: 17,
                    color: ka.accent,
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: ka.ui(size: 13.5).copyWith(height: 1.35),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        formatShortDate(context, b.createdAt),
                        style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.deleteBookmark,
                  onPressed: () {
                    Haptics.tick();
                    ref.read(libraryRepositoryProvider).removeBookmark(b.id);
                  },
                  icon: Icon(
                    context.icons.delete,
                    size: 18,
                    color: ka.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ---- Search --------------------------------------------------------------

/// Full-text search. Results list in reading order with the match lit in
/// its sentence; choosing one jumps there and washes the term on the page.
Future<void> showSearchSheet(
  BuildContext context, {
  required List<ParagraphSlice> paragraphs,
  required List<BookChapter> chapters,
  required void Function(SearchHit hit, String query) onJump,
  String initialQuery = '',
}) {
  final ka = KaTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    isScrollControlled: true,
    shape: _sheetShape,
    builder: (sheet) => _SearchSheet(
      paragraphs: paragraphs,
      chapters: chapters,
      initialQuery: initialQuery,
      onJump: (hit, q) {
        Haptics.tap();
        Navigator.of(sheet).pop();
        onJump(hit, q);
      },
    ),
  );
}

class _SearchSheet extends StatefulWidget {
  const _SearchSheet({
    required this.paragraphs,
    required this.chapters,
    required this.onJump,
    required this.initialQuery,
  });

  final List<ParagraphSlice> paragraphs;
  final List<BookChapter> chapters;
  final void Function(SearchHit, String) onJump;
  final String initialQuery;

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  static const int _limit = 300;
  late final TextEditingController _field = TextEditingController(
    text: widget.initialQuery,
  );
  Timer? _debounce;
  List<SearchHit> _hits = const [];
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery.isNotEmpty) _run(widget.initialQuery);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () => _run(q));
  }

  void _run(String q) {
    if (!mounted) return;
    setState(() {
      _query = q.trim();
      _hits = searchBook(widget.paragraphs, widget.chapters, q, limit: _limit);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    final String? status = _query.isEmpty
        ? null
        : _query.length < 2
        ? l10n.readerSearchTooShort
        : _hits.isEmpty
        ? l10n.readerSearchNoResults
        : _hits.length >= _limit
        ? l10n.readerSearchManyResults(_limit)
        : l10n.readerSearchResults(_hits.length);
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8 - insets * 0.5,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: TextField(
                controller: _field,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _onChanged,
                onSubmitted: _run,
                style: ka.ui(size: 15),
                decoration: InputDecoration(
                  hintText: l10n.readerSearchHint,
                  prefixIcon: Icon(context.icons.search, size: 19),
                  filled: true,
                  fillColor: ka.surfaceRaised,
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: ka.hairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: ka.hairline),
                  ),
                ),
              ),
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 4, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _caps(ka, status),
                ),
              ),
            Expanded(
              child: ListView.separated(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: _hits.length,
                separatorBuilder: (_, _) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Divider(height: 1, color: ka.hairline),
                ),
                itemBuilder: (context, i) {
                  final h = _hits[i];
                  final chapter = widget.chapters.isEmpty
                      ? null
                      : widget.chapters[h.chapter].title;
                  final base = ka
                      .ui(size: 13.5)
                      .copyWith(color: ka.inkMuted, height: 1.4);
                  final end = (h.matchStart + h.matchLength).clamp(
                    0,
                    h.snippet.length,
                  );
                  return InkWell(
                    onTap: () => widget.onJump(h, _query),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 11, 20, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (chapter != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                chapter,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ka
                                    .ui(size: 11, weight: FontWeight.w600)
                                    .copyWith(color: ka.inkMuted),
                              ),
                            ),
                          Text.rich(
                            TextSpan(
                              style: base,
                              children: [
                                TextSpan(
                                  text: h.snippet.substring(0, h.matchStart),
                                ),
                                TextSpan(
                                  text: h.snippet.substring(h.matchStart, end),
                                  style: base.copyWith(
                                    color: ka.ink,
                                    fontWeight: FontWeight.w700,
                                    backgroundColor: ka.accent.withValues(
                                      alpha: 0.16,
                                    ),
                                  ),
                                ),
                                TextSpan(text: h.snippet.substring(end)),
                              ],
                            ),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- Themes & Settings ---------------------------------------------------

/// Everything about how the page looks, changed live over the page itself
/// (the sheet is short and see-through enough to judge the result).
Future<void> showAppearanceSheet(
  BuildContext context, {
  required bool readMode,
}) {
  final ka = KaTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    isScrollControlled: true,
    barrierColor: Colors.black.withValues(alpha: 0.12),
    shape: _sheetShape,
    builder: (_) => _AppearanceSheet(readMode: readMode),
  );
}

/// Themes & Settings, ordered like Apple Books: the light first (what
/// you reach for in a dark room), then the page's look — theme, size,
/// font — then the finer spacing, how pages are laid out and turned, and
/// the Line Guide.
class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet({required this.readMode});

  final bool readMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    void set(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);

    String turnLabel(PageTurnStyle t) => switch (t) {
      PageTurnStyle.curl => l10n.readerPageTurnCurl,
      PageTurnStyle.slide => l10n.readerPageTurnSlide,
      PageTurnStyle.fade => l10n.readerPageTurnFade,
      PageTurnStyle.scroll => l10n.readerPageTurnScroll,
    };

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.62,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            // Light: brightness and warmth, over every reading mode.
            ReaderLightControls(settings: s, onChanged: set),
            const SizedBox(height: 16),
            // Theme swatches — each one previews its own paper and ink.
            Row(
              children: [
                for (final id in KaThemeId.values) ...[
                  Expanded(
                    child: _ThemeSwatch(
                      id: id,
                      selected: s.themeId == id,
                      label: switch (id) {
                        KaThemeId.obsidian => l10n.obsidian,
                        KaThemeId.atelier => l10n.atelier,
                        KaThemeId.velocity => l10n.velocity,
                      },
                      onTap: () => set((x) => x.copyWith(themeId: id)),
                    ),
                  ),
                  if (id != KaThemeId.values.last) const SizedBox(width: 10),
                ],
              ],
            ),
            const SizedBox(height: 14),
            // Text size: the most-used control gets the biggest targets.
            Row(
              children: [
                _SizeButton(
                  label: 'A',
                  small: true,
                  onTap: () => set(
                    (x) => x.copyWith(
                      bookFontSize: (x.bookFontSize - 1).clamp(12.0, 40.0),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        '${s.bookFontSize.round()}',
                        style: ka.mono(size: 15).copyWith(color: ka.ink),
                      ),
                      Text(
                        l10n.readerTextSize,
                        style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
                      ),
                    ],
                  ),
                ),
                _SizeButton(
                  label: 'A',
                  small: false,
                  onTap: () => set(
                    (x) => x.copyWith(
                      bookFontSize: (x.bookFontSize + 1).clamp(12.0, 40.0),
                    ),
                  ),
                ),
              ],
            ),
            SettingsSection(
              title: l10n.readingFont,
              children: [
                SettingSegmented<ReadingFont>(
                  label: l10n.readingFont,
                  value: s.readingFont,
                  options: [
                    (ReadingFont.serif, l10n.serif),
                    (ReadingFont.sans, l10n.sans),
                    (ReadingFont.openDyslexic, l10n.dyslexic),
                  ],
                  onChanged: (v) => set((x) => x.copyWith(readingFont: v)),
                ),
              ],
            ),
            SettingsSection(
              title: l10n.rdSpacing,
              children: [
                SettingSlider(
                  label: l10n.readerLineSpacing,
                  value: s.bookLineHeight,
                  min: 1.1,
                  max: 2.2,
                  divisions: 11,
                  valueLabel: s.bookLineHeight.toStringAsFixed(1),
                  onChanged: (v) => set((x) => x.copyWith(bookLineHeight: v)),
                ),
                SettingSlider(
                  label: l10n.readerMargins,
                  value: s.bookMargin,
                  min: 8,
                  max: 64,
                  divisions: 14,
                  valueLabel: '${s.bookMargin.round()}',
                  onChanged: (v) => set((x) => x.copyWith(bookMargin: v)),
                ),
                SettingSwitch(
                  label: l10n.readerJustify,
                  value: s.bookJustify,
                  onChanged: (v) => set((x) => x.copyWith(bookJustify: v)),
                ),
              ],
            ),
            if (readMode)
              SettingsSection(
                title: l10n.rdPageLayout,
                children: [
                  SettingSegmented<PageTurnStyle>(
                    label: l10n.readerPageTurn,
                    value: s.pageTurnStyle,
                    options: [
                      for (final t in PageTurnStyle.values) (t, turnLabel(t)),
                    ],
                    onChanged: (v) => set((x) => x.copyWith(pageTurnStyle: v)),
                  ),
                  if (isPagedTurnStyle(s.pageTurnStyle))
                    SettingSegmented<PageSpread>(
                      label: l10n.rdSpread,
                      description: l10n.rdSpreadDesc,
                      value: s.pageSpread,
                      options: [
                        (PageSpread.auto, l10n.rdSpreadAuto),
                        (PageSpread.single, l10n.rdSpreadSingle),
                        (PageSpread.double, l10n.rdSpreadDouble),
                      ],
                      onChanged: (v) => set((x) => x.copyWith(pageSpread: v)),
                    ),
                ],
              ),
            if (readMode)
              SettingsSection(
                title: l10n.readerLineGuide,
                children: [
                  SettingSwitch(
                    label: l10n.readerLineGuide,
                    description: l10n.readerLineGuideDesc,
                    value: s.lineGuideEnabled,
                    onChanged: (v) =>
                        set((x) => x.copyWith(lineGuideEnabled: v)),
                  ),
                  if (s.lineGuideEnabled) ...[
                    SettingSlider(
                      label: l10n.readerLineGuideLines,
                      value: s.lineGuideLines.toDouble(),
                      min: 1,
                      max: 5,
                      divisions: 4,
                      valueLabel: '${s.lineGuideLines}',
                      onChanged: (v) =>
                          set((x) => x.copyWith(lineGuideLines: v.round())),
                    ),
                    SettingSlider(
                      label: l10n.readerLineGuideDim,
                      value: s.lineGuideDim,
                      min: 0.2,
                      max: 0.85,
                      divisions: 13,
                      valueLabel: '${(s.lineGuideDim * 100).round()}%',
                      onChanged: (v) => set((x) => x.copyWith(lineGuideDim: v)),
                    ),
                    SettingSwitch(
                      label: l10n.readerLineGuideAutoPace,
                      description: l10n.readerLineGuideAutoPaceDesc(
                        s.targetWpm,
                      ),
                      value: s.lineGuideAutoPace,
                      onChanged: (v) =>
                          set((x) => x.copyWith(lineGuideAutoPace: v)),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Brightness (an in-app dimmer, sun to sun like Apple Books), warm light
/// and "warm after sunset" — shared by the reader's Themes & Settings sheet
/// and Settings → Pages.
class ReaderLightControls extends StatelessWidget {
  const ReaderLightControls({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final AppSettings settings;
  final void Function(AppSettings Function(AppSettings)) onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = settings;
    // Brightness reads as "how bright", the stored value as "how dimmed".
    final brightness = 1 - s.readerDim;
    Widget row({
      required IconData low,
      required IconData high,
      required String label,
      String? lowLabel,
      String? highLabel,
      required double value,
      required double min,
      required ValueChanged<double> onSlide,
    }) => Row(
      children: [
        Icon(low, size: 16, color: ka.inkMuted, semanticLabel: lowLabel),
        Expanded(
          child: Semantics(
            label: label,
            child: Slider(
              value: value.clamp(min, 1.0),
              min: min,
              max: 1,
              divisions: 20,
              onChanged: (v) {
                if (v != value) Haptics.tick();
                onSlide(v);
              },
            ),
          ),
        ),
        Icon(high, size: 22, color: ka.ink, semanticLabel: highLabel),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      decoration: BoxDecoration(
        color: ka.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          row(
            low: context.icons.brightnessLow,
            high: context.icons.brightnessHigh,
            label: l10n.rdBrightness,
            lowLabel: l10n.rdDimmer,
            highLabel: l10n.rdBrighter,
            value: brightness,
            min: 1 - kMaxReaderDim,
            onSlide: (v) => onChanged(
              (x) => x.copyWith(readerDim: ((1 - v) * 20).round() / 20),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 2),
            child: Text(
              l10n.rdWarmLight,
              style: ka
                  .ui(size: 12, weight: FontWeight.w600)
                  .copyWith(color: ka.inkMuted),
            ),
          ),
          row(
            low: context.icons.brightnessHigh,
            high: context.icons.warmLight,
            label: l10n.rdWarmLight,
            value: s.warmLight,
            min: 0,
            onSlide: (v) =>
                onChanged((x) => x.copyWith(warmLight: (v * 20).round() / 20)),
          ),
          SettingSwitch(
            label: l10n.rdAutoWarm,
            description: l10n.rdAutoWarmDesc,
            value: s.autoWarm,
            onChanged: (v) => onChanged((x) => x.copyWith(autoWarm: v)),
          ),
        ],
      ),
    );
  }
}

class _SizeButton extends StatelessWidget {
  const _SizeButton({
    required this.label,
    required this.small,
    required this.onTap,
  });

  final String label;
  final bool small;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Material(
      color: ka.surfaceRaised,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 64,
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: ka.hairline),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: kSerifFamily,
              fontSize: small ? 14 : 22,
              color: ka.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.id,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final KaThemeId id;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final t = KaTheme.forId(id);
    return GestureDetector(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: Container(
          height: 62,
          decoration: BoxDecoration(
            color: t.readerCanvas,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? ka.accent : ka.hairline,
              width: selected ? 2 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                'Aa',
                style: TextStyle(
                  fontFamily: kSerifFamily,
                  fontSize: 18,
                  color: t.readerInk,
                ),
              ),
              Text(
                label,
                style: TextStyle(
                  fontFamily: kUiFamily,
                  fontSize: 10.5,
                  color: t.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
