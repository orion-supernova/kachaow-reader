import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/dates.dart';
import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/page_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../models/token.dart';
import '../../providers.dart';
import '../settings/previews/page_turn_previews.dart';
import '../settings/previews/preview_paint.dart';
import '../settings/previews/preview_widgets.dart';
import '../settings/settings_screen.dart';
import '../support/report_issue_screen.dart';
import 'annotations/notebook.dart';
import 'annotations/notes_export.dart' show chapterIndexFor;
import 'book_search.dart';
import 'line_guide_controls.dart';
import 'line_guide_menu.dart' show lineGuideDimmingOptions;
import 'normal_book_view.dart' show PageStatus;
import 'page_numbers.dart' show PageCount;
import 'paged/book_layout.dart';
import 'reader_context.dart';
import 'reader_icons.dart';
import 'reader_light.dart' show kWarmAmber;
import 'reader_sheet_kit.dart';
import 'typography_controls.dart';
import 'typography_presets.dart';

/// The reader's sheets: the menu, Contents / Bookmarks / Notes, Search, and
/// Themes & Settings. One vocabulary throughout: Ka sheets (a floating
/// panel on wide windows), soft filled cards instead of outlined boxes,
/// Hanken Grotesk for the interface, the book's own serif where the book
/// speaks (quotes, snippets, previews).

