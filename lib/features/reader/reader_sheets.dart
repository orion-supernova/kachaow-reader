import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../settings/settings_screen.dart';
import 'annotations/notebook.dart';
import 'annotations/notes_export.dart' show chapterIndexFor;
import 'book_search.dart';
import 'paged/book_layout.dart';
import 'reader_context.dart';
import 'reader_light.dart' show kWarmAmber;
import 'reader_sheet_kit.dart';

/// The reader's sheets: the menu, Contents / Bookmarks / Notes, Search, and
/// Themes & Settings. One vocabulary throughout: Ka sheets (a floating
/// panel on wide windows), soft filled cards instead of outlined boxes,
/// Hanken Grotesk for the interface, the book's own serif where the book
/// speaks (quotes, snippets, previews).

Widget _caps(KaTheme ka, String text) => Text(
  text.toUpperCase(),
  style: ka
      .ui(size: 11.5, weight: FontWeight.w700, color: ka.inkFaint)
      .copyWith(letterSpacing: 0.9),
);

const _tabular = [FontFeature.tabularFigures()];

/// Pages or Scroll: the two reading layouts. Going back to Pages restores
/// the turn style last used there.
AppSettings _withLayout(AppSettings x, {required bool paged}) {
  if (paged) {
    if (isPagedTurnStyle(x.pageTurnStyle)) return x;
    final back = isPagedTurnStyle(x.lastPagedTurnStyle)
        ? x.lastPagedTurnStyle
        : PageTurnStyle.curl;
    return x.copyWith(pageTurnStyle: back);
  }
  if (!isPagedTurnStyle(x.pageTurnStyle)) return x;
  return x.copyWith(
    pageTurnStyle: PageTurnStyle.scroll,
    lastPagedTurnStyle: x.pageTurnStyle,
  );
}

/// The Pages / Scroll switch, shared by the menu and Themes & Settings.
class _LayoutSwitch extends ConsumerWidget {
  const _LayoutSwitch({this.height = 40});

  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final paged = isPagedTurnStyle(
      ref.watch(settingsProvider.select((s) => s.pageTurnStyle)),
    );
    return Semantics(
      label: l10n.rs2Layout,
      container: true,
      child: KaSegmented<bool>(
        height: height,
        value: paged,
        options: [(true, l10n.rs2Pages), (false, l10n.rs2Scroll)],
        onChanged: (v) => ref
            .read(settingsProvider.notifier)
            .update((x) => _withLayout(x, paged: v)),
      ),
    );
  }
}

// ---- Menu ----------------------------------------------------------------

/// What the reader menu can do; null entries are hidden.
class ReaderMenuActions {
  const ReaderMenuActions({
    required this.onContents,
    required this.onSearch,
    required this.onAppearance,
    this.onToggleLineGuide,
    this.lineGuideOn = false,
    this.showLayout,
  });

  final VoidCallback onContents;
  final VoidCallback onSearch;
  final VoidCallback onAppearance;
  final VoidCallback? onToggleLineGuide;
  final bool lineGuideOn;

  /// Offer the Pages / Scroll switch at the top. Defaults to Read mode,
  /// which is when the Line Guide toggle is offered too.
  final bool? showLayout;

  bool get _layout => showLayout ?? onToggleLineGuide != null;
}