Widget _caps(BuildContext context, KaTheme ka, String text) => Text(
  context.upper(text),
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
    this.onLineGuideSettings,
    this.showLayout,
    this.onToggleFullscreen,
    this.fullscreen = false,
    this.onTogglePrivateSession,
    this.privateSession = false,
    this.onDiscussInClub,
    this.clubName,
  });

  final VoidCallback onContents;
  final VoidCallback onSearch;
  final VoidCallback onAppearance;
  final VoidCallback? onToggleLineGuide;
  final bool lineGuideOn;

  /// Opens the Line Guide's full settings (style, colour, lines, pace…).
  /// While the guide is on, the row shows the dimming levels inline with a
  /// "More settings" link to these; the switch only ever toggles.
  final VoidCallback? onLineGuideSettings;

  /// Offer the Pages / Scroll switch at the top. Defaults to Read mode,
  /// which is when the Line Guide toggle is offered too.
  final bool? showLayout;

  bool get _layout => showLayout ?? onToggleLineGuide != null;

  /// Full screen in or out (it is in the action bar too, room allowing).
  final VoidCallback? onToggleFullscreen;
  final bool fullscreen;

  /// Friend activity's private session (shown only while sharing is on).
  final VoidCallback? onTogglePrivateSession;
  final bool privateSession;

  /// "Discuss in (club)": shown when a book club you're in reads this book.
  final VoidCallback? onDiscussInClub;
  final String? clubName;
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
                    if (a.onToggleFullscreen != null) ...[
                      const ReaderCardDivider(indent: 66),
                      _MenuRow(
                        icon: a.fullscreen
                            ? sheet.readerGlyphs.exitFullscreen
                            : sheet.readerGlyphs.enterFullscreen,
                        title: a.fullscreen
                            ? l10n.rc2ExitFullscreen
                            : l10n.rc2EnterFullscreen,
                        subtitle: a.fullscreen
                            ? l10n.rx4MenuFullscreenExitDesc
                            : l10n.rx4MenuFullscreenDesc,
                        // The toolbar button's state, and like it never
                        // lit: the exit glyph and title say it all.
                        onTap: () => run(a.onToggleFullscreen!),
                      ),
                    ],
                    if (a.onTogglePrivateSession != null) ...[
                      const ReaderCardDivider(indent: 66),
                      _MenuRow(
                        icon: a.privateSession ? icons.lock : icons.lockOpen,
                        title: l10n.socialPrivateSession,
                        subtitle: a.privateSession
                            ? l10n.socialPrivateSessionOnDesc
                            : l10n.socialPrivateSessionOffDesc,
                        active: a.privateSession,
                        onTap: () => run(a.onTogglePrivateSession!),
                      ),
                    ],
                    if (a.onDiscussInClub != null) ...[
                      const ReaderCardDivider(indent: 66),
                      _MenuRow(
                        icon: icons.notes,
                        title: l10n.clubDiscussPage(a.clubName ?? ''),
                        subtitle: l10n.clubDiscussPageDesc,
                        onTap: () => run(a.onDiscussInClub!),
                      ),
                    ],
                    if (a.onToggleLineGuide != null) ...[
                      const ReaderCardDivider(indent: 66),
                      _LineGuideMenuSection(
                        onToggle: a.onToggleLineGuide!,
                        onMoreSettings: a.onLineGuideSettings == null
                            ? null
                            : () => run(a.onLineGuideSettings!),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              ReaderCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _MenuRow(
                      icon: icons.tune,
                      title: l10n.readerAllSettings,
                      compact: true,
                      chevron: true,
                      onTap: () => run(
                        () => Navigator.of(context).push(
                          KaPageRoute<void>(
                            builder: (_) => const SettingsScreen(),
                          ),
                        ),
                      ),
                    ),
                    const ReaderCardDivider(indent: 66),
                    _MenuRow(
                      key: const ValueKey('reader-menu-report'),
                      icon: icons.warning,
                      title: l10n.rptTitle,
                      compact: true,
                      chevron: true,
                      // After the menu has slid away, so the screenshot
                      // offered with the report shows the page.
                      onTap: () => run(
                        () => openReportIssue(
                          context,
                          settle: const Duration(milliseconds: 380),
                        ),
                      ),
                    ),
                  ],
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
    super.key,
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
        : (dark ? Colors.white.withValues(alpha: 0.08) : ka.surfaceRaised);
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
                child: Icon(icon, size: 20, color: active ? ka.accent : ka.ink),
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

/// The menu's Line Guide row, live: the switch turns the guide on or off
/// in place (and only that), and while it's on the row opens up to show
/// the dimming levels as a segmented control, plus a link to the full
/// Line Guide settings — so its options are right where you turned it on.
class _LineGuideMenuSection extends ConsumerWidget {
  const _LineGuideMenuSection({required this.onToggle, this.onMoreSettings});

  final VoidCallback onToggle;
  final VoidCallback? onMoreSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final on = ref.watch(settingsProvider.select((s) => s.lineGuideEnabled));
    final dimming = ref.watch(
      settingsProvider.select((s) => s.lineGuideDimming),
    );
    final reduce = MediaQuery.disableAnimationsOf(context);
    void toggle() {
      Haptics.tap();
      onToggle();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MenuRow(
          icon: context.icons.lineGuide,
          title: l10n.readerLineGuide,
          subtitle: l10n.rs2MenuLineGuideDesc,
          active: on,
          onTap: toggle,
          trailing: KaSwitch(value: on, onChanged: (_) => toggle()),
        ),
        AnimatedSize(
          duration: Duration(milliseconds: reduce ? 0 : 240),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !on
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: const ValueKey('line-guide-inline'),
                  // Lined up under the row's title, past its icon tile.
                  padding: const EdgeInsets.fromLTRB(66, 0, 14, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        l10n.lgmDimming,
                        style: ka.ui(
                          size: 12.5,
                          weight: FontWeight.w600,
                          color: ka.inkMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      KaSegmented<LineGuideDimming>(
                        value: dimming,
                        height: 34,
                        options: lineGuideDimmingOptions(l10n),
                        onChanged: (v) => ref
                            .read(settingsProvider.notifier)
                            .update((x) => x.copyWith(lineGuideDimming: v)),
                      ),
                      if (onMoreSettings != null)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: KaPressable(
                            onTap: onMoreSettings,
                            pressedScale: 0.97,
                            borderRadius: BorderRadius.circular(10),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 44),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: Text(
                                      l10n.lgmMoreSettings,
                                      style: ka.ui(
                                        size: 14,
                                        weight: FontWeight.w600,
                                        color: ka.accent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    context.icons.chevronRight,
                                    size: 14,
                                    color: ka.accent,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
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
  Listenable? pagesChanged,
  ContentsTab initialTab = ContentsTab.contents,
  Widget? Function(BookChapter chapter)? chapterAccessory,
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
      pagesChanged: pagesChanged,
      initialTab: initialTab,
      chapterAccessory: chapterAccessory,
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
    this.pagesChanged,
    this.chapterAccessory,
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

  /// Fires as the page numbers change (background pagination finishing,
  /// a re-flow), so the listed page numbers follow.
  final Listenable? pagesChanged;

  /// An optional control at the end of each chapter row (the recap button).
  final Widget? Function(BookChapter chapter)? chapterAccessory;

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

  void _onPagesChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  // Row heights grow with the system text size, so a chapter row (title
  // and "You are here") never spills out of its slot at large text.
  // 58 / 44 at the default size.
  double get _chapterExtent =>
      22 + MediaQuery.textScalerOf(context).scale(28) * 1.3;
  double get _subExtent =>
      26 + MediaQuery.textScalerOf(context).scale(14) * 1.3;

  /// True while the listed page numbers are estimates: the scrolling
  /// surface always estimates, the paged one until the whole book is set.
  /// They then read "~37", like the bottom bar's total.
  bool get _estimated {
    final l = widget.pagesChanged;
    if (l is ValueListenable<PageStatus?>) {
      final total = l.value?.total;
      return total != null && !total.exact;
    }
    return false;
  }

  /// A 0-based [page] as listed: "37", or "~37" while estimated.
  String _pageLabel(int page) => PageCount(page + 1, exact: !_estimated).label;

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
    widget.pagesChanged?.addListener(_onPagesChanged);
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
    widget.pagesChanged?.removeListener(_onPagesChanged);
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
                if (e.isChapter && widget.chapterAccessory != null)
                  ?widget.chapterAccessory!(widget.chapters[e.chapter]),
                if (page != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: Text(
                      _pageLabel(page),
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
          if (page != null)
            '${_estimated ? '~' : ''}${l10n.rs2PageShort(page + 1)}',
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
                  child: _caps(context, ka, status),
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
  bool focusLineGuide = false,
}) {
  return showReaderPanel<void>(
    context,
    panelWidth: 400,
    maxHeightFraction: 0.88,
    barrierColor: Colors.black.withValues(alpha: 0.08),
    builder: (_) => _AppearanceSheet(
      readMode: readMode,
      focusLineGuide: focusLineGuide && readMode,
    ),
  );
}

/// Themes & Settings: the reading layout first (Pages or Scroll, so the
/// infinite scroll is never hidden), how pages turn, then the light, the
/// page's look (theme, size, font) and, behind Customize, the finer
/// spacing. The Line Guide closes the sheet.
class _AppearanceSheet extends ConsumerStatefulWidget {
  const _AppearanceSheet({required this.readMode, this.focusLineGuide = false});

  final bool readMode;

  /// Open scrolled to the Line Guide's card (it is the sheet's last), as
  /// "More settings" under the menu's Line Guide row does.
  final bool focusLineGuide;

  @override
  ConsumerState<_AppearanceSheet> createState() => _AppearanceSheetState();
}

class _AppearanceSheetState extends ConsumerState<_AppearanceSheet> {
  bool _customize = false;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    if (widget.focusLineGuide) {
      // Twice: the first frame lays out the sheet, the second has the
      // guide's controls (and so the full extent) in place.
      void reveal() {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }

      SchedulerBinding.instance.addPostFrameCallback((_) {
        reveal();
        SchedulerBinding.instance.addPostFrameCallback((_) => reveal());
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final readMode = widget.readMode;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final grow = Duration(milliseconds: reduce ? 0 : 240);
    void set(AppSettings Function(AppSettings) f) =>
        ref.read(settingsProvider.notifier).update(f);
    void update(AppSettings Function(AppSettings) f, {bool burst = false}) =>
        set(f);

    // Re-themes live as a page theme is picked, so the sheet always sits
    // on the paper it's choosing.
    return PageThemeScope(
      identity: s.themeId,
      id: s.pageTheme,
      child: Builder(
        builder: (context) => _body(context, s, set, update, readMode, grow),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    AppSettings s,
    void Function(AppSettings Function(AppSettings)) set,
    TypographyUpdate update,
    bool readMode,
    Duration grow,
  ) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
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
            // Slivers, so the live sample can pin under the header while
            // the Customize sliders below it scroll.
            child: CustomScrollView(
              controller: _scroll,
              shrinkWrap: true,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  sliver: SliverList.list(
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
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _TurnStylePicker(
                                        value: s.pageTurnStyle,
                                        settings: s,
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
                                        onChanged: (v) => set(
                                          (x) => x.copyWith(pageSpread: v),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(top: 12),
                                  child: _ScrollPreviewRow(settings: s),
                                ),
                        ),
                        const SizedBox(height: 18),
                      ],
                      // Light: brightness and warmth, over every reading mode.
                      ReaderLightControls(
                        settings: s,
                        onChanged: set,
                        compact: true,
                      ),
                      const SizedBox(height: 18),
                      ReaderSectionLabel(l10n.ty3Page),
                      PageThemePicker(
                        settings: s,
                        onChanged: (v) => set((x) => x.copyWith(pageTheme: v)),
                      ),
                      const SizedBox(height: 18),
                      ReaderSectionLabel(l10n.rs2Text),
                      _TextSizeStepper(
                        size: s.bookFontSize,
                        onStep: (d) => set(
                          (x) => x.copyWith(
                            bookFontSize: (x.bookFontSize + d).clamp(
                              kMinBookFontSize,
                              kMaxBookFontSize,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ReadingFontPicker(
                        value: s.readingFont,
                        onChanged: (f) =>
                            set((x) => x.copyWith(readingFont: f)),
                      ),
                      const SizedBox(height: 18),
                      ReaderSectionLabel(l10n.ty3Presets),
                      TypographyPresetRow(settings: s, onApply: set),
                      const SizedBox(height: 14),
                      _CustomizeCardPart(
                        top: true,
                        open: _customize,
                        child: _Disclosure(
                          icon: context.icons.tune,
                          title: l10n.rs2Customize,
                          subtitle: l10n.ty3CustomizeDesc,
                          open: _customize,
                          onTap: () => setState(() => _customize = !_customize),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_customize)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverPersistentHeader(
                      pinned: true,
                      delegate: _SampleHeader(settings: s, ka: ka),
                    ),
                  ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  sliver: SliverList.list(
                    children: [
                      if (_customize)
                        _CustomizeCardPart(
                          top: false,
                          open: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...typographySheetRows(context, s, update),
                              const ReaderCardDivider(),
                              TypographyResetButton(
                                settings: s,
                                onReset: () => set(resetTypography),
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
                                description: l10n.lg3Desc,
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
                                          LineGuideControls(
                                            settings: s,
                                            onChanged: (f, {burst = false}) =>
                                                set(f),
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
          ),
        ],
      ),
    );
  }
}

/// The Customize card, in two parts around the pinned live sample: the
/// disclosure row on top and the controls below. Closed, the top part is
/// the whole card.
class _CustomizeCardPart extends StatelessWidget {
  const _CustomizeCardPart({
    required this.top,
    required this.open,
    required this.child,
  });

  final bool top;
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    const r = Radius.circular(KaTheme.radiusCard);
    return Container(
      padding: EdgeInsets.fromLTRB(14, 0, 14, top ? 0 : 4),
      decoration: BoxDecoration(
        color: _customizeCardColor(ka),
        borderRadius: BorderRadius.vertical(
          top: top ? r : Radius.zero,
          bottom: top && open ? Radius.zero : r,
        ),
      ),
      child: child,
    );
  }
}

/// The card fill made opaque, so text scrolling under the pinned sample
/// never shows through around it.
Color _customizeCardColor(KaTheme ka) =>
    Color.alphaBlend(readerCardColor(ka), ka.surfaceRaised);

/// The live sample, pinned under the sheet header while the Customize
/// controls scroll beneath it — every slider move shows on the sample.
class _SampleHeader extends SliverPersistentHeaderDelegate {
  _SampleHeader({required this.settings, required this.ka});

  final AppSettings settings;
  final KaTheme ka;

  static const double _sample = 156;
  static const double _pad = 10;

  @override
  double get minExtent => _sample + _pad * 2;

  @override
  double get maxExtent => _sample + _pad * 2;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return ColoredBox(
      color: _customizeCardColor(ka),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, _pad, 14, _pad),
        child: TypographySample(settings: settings, height: _sample),
      ),
    );
  }

  @override
  bool shouldRebuild(_SampleHeader old) =>
      old.settings != settings || old.ka != ka;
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
                      Text(
                        title,
                        style: ka.ui(size: 15, weight: FontWeight.w500),
                      ),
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

/// Curl / Slide / Fade as three tiles, each a small page turning the way it
/// turns in the book, in the reader's own paper and font — big enough to
/// carry real words, not a grey texture. Only the chosen turn moves; the
/// others hold the turn caught halfway.
class _TurnStylePicker extends StatelessWidget {
  const _TurnStylePicker({
    required this.value,
    required this.settings,
    required this.onChanged,
  });

  final PageTurnStyle value;
  final AppSettings settings;
  final ValueChanged<PageTurnStyle> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final styles = [
      (PageTurnStyle.curl, l10n.readerPageTurnCurl),
      (PageTurnStyle.slide, l10n.readerPageTurnSlide),
      (PageTurnStyle.fade, l10n.readerPageTurnFade),
    ];
    return PreviewChoiceGrid(
      columns: 3,
      semanticLabel: l10n.rs2TurnStyle,
      children: [
        for (final (style, label) in styles)
          PreviewChoiceTile(
            compact: true,
            selected: value == style,
            label: label,
            fill: readerCardColor(ka),
            previewHeight: 112,
            preview: PageTurnPreview(
              style: style,
              settings: settings,
              pagePadding: 6,
              playing: value == style,
            ),
            onTap: () {
              if (value != style) onChanged(style);
            },
          ),
      ],
    );
  }
}

/// Scroll's counterpart to the turn tiles: a column gliding up beside the
/// one-line hint.
class _ScrollPreviewRow extends StatelessWidget {
  const _ScrollPreviewRow({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: readerCardColor(ka),
        borderRadius: BorderRadius.circular(KaTheme.radiusCard + 2),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(KaTheme.radiusCard - 4),
            child: SizedBox(
              width: 104,
              height: 112,
              child: ColoredBox(
                color: previewStageColor(ka),
                child: PageTurnPreview(
                  style: PageTurnStyle.scroll,
                  settings: settings,
                  pagePadding: 6,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l10n.rs2ScrollHint,
              style: ka.ui(size: 13, color: ka.inkMuted).copyWith(height: 1.35),
            ),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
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
            divisions: (kMaxReaderDim * 20).round(),
            semanticLabel: l10n.rdBrightness,
            semanticValue: pct,
            semanticFormat: (v) => '${(v * 100).round()}%',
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
            semanticFormat: (v) => '${(v * 100).round()}%',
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
    Widget step(
      String glyph,
      double glyphSize,
      double d,
      String label,
      bool enabled,
    ) => Expanded(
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
          step('A', 24, 1, l10n.rs2Larger, value < kMaxBookFontSize),
        ],
      ),
    );
  }
}