/// The reader menu: the reading layout up top, then four big, clearly
/// labelled actions, then a way into every setting. A bottom sheet on
/// phones, a popover under the reader's controls on wide windows.
Future<void> showReaderMenu(BuildContext context, ReaderMenuActions a) {
  final l10n = AppLocalizations.of(context)!;
  return showReaderPanel<void>(
    context,
    panelWidth: 360,
    builder: (sheet) {
      void run(VoidCallback f) {
        Haptics.tap();
        Navigator.of(sheet).pop();
        f();
      }

      final icons = sheet.icons;
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (a._layout) ...[
                const _LayoutSwitch(height: 40),
                const SizedBox(height: 14),
              ],
              ReaderCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    _MenuRow(
                      icon: icons.contents,
                      title: l10n.readerContents,
                      subtitle: l10n.rs2MenuContentsDesc,
                      onTap: () => run(a.onContents),
                    ),
                    const ReaderCardDivider(indent: 66),
                    _MenuRow(
                      icon: icons.search,
                      title: l10n.readerSearch,
                      subtitle: l10n.rs2MenuSearchDesc,
                      onTap: () => run(a.onSearch),
                    ),
                    const ReaderCardDivider(indent: 66),
                    _MenuRow(
                      icon: icons.catReadability,
                      title: l10n.readerAppearance,
                      subtitle: l10n.rs2MenuAppearanceDesc,
                      onTap: () => run(a.onAppearance),
                    ),
                    if (a.onToggleLineGuide != null) ...[
                      const ReaderCardDivider(indent: 66),
                      _MenuRow(
                        icon: icons.lineGuide,
                        title: l10n.readerLineGuide,
                        subtitle: l10n.rs2MenuLineGuideDesc,
                        active: a.lineGuideOn,
                        onTap: () => run(a.onToggleLineGuide!),
                        trailing: IgnorePointer(
                          child: KaSwitch(
                            value: a.lineGuideOn,
                            onChanged: (_) {},
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ReaderCard(
                padding: EdgeInsets.zero,
                child: _MenuRow(
                  icon: icons.tune,
                  title: l10n.readerAllSettings,
                  compact: true,
                  chevron: true,
                  onTap: () => run(
                    () => Navigator.of(context).push(
                      KaPageRoute<void>(builder: (_) => const SettingsScreen()),
                    ),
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

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.active = false,
    this.compact = false,
    this.chevron = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool active;
  final bool compact;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final tint = active
        ? ka.accent.withValues(alpha: dark ? 0.22 : 0.12)
        : (dark
              ? Colors.white.withValues(alpha: 0.08)
              : ka.surfaceRaised);
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.985,
      pressedOpacity: 0.7,
      borderRadius: BorderRadius.circular(KaTheme.radiusCard),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compact ? 52 : 64),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: dark || active
                      ? null
                      : const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 3,
                            offset: Offset(0, 1),
                          ),
                        ],
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: active ? ka.accent : ka.ink,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.ui(size: 16, weight: FontWeight.w600),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ka
                              .ui(size: 13, color: ka.inkMuted)
                              .copyWith(height: 1.25),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 10), trailing!],
              if (chevron)
                Icon(
                  context.icons.chevronRight,
                  size: 16,
                  color: ka.inkFaint.withValues(alpha: 0.8),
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
  return showReaderPanel<void>(
    context,
    panelWidth: 440,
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

  static const double _chapterExtent = 58;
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
    final height = MediaQuery.sizeOf(context).height * 0.74;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            // The book itself heads its contents, as on a title page.
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 10, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.display(size: 21),
                        ),
                        if (widget.author.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              widget.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ka.ui(size: 13.5, color: ka.inkMuted),
                            ),
                          ),
                      ],
                    ),
                  ),
                  ReaderCloseButton(tooltip: l10n.rs2Close),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: KaSegmented<ContentsTab>(
                value: _tab,
                options: [
                  (ContentsTab.contents, l10n.readerContents),
                  (ContentsTab.bookmarks, l10n.readerBookmarks),
                  (ContentsTab.notes, l10n.hlNotesTab),
                ],
                onChanged: (t) => setState(() => _tab = t),
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey(_tab),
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The table of contents: chapters, with deeper headings nested under
  /// them (indented by level, smaller and quieter), each with its page
  /// number once the paged layout knows it. The chapter being read sits
  /// on a soft accent wash.
  Widget _chapterList(KaTheme ka, AppLocalizations l10n) {
    final titled = _entries.where((e) => e.title != null).length;
    if (titled == 0) {
      return ReaderEmptyState(
        icon: context.icons.contents,
        title: l10n.rs2EmptyChaptersTitle,
        body: l10n.readerNoChapters,
      );
    }
    final current = _currentEntry;
    final dark = ka.brightness == Brightness.dark;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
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
        return KaPressable(
          onTap: () => widget.onJump(e.startToken),
          pressedScale: 1,
          pressedOpacity: 0.6,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: here
                  ? ka.accent.withValues(alpha: dark ? 0.14 : 0.075)
                  : null,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                SizedBox(width: 18.0 * e.depth),
                if (!e.isChapter)
                  Container(
                    width: 4,
                    height: 4,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: here ? ka.accent : ka.inkFaint,
                      shape: BoxShape.circle,
                    ),
                  ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka.ui(
                          size: e.isChapter ? 16 : 14,
                          weight: e.isChapter || here
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: color,
                        ),
                      ),
                      if (here && e.isChapter)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            l10n.readerYouAreHere,
                            style: ka.ui(
                              size: 12,
                              weight: FontWeight.w500,
                              color: ka.accent.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (page != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      '${page + 1}',
                      style: ka
                          .ui(
                            size: e.isChapter ? 14 : 13,
                            weight: e.isChapter
                                ? FontWeight.w500
                                : FontWeight.w400,
                            color: here
                                ? ka.accent
                                : e.isChapter
                                ? ka.inkMuted
                                : ka.inkFaint,
                          )
                          .copyWith(fontFeatures: _tabular),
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
      return ReaderEmptyState(
        icon: context.icons.bookmark,
        title: l10n.rs2EmptyBookmarksTitle,
        body: l10n.rs2EmptyBookmarksBody,
      );
    }
    final sorted = [...bookmarks]
      ..sort((a, b) => a.tokenIndex.compareTo(b.tokenIndex));
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const Padding(
        padding: EdgeInsets.only(left: 48, right: 12),
        child: ReaderCardDivider(),
      ),
      itemBuilder: (context, i) {
        final b = sorted[i];
        final c = chapterIndexFor(widget.chapters, b.tokenIndex);
        final chapter = c == null
            ? null
            : (widget.chapters[c].title ?? l10n.readerBeginning);
        final page = widget.pageForToken?.call(b.tokenIndex);
        final meta = [
          ?chapter,
          if (page != null) l10n.rs2PageShort(page + 1),
          formatShortDate(context, b.createdAt),
        ].join('  ·  ');
        return KaPressable(
          onTap: () => widget.onJump(b.tokenIndex),
          pressedScale: 1,
          pressedOpacity: 0.6,
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Icon(
                    context.icons.bookmarkFilled,
                    size: 20,
                    color: ka.accent,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        b.preview,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: readingTextStyle(
                          ReadingFont.serif,
                          size: 15,
                          color: ka.ink,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka
                            .ui(size: 12, color: ka.inkMuted)
                            .copyWith(fontFeatures: _tabular),
                      ),
                    ],
                  ),
                ),
                KaIconButton(
                  icon: context.icons.delete,
                  tooltip: l10n.deleteBookmark,
                  filled: false,
                  size: 34,
                  iconSize: 17,
                  color: ka.inkFaint,
                  onPressed: () {
                    Haptics.tick();
                    ref.read(libraryRepositoryProvider).removeBookmark(b.id);
                  },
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
  return showReaderPanel<void>(
    context,
    panelWidth: 480,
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
    setState(() {}); // the clear button follows the text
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

  void _clear() {
    _debounce?.cancel();
    _field.clear();
    _run('');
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
    final Widget body;
    if (_query.isEmpty) {
      body = ReaderEmptyState(
        icon: context.icons.search,
        title: l10n.rs2SearchEmptyTitle,
        body: l10n.rs2SearchEmptyBody,
      );
    } else if (_query.length >= 2 && _hits.isEmpty) {
      body = ReaderEmptyState(
        icon: context.icons.search,
        title: l10n.readerSearchNoResults,
        body: l10n.rs2SearchNoneBody,
      );
    } else {
      body = ListView.separated(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        itemCount: _hits.length,
        separatorBuilder: (_, _) => const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12),
          child: ReaderCardDivider(),
        ),
        itemBuilder: (context, i) => _SearchRow(
          hit: _hits[i],
          chapter: widget.chapters.isEmpty
              ? null
              : widget.chapters[_hits[i].chapter].title,
          onTap: () => widget.onJump(_hits[i], _query),
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8 - insets * 0.5,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: _SearchField(
                      controller: _field,
                      hint: l10n.readerSearchHint,
                      clearLabel: l10n.rs2ClearSearch,
                      onChanged: _onChanged,
                      onSubmitted: _run,
                      onClear: _clear,
                    ),
                  ),
                  const SizedBox(width: 2),
                  ReaderCloseButton(tooltip: l10n.rs2Close),
                ],
              ),
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 6, 22, 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _caps(ka, status),
                ),
              ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}

/// The kit's search field: a recessed rounded well, a glass glyph, no
/// underline, a clear button once there's text.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: ka.fill,
        borderRadius: BorderRadius.circular(13),
      ),
      padding: const EdgeInsets.only(left: 12),
      child: Row(
        children: [
          Icon(context.icons.search, size: 18, color: ka.inkMuted),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: onChanged,
              onSubmitted: onSubmitted,
              cursorColor: ka.accent,
              style: ka.ui(size: 16),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: ka.ui(size: 16, color: ka.inkFaint),
                filled: false,
                isCollapsed: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            KaPressable(
              onTap: onClear,
              tooltip: clearLabel,
              semanticLabel: clearLabel,
              pressedScale: 0.85,
              hoverColor: Colors.transparent,
              child: SizedBox(
                width: 40,
                height: 44,
                child: Center(
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: ka.inkFaint.withValues(alpha: 0.55),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      context.icons.close,
                      size: 11,
                      color: ka.surfaceRaised,
                    ),
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}

class _SearchRow extends StatelessWidget {
  const _SearchRow({
    required this.hit,
    required this.chapter,
    required this.onTap,
  });

  final SearchHit hit;
  final String? chapter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final h = hit;
    final base = readingTextStyle(
      ReadingFont.serif,
      size: 15,
      color: ka.inkMuted,
      height: 1.45,
    );
    final end = (h.matchStart + h.matchLength).clamp(0, h.snippet.length);
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.6,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (chapter != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  chapter!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(
                    size: 12,
                    weight: FontWeight.w600,
                    color: ka.inkFaint,
                  ),
                ),
              ),
            Text.rich(
              TextSpan(
                style: base,
                children: [
                  TextSpan(text: h.snippet.substring(0, h.matchStart)),
                  TextSpan(
                    text: h.snippet.substring(h.matchStart, end),
                    style: base.copyWith(
                      color: ka.ink,
                      fontWeight: FontWeight.w700,
                      backgroundColor: ka.accent.withValues(
                        alpha: dark ? 0.3 : 0.15,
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
  }
}

// ---- Themes & Settings ---------------------------------------------------

/// Everything about how the page looks, changed live over the page itself
/// (the barrier is light, so the result can be judged as you go).
Future<void> showAppearanceSheet(
  BuildContext context, {
  required bool readMode,
}) {
  return showReaderPanel<void>(
    context,
    panelWidth: 400,
    maxHeightFraction: 0.88,
    barrierColor: Colors.black.withValues(alpha: 0.08),
    builder: (_) => _AppearanceSheet(readMode: readMode),
  );
}

/// Themes & Settings: the reading layout first (Pages or Scroll, so the
/// infinite scroll is never hidden), how pages turn, then the light, the
/// page's look (theme, size, font) and, behind Customize, the finer
/// spacing. The Line Guide closes the sheet.
class _AppearanceSheet extends ConsumerStatefulWidget {
  const _AppearanceSheet({required this.readMode});

  final bool readMode;

  @override
  ConsumerState<_AppearanceSheet> createState() => _AppearanceSheetState();
}

class _AppearanceSheetState extends ConsumerState<_AppearanceSheet> {
  bool _customize = false;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    final readMode = widget.readMode;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final grow = Duration(milliseconds: reduce ? 0 : 240);
    void set(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);
    final paged = isPagedTurnStyle(s.pageTurnStyle);

    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSheetHeader(
            title: l10n.readerAppearance,
            onClose: () => Navigator.of(context).maybePop(),
            closeTooltip: l10n.rs2Close,
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
              children: [
                if (readMode) ...[
                  const _LayoutSwitch(height: 40),
                  AnimatedSize(
                    duration: grow,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: paged
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _TurnStylePicker(
                                  value: s.pageTurnStyle,
                                  onChanged: (v) => set(
                                    (x) => x.copyWith(
                                      pageTurnStyle: v,
                                      lastPagedTurnStyle: v,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                _SpreadRow(
                                  value: s.pageSpread,
                                  onChanged: (v) =>
                                      set((x) => x.copyWith(pageSpread: v)),
                                ),
                              ],
                            ),
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
                            child: Text(
                              l10n.rs2ScrollHint,
                              style: ka.ui(size: 13, color: ka.inkMuted),
                            ),
                          ),
                  ),
                  const SizedBox(height: 18),
                ],
                // Light: brightness and warmth, over every reading mode.
                ReaderLightControls(settings: s, onChanged: set, compact: true),
                const SizedBox(height: 18),
                ReaderSectionLabel(l10n.rs2Theme),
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
                      if (id != KaThemeId.values.last)
                        const SizedBox(width: 10),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                ReaderSectionLabel(l10n.rs2Text),
                _TextSizeStepper(
                  size: s.bookFontSize,
                  onStep: (d) => set(
                    (x) => x.copyWith(
                      bookFontSize: (x.bookFontSize + d).clamp(12.0, 40.0),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final (f, name) in [
                      (ReadingFont.serif, l10n.serif),
                      (ReadingFont.sans, l10n.sans),
                      (ReadingFont.openDyslexic, l10n.dyslexic),
                    ]) ...[
                      Expanded(
                        child: _FontTile(
                          font: f,
                          label: name,
                          selected: s.readingFont == f,
                          onTap: () => set((x) => x.copyWith(readingFont: f)),
                        ),
                      ),
                      if (f != ReadingFont.openDyslexic)
                        const SizedBox(width: 10),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                ReaderCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Disclosure(
                        icon: context.icons.tune,
                        title: l10n.rs2Customize,
                        subtitle: l10n.rs2CustomizeDesc,
                        open: _customize,
                        onTap: () => setState(() => _customize = !_customize),
                      ),
                      AnimatedSize(
                        duration: grow,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: !_customize
                            ? const SizedBox(width: double.infinity)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const ReaderCardDivider(),
                                  ReaderSliderRow(
                                    label: l10n.readerLineSpacing,
                                    value: s.bookLineHeight,
                                    min: 1.1,
                                    max: 2.2,
                                    divisions: 11,
                                    valueLabel: s.bookLineHeight
                                        .toStringAsFixed(1),
                                    onChanged: (v) => set(
                                      (x) => x.copyWith(bookLineHeight: v),
                                    ),
                                  ),
                                  ReaderSliderRow(
                                    label: l10n.readerMargins,
                                    value: s.bookMargin,
                                    min: 8,
                                    max: 64,
                                    divisions: 14,
                                    valueLabel: '${s.bookMargin.round()}',
                                    onChanged: (v) =>
                                        set((x) => x.copyWith(bookMargin: v)),
                                  ),
                                  const ReaderCardDivider(),
                                  ReaderSwitchRow(
                                    label: l10n.readerJustify,
                                    value: s.bookJustify,
                                    onChanged: (v) =>
                                        set((x) => x.copyWith(bookJustify: v)),
                                  ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
                if (readMode) ...[
                  const SizedBox(height: 10),
                  ReaderCard(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ReaderSwitchRow(
                          icon: context.icons.lineGuide,
                          label: l10n.readerLineGuide,
                          description: s.lineGuideEnabled
                              ? l10n.readerLineGuideDesc
                              : l10n.rs2MenuLineGuideDesc,
                          value: s.lineGuideEnabled,
                          onChanged: (v) =>
                              set((x) => x.copyWith(lineGuideEnabled: v)),
                        ),
                        AnimatedSize(
                          duration: grow,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topCenter,
                          child: !s.lineGuideEnabled
                              ? const SizedBox(width: double.infinity)
                              : Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const ReaderCardDivider(),
                                    ReaderSliderRow(
                                      label: l10n.readerLineGuideLines,
                                      value: s.lineGuideLines.toDouble(),
                                      min: 1,
                                      max: 5,
                                      divisions: 4,
                                      valueLabel: '${s.lineGuideLines}',
                                      onChanged: (v) => set(
                                        (x) => x.copyWith(
                                          lineGuideLines: v.round(),
                                        ),
                                      ),
                                    ),
                                    ReaderSliderRow(
                                      label: l10n.readerLineGuideDim,
                                      value: s.lineGuideDim,
                                      min: 0.2,
                                      max: 0.85,
                                      divisions: 13,
                                      valueLabel:
                                          '${(s.lineGuideDim * 100).round()}%',
                                      onChanged: (v) => set(
                                        (x) => x.copyWith(lineGuideDim: v),
                                      ),
                                    ),
                                    const ReaderCardDivider(),
                                    ReaderSwitchRow(
                                      label: l10n.readerLineGuideAutoPace,
                                      description: l10n
                                          .readerLineGuideAutoPaceDesc(
                                            s.targetWpm,
                                          ),
                                      value: s.lineGuideAutoPace,
                                      onChanged: (v) => set(
                                        (x) =>
                                            x.copyWith(lineGuideAutoPace: v),
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A disclosure row: tap to open or close the section below it.
class _Disclosure extends StatelessWidget {
  const _Disclosure({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.open,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      expanded: open,
      child: KaPressable(
        onTap: onTap,
        pressedScale: 1,
        pressedOpacity: 0.6,
        hoverColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 19, color: ka.inkMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: ka.ui(size: 15, weight: FontWeight.w500)),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle,
                          style: ka.ui(size: 12.5, color: ka.inkMuted),
                        ),
                      ),
                    ],
                  ),
                ),
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: Icon(
                    context.icons.chevronRight,
                    size: 16,
                    color: ka.inkFaint,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Curl / Slide / Fade as three tiles, each with a small drawing of the
/// motion it makes.
class _TurnStylePicker extends StatelessWidget {
  const _TurnStylePicker({required this.value, required this.onChanged});

  final PageTurnStyle value;
  final ValueChanged<PageTurnStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final styles = [
      (PageTurnStyle.curl, l10n.readerPageTurnCurl),
      (PageTurnStyle.slide, l10n.readerPageTurnSlide),
      (PageTurnStyle.fade, l10n.readerPageTurnFade),
    ];
    return Semantics(
      label: l10n.rs2TurnStyle,
      container: true,
      child: Row(
        children: [
          for (final (i, (style, label)) in styles.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(
              child: _SelectTile(
                selected: value == style,
                label: label,
                onTap: () => onChanged(style),
                child: SizedBox(
                  width: 46,
                  height: 30,
                  child: CustomPaint(
                    painter: _TurnGlyphPainter(
                      style: style,
                      ka: KaTheme.of(context),
                      selected: value == style,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A selectable tile: a soft card holding a preview over its label; the
/// chosen one lifts onto the sheet's surface with an accent ring.
class _SelectTile extends StatelessWidget {
  const _SelectTile({
    required this.selected,
    required this.label,
    required this.onTap,
    required this.child,
    this.height = 72,
  });

  final bool selected;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    return KaPressable(
      onTap: selected
          ? null
          : () {
              Haptics.tick();
              onTap();
            },
      haptic: false,
      selected: selected,
      semanticLabel: label,
      pressedScale: 0.95,
      borderRadius: BorderRadius.circular(KaTheme.radiusCard),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        height: height,
        decoration: BoxDecoration(
          color: selected
              ? (dark ? Colors.white.withValues(alpha: 0.1) : ka.surfaceRaised)
              : readerCardColor(ka),
          borderRadius: BorderRadius.circular(KaTheme.radiusCard),
          border: Border.all(
            color: selected ? ka.accent : Colors.transparent,
            width: 1.6,
          ),
          boxShadow: selected && !dark
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(child: child),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(
                  size: 12.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Little drawings of the three page turns: a page with its corner lifted,
/// a page sliding off another, and a page dissolving into the next.
class _TurnGlyphPainter extends CustomPainter {
  _TurnGlyphPainter({
    required this.style,
    required this.ka,
    required this.selected,
  });

  final PageTurnStyle style;
  final KaTheme ka;
  final bool selected;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = ka.brightness == Brightness.dark;
    final line = (selected ? ka.ink : ka.inkMuted).withValues(alpha: 0.9);
    final paper = dark ? const Color(0xFF3A3A44) : Colors.white;
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = line;
    final fill = Paint()..color = paper;
    final text = Paint()
      ..color = line.withValues(alpha: 0.5)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    void lines(Rect r, {double to = 1}) {
      for (var i = 0; i < 4; i++) {
        final y = r.top + 7 + i * 5.0;
        if (y > r.bottom - 5) break;
        final w = (r.width - 10) * (i == 3 ? 0.55 : 1) * to;
        canvas.drawLine(
          Offset(r.left + 5, y),
          Offset(r.left + 5 + w, y),
          text,
        );
      }
    }

    RRect page(Rect r) => RRect.fromRectAndRadius(r, const Radius.circular(3));

    switch (style) {
      case PageTurnStyle.curl:
        final r = Rect.fromLTWH(size.width / 2 - 13, 1, 26, size.height - 2);
        const fold = 10.0;
        final path = Path()
          ..moveTo(r.left + 3, r.top)
          ..lineTo(r.right - 3, r.top)
          ..quadraticBezierTo(r.right, r.top, r.right, r.top + 3)
          ..lineTo(r.right, r.bottom - fold)
          ..lineTo(r.right - fold, r.bottom)
          ..lineTo(r.left + 3, r.bottom)
          ..quadraticBezierTo(r.left, r.bottom, r.left, r.bottom - 3)
          ..lineTo(r.left, r.top + 3)
          ..quadraticBezierTo(r.left, r.top, r.left + 3, r.top)
          ..close();
        canvas.drawPath(path, fill);
        lines(r);
        canvas.drawPath(path, edge);
        // The lifted corner.
        final flap = Path()
          ..moveTo(r.right, r.bottom - fold)
          ..quadraticBezierTo(
            r.right - fold * 0.95,
            r.bottom - fold * 0.95,
            r.right - fold,
            r.bottom,
          )
          ..close();
        canvas.drawPath(
          flap,
          Paint()..color = (selected ? ka.accent : line).withValues(alpha: 0.35),
        );
        canvas.drawPath(flap, edge);
      case PageTurnStyle.slide:
        final back = Rect.fromLTWH(size.width / 2 - 6, 1, 24, size.height - 2);
        final front = back.shift(const Offset(-13, 0));
        canvas.drawRRect(page(back), fill);
        lines(back);
        canvas.drawRRect(
          page(back),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = line.withValues(alpha: 0.45),
        );
        canvas.drawRRect(page(front), fill);
        lines(front);
        canvas.drawRRect(page(front), edge);
        // Motion marks.
        final m = Paint()
          ..color = (selected ? ka.accent : line).withValues(alpha: 0.8)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(
          Offset(front.left - 3, size.height / 2 - 4),
          Offset(front.left - 8, size.height / 2 - 4),
          m,
        );
        canvas.drawLine(
          Offset(front.left - 3, size.height / 2 + 2),
          Offset(front.left - 10, size.height / 2 + 2),
          m,
        );
      case PageTurnStyle.fade:
      case PageTurnStyle.scroll:
        final r = Rect.fromLTWH(size.width / 2 - 13, 1, 26, size.height - 2);
        final shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            paper,
            paper.withValues(alpha: 0.2),
          ],
        ).createShader(r);
        canvas.drawRRect(page(r), Paint()..shader = shader);
        lines(r, to: 0.85);
        canvas.drawRRect(
          page(r),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..shader = LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [line, line.withValues(alpha: 0.15)],
            ).createShader(r),
        );
        final dot = Paint()
          ..color = (selected ? ka.accent : line).withValues(alpha: 0.7);
        canvas.drawCircle(Offset(r.right + 4, r.top + 5), 1.4, dot);
        canvas.drawCircle(Offset(r.right + 7, r.top + 10), 1.0, dot);
    }
  }

  @override
  bool shouldRepaint(_TurnGlyphPainter old) =>
      old.style != style || old.ka != ka || old.selected != selected;
}

/// "Pages on screen": Auto / One / Two, on one line.
class _SpreadRow extends StatelessWidget {
  const _SpreadRow({required this.value, required this.onChanged});

  final PageSpread value;
  final ValueChanged<PageSpread> onChanged;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Tooltip(
      message: l10n.rdSpreadDesc,
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                l10n.rdSpread,
                style: ka.ui(size: 14.5, weight: FontWeight.w500),
              ),
            ),
            SizedBox(
              width: 172,
              child: KaSegmented<PageSpread>(
                height: 32,
                value: value,
                options: [
                  (PageSpread.auto, l10n.rdSpreadAuto),
                  (PageSpread.single, l10n.rdSpreadSingle),
                  (PageSpread.double, l10n.rdSpreadDouble),
                ],
                onChanged: onChanged,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Brightness (an in-app dimmer, sun to sun) and warm light (sun to moon,
/// in amber), with "warm after sunset". [compact] drops the explanatory
/// notes for the reader's sheet.
class ReaderLightControls extends StatelessWidget {
  const ReaderLightControls({
    super.key,
    required this.settings,
    required this.onChanged,
    this.compact = false,
  });

  final AppSettings settings;
  final void Function(AppSettings Function(AppSettings)) onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = settings;
    // Brightness reads as "how bright", the stored value as "how dimmed".
    final brightness = 1 - s.readerDim;
    final pct = '${(brightness * 100).round()}%';
    return ReaderCard(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KaSlider(
            value: brightness.clamp(1 - kMaxReaderDim, 1.0),
            min: 1 - kMaxReaderDim,
            max: 1,
            divisions: 20,
            semanticLabel: l10n.rdBrightness,
            semanticValue: pct,
            leading: Icon(
              context.icons.brightnessLow,
              size: 16,
              color: ka.inkMuted,
              semanticLabel: l10n.rdDimmer,
            ),
            trailing: Icon(
              context.icons.brightnessHigh,
              size: 22,
              color: ka.ink,
              semanticLabel: l10n.rdBrighter,
            ),
            color: ka.ink.withValues(alpha: 0.85),
            onChanged: (v) => onChanged(
              (x) => x.copyWith(readerDim: ((1 - v) * 20).round() / 20),
            ),
          ),
          KaSlider(
            value: s.warmLight.clamp(0.0, 1.0),
            divisions: 20,
            semanticLabel: l10n.rdWarmLight,
            semanticValue: '${(s.warmLight * 100).round()}%',
            leading: Icon(
              context.icons.brightnessHigh,
              size: 16,
              color: ka.inkMuted,
            ),
            trailing: Icon(
              context.icons.warmLight,
              size: 20,
              color: Color.lerp(ka.ink, kWarmAmber, 0.6),
            ),
            color: kWarmAmber,
            onChanged: (v) =>
                onChanged((x) => x.copyWith(warmLight: (v * 20).round() / 20)),
          ),
          if (!compact)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                l10n.rdWarmLightDesc,
                style: ka.ui(size: 12.5, color: ka.inkMuted),
              ),
            ),
          const ReaderCardDivider(),
          ReaderSwitchRow(
            label: l10n.rdAutoWarm,
            description: compact ? null : l10n.rdAutoWarmDesc,
            value: s.autoWarm,
            onChanged: (v) => onChanged((x) => x.copyWith(autoWarm: v)),
          ),
        ],
      ),
    );
  }
}

/// Text size: smaller and larger "A"s either side of the size itself.
class _TextSizeStepper extends StatelessWidget {
  const _TextSizeStepper({required this.size, required this.onStep});

  final double size;
  final ValueChanged<double> onStep;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final value = size.round();
    Widget step(String glyph, double glyphSize, double d, String label,
        bool enabled) => Expanded(
      child: KaPressable(
        onTap: enabled
            ? () {
                Haptics.tick();
                onStep(d);
              }
            : null,
        haptic: false,
        semanticLabel: label,
        tooltip: label,
        pressedScale: 0.92,
        borderRadius: BorderRadius.circular(KaTheme.radiusCard),
        child: SizedBox(
          height: 52,
          child: Center(
            child: Text(
              glyph,
              style: TextStyle(
                fontFamily: kSerifFamily,
                fontSize: glyphSize,
                color: enabled ? ka.ink : ka.inkFaint.withValues(alpha: 0.5),
                height: 1,
              ),
            ),
          ),
        ),
      ),
    );
    return ReaderCard(
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          step('A', 15, -1, l10n.rs2Smaller, value > 12),
          Container(width: 0.6, height: 26, color: ka.hairline),
          SizedBox(
            width: 92,
            child: Semantics(
              label: l10n.readerTextSize,
              value: l10n.rs2TextSizeValue(value),
              excludeSemantics: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$value',
                    style: ka
                        .ui(size: 17, weight: FontWeight.w700)
                        .copyWith(fontFeatures: _tabular),
                  ),
                  Text(
                    l10n.readerTextSize,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(size: 10.5, color: ka.inkFaint),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 0.6, height: 26, color: ka.hairline),
          step('A', 24, 1, l10n.rs2Larger, value < 40),
        ],
      ),
    );
  }
}

/// A font choice, previewed in itself.
class _FontTile extends StatelessWidget {
  const _FontTile({
    required this.font,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ReadingFont font;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return _SelectTile(
      selected: selected,
      label: label,
      onTap: onTap,
      height: 62,
      child: Text(
        'Aa',
        style: readingTextStyle(
          font,
          size: font == ReadingFont.openDyslexic ? 19 : 24,
          color: ka.ink,
          height: 1.15,
        ),
      ),
    );
  }
}

/// A theme, previewed as a little page in its own paper and ink.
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
    final pageDark = t.brightness == Brightness.dark;
    return KaPressable(
      onTap: () {
        Haptics.tick();
        onTap();
      },
      haptic: false,
      selected: selected,
      semanticLabel: label,
      pressedScale: 0.94,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? ka.accent : Colors.transparent,
                width: 2,
              ),
            ),
            child: Container(
              height: 56,
              decoration: BoxDecoration(
                color: t.readerCanvas,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: pageDark
                      ? Colors.white.withValues(alpha: 0.1)
                      : Colors.black.withValues(alpha: 0.1),
                  width: 0.6,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: ka.brightness == Brightness.dark ? 0.3 : 0.08,
                    ),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Text(
                    'Aa',
                    style: TextStyle(
                      fontFamily: kSerifFamily,
                      fontSize: 24,
                      color: t.readerInk,
                      height: 1,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final w in const [1.0, 0.85, 1.0, 0.6])
                          FractionallySizedBox(
                            widthFactor: w,
                            child: Container(
                              height: 2.5,
                              margin: const EdgeInsets.symmetric(vertical: 2),
                              decoration: BoxDecoration(
                                color: t.readerInk.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (selected) ...[
                Icon(context.icons.check, size: 13, color: ka.accent),
                const SizedBox(width: 3),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(
                    size: 12.5,
                    weight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? ka.ink : ka.inkMuted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
