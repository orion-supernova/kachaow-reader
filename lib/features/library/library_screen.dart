import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../classics/starter_books_sheet.dart';
import '../social/social_config.dart';
import '../social/social_glyphs.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/nav/home_tab.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_page.dart' show KaLargeTitle;
import '../../core/window/live_resize.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../pro/pro_badge.dart';
import '../settings/settings_screen.dart';
import '../web_import/web_import_flow.dart';
import '../stats/streak_badge.dart';
import 'book_card.dart';
import 'book_detail_screen.dart';
import 'collection_chips.dart';
import 'continue_reading_card.dart';
import 'cover_art.dart';
import 'cover_generator.dart';
import 'import_flow.dart';
import 'library_menu.dart';
import 'library_home.dart';

/// Ways to order the library grid.
enum LibrarySort { lastAdded, lastRead, titleAZ, byType, byProgress }

extension on LibrarySort {
  String label(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return switch (this) {
      LibrarySort.lastAdded => l10n.lastAdded,
      LibrarySort.lastRead => l10n.lastRead,
      LibrarySort.titleAZ => l10n.titleAZ,
      LibrarySort.byType => l10n.byType,
      LibrarySort.byProgress => l10n.byProgress,
    };
  }
}

/// SharedPreferences key for the library sort order.
const kLibrarySortPrefKey = 'library.sort';

/// The library's sort order, persisted across launches.
class LibrarySortNotifier extends Notifier<LibrarySort> {
  @override
  LibrarySort build() {
    final stored = ref.read(sharedPrefsProvider).getString(kLibrarySortPrefKey);
    return LibrarySort.values.asNameMap()[stored] ?? LibrarySort.lastRead;
  }

  void set(LibrarySort value) {
    state = value;
    ref.read(sharedPrefsProvider).setString(kLibrarySortPrefKey, value.name);
  }
}

final librarySortProvider = NotifierProvider<LibrarySortNotifier, LibrarySort>(
  LibrarySortNotifier.new,
);

double _bookProgress(Book b) =>
    b.tokenCount < 2 ? 0 : b.currentToken / (b.tokenCount - 1);

/// The book to offer under "Continue reading": the most recently opened one
/// that isn't finished. Null until something has been opened.
Book? continueReadingBook(List<Book> books) {
  Book? best;
  for (final b in books) {
    final opened = b.lastOpenedAt;
    if (opened == null || _bookProgress(b) >= 0.999) continue;
    if (best == null || opened.isAfter(best.lastOpenedAt!)) best = b;
  }
  return best;
}

List<Book> _sortBooks(List<Book> books, LibrarySort sort) {
  final list = [...books];
  switch (sort) {
    case LibrarySort.lastAdded:
      list.sort((a, b) => b.importedAt.compareTo(a.importedAt));
    case LibrarySort.lastRead:
      list.sort((a, b) {
        final ax = a.lastOpenedAt, bx = b.lastOpenedAt;
        // Never-opened books fall to the bottom, then by most recent import.
        if (ax == null && bx == null) {
          return b.importedAt.compareTo(a.importedAt);
        }
        if (ax == null) return 1;
        if (bx == null) return -1;
        return bx.compareTo(ax);
      });
    case LibrarySort.titleAZ:
      list.sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );
    case LibrarySort.byType:
      list.sort((a, b) {
        final t = a.format.toLowerCase().compareTo(b.format.toLowerCase());
        return t != 0
            ? t
            : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    case LibrarySort.byProgress:
      list.sort((a, b) => _bookProgress(b).compareTo(_bookProgress(a)));
  }
  return list;
}

/// The add menu, hanging from the button in [context]: a book file
/// (picker → progress → preview → commit), a web article from a link, or
/// the Free classics catalog.
Future<void> _startImport(BuildContext context, WidgetRef ref) async {
  Haptics.tap();
  final l10n = AppLocalizations.of(context)!;
  final choice = await showLibraryMenu<_AddSource>(
    context,
    items: [
      LibraryMenuItem(
        value: _AddSource.file,
        label: l10n.webImportChooseFile,
        icon: context.icons.book,
      ),
      LibraryMenuItem(
        value: _AddSource.link,
        label: l10n.webImportAddLink,
        icon: context.icons.globe,
      ),
      LibraryMenuItem(
        value: _AddSource.classics,
        label: l10n.clsTitle,
        icon: context.icons.download,
      ),
    ],
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case _AddSource.file:
      await runImportFlow(context, ref);
    case _AddSource.link:
      await promptAndImportWebLink(context, ref);
    case _AddSource.classics:
      await openFreeClassics(context);
  }
}

enum _AddSource { file, link, classics }

/// The library tab: a large-title header with round actions, the
/// collection pills, an optional "Continue reading" hero, and the book
/// grid. On scroll a compact glass bar with the small title fades in.
/// Desktop (>= [kDesktopBreakpoint]) is the content area beside
/// [LibrarySidebar] — which the home shell owns, so it stays put across
/// tabs.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String _query = '';

  /// How far the page has scrolled under the compact bar (clamped: the
  /// bar is settled by [_CompactBar.settled]).
  final _compact = ValueNotifier<double>(0);

  /// How far the page has scrolled (the background's light drifts with it).
  final _offset = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final t = _scroll.offset.clamp(0.0, _CompactBar.settled);
      if (t != _compact.value) _compact.value = t;
      _offset.value = _scroll.offset;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    _compact.dispose();
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final books = ref.watch(booksProvider);
    final sort = ref.watch(librarySortProvider);
    final collections = ref.watch(collectionsProvider).value;
    var selectedCollection = ref.watch(selectedCollectionProvider);
    // A persisted filter can outlive its collection (deleted on another
    // screen, or a restored backup): fall back to all books and forget it.
    if (selectedCollection != null &&
        collections != null &&
        !collections.any((c) => c.id == selectedCollection)) {
      selectedCollection = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(selectedCollectionProvider.notifier).select(null);
      });
    }
    final collectionIds = selectedCollection == null
        ? null
        : ref.watch(collectionBookIdsProvider(selectedCollection)).value;
    final isDesktop = isDesktopLayout(context);
    final inShell = HomeShellScope.of(context);
    final width = MediaQuery.sizeOf(context).width;
    // The editorial grid: a wider inner margin than outer, as in a book.
    final gutter = isDesktop ? 36.0 : KaGrid.inner(width);
    final outer = isDesktop ? 36.0 : KaGrid.outer(width);
    final topInset = MediaQuery.paddingOf(context).top;

    final body = books.when<List<Widget>>(
      data: (list) {
        if (list.isEmpty) {
          return [
            // Fills what is left of the screen without asking the page
            // for its intrinsic height (the drop cap measures itself as it
            // lays out, which intrinsics can't do).
            SliverLayoutBuilder(
              builder: (context, c) => SliverToBoxAdapter(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: c.remainingPaintExtent,
                  ),
                  child: const Center(child: _EmptyLibrary()),
                ),
              ),
            ),
          ];
        }
        var visible = list;
        if (selectedCollection != null) {
          final ids = collectionIds ?? const <String>{};
          visible = list.where((b) => ids.contains(b.id)).toList();
        }
        final searching = _query.trim().isNotEmpty;
        if (searching) {
          visible = visible.where((b) => bookMatches(b, _query)).toList();
        }
        // The hero and the shelves belong to the whole library, not a
        // filtered shelf or a search.
        final home = selectedCollection == null && !searching;
        final resume = home ? continueReadingBook(list) : null;
        final inProgress = home && list.length >= 4
            ? inProgressShelf(list, except: resume)
            : const <Book>[];
        final recent = home && list.length >= 6
            ? recentlyAddedShelf(list)
            : const <Book>[];
        final shelfName = searching
            ? l10n.uxSearchResults
            : selectedCollection == null
            ? l10n.allBooks
            : collections
                      ?.where((c) => c.id == selectedCollection)
                      .firstOrNull
                      ?.name ??
                  l10n.allBooks;
        void openDetail(Book book) => Navigator.of(
          context,
          rootNavigator: true,
        ).push(KaPageRoute(builder: (_) => BookDetailScreen(bookId: book.id)));
        return [
          if (resume != null)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, KaSpace.xxl, outer, 6),
              sliver: SliverToBoxAdapter(
                child: KaEntrance(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: ContinueReadingCard(book: resume),
                    ),
                  ),
                ),
              ),
            ),
          if (inProgress.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.only(top: KaGrid.section + 8),
              sliver: SliverToBoxAdapter(
                child: KaEntrance(
                  index: 2,
                  child: BookShelf(
                    title: l10n.uxShelfInProgress,
                    books: inProgress,
                    gutter: gutter,
                    showProgress: true,
                    onOpen: (b) => openShelfBook(context, b),
                  ),
                ),
              ),
            ),
          if (recent.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.only(top: KaGrid.section),
              sliver: SliverToBoxAdapter(
                child: KaEntrance(
                  index: 4,
                  child: BookShelf(
                    title: l10n.uxShelfRecentlyAdded,
                    books: recent,
                    gutter: gutter,
                    onOpen: openDetail,
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              gutter,
              searching
                  ? KaSpace.xxl
                  : (resume != null || recent.isNotEmpty ? KaGrid.section : 22),
              outer,
              KaSpace.xl,
            ),
            sliver: SliverToBoxAdapter(
              child: _ShelfHeader(name: shelfName, count: visible.length),
            ),
          ),
          if (visible.isEmpty && searching)
            SliverToBoxAdapter(child: LibraryNoResults(query: _query))
          else if (visible.isEmpty)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyCollection(),
            )
          else if (searching)
            // Results are set as an index: book, title, a dotted leader,
            // how far you are.
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, outer, 0),
              sliver: SliverList.separated(
                itemCount: visible.length,
                separatorBuilder: (_, _) => const KaRule.hairline(),
                itemBuilder: (context, i) =>
                    _IndexEntry(book: visible[i], onOpen: openDetail),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, outer, 0),
              sliver: _BookGrid(
                books: _sortBooks(visible, sort),
                isDesktop: isDesktop,
              ),
            ),
        ];
      },
      error: (e, _) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: Text(l10n.libraryFailedToLoad('$e'))),
        ),
      ],
      // A quiet sketch of the page while the shelf is read: the hero and
      // a row of covers, shimmering (still under reduce motion).
      loading: () => [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 6, gutter, 0),
          sliver: const SliverToBoxAdapter(child: LibrarySkeleton()),
        ),
      ],
    );

    final scrollView = CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverToBoxAdapter(
          child: _LargeTitleHeader(
            topInset: topInset,
            gutter: gutter,
            desktop: isDesktop,
            showSettings: !inShell,
          ),
        ),
        if (books.value?.isNotEmpty ?? false)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(gutter, 0, outer, KaSpace.s),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: LibrarySearchField(
                    controller: _search,
                    onChanged: (q) => setState(() => _query = q),
                  ),
                ),
              ),
            ),
          ),
        if (!isDesktop)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: CollectionChips(padding: 22),
            ),
          ),
        ...body,
        SliverToBoxAdapter(
          child: SizedBox(height: 40 + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );

    final shelf = books.value;
    final ambienceBook = shelf == null || shelf.isEmpty
        ? null
        : (continueReadingBook(shelf) ?? shelf.first);
    final content = Stack(
      children: [
        // The page and its light, the style's, lit by the book you are
        // reading (see [LibraryAmbience]).
        Positioned.fill(
          child: LibraryAmbience(
            book: selectedCollection == null ? ambienceBook : null,
            scroll: _offset,
          ),
        ),
        Positioned.fill(child: scrollView),
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: _CompactBar(
            progress: _compact,
            topInset: topInset,
            title: l10n.lib2LibraryTitle,
          ),
        ),
      ],
    );

    if (isDesktop) {
      return Scaffold(
        backgroundColor: ka.canvas,
        body: inShell
            ? content
            : Row(
                children: [
                  const LibrarySidebar(),
                  Expanded(child: content),
                ],
              ),
      );
    }
    return Scaffold(backgroundColor: ka.canvas, body: content);
  }
}

/// The big editorial title, flush with the page gutter, and the round
/// actions on the right: streak, sort, add (and settings outside the shell).
class _LargeTitleHeader extends ConsumerWidget {
  const _LargeTitleHeader({
    required this.topInset,
    required this.gutter,
    required this.desktop,
    required this.showSettings,
  });

  final double topInset;
  final double gutter;
  final bool desktop;

  /// Outside the home shell there's no Settings tab, so the header carries
  /// a shortcut instead.
  final bool showSettings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scaler = MediaQuery.textScalerOf(context);
    // Large text: the title gets its own line below the actions (and may
    // wrap) instead of being cut to "Libr…" beside them.
    final roomy = scaler.scale(10) <= 13;
    // The same signed title as every other top-level page (Stats,
    // Settings): Fraunces and the accent pivot dot. It wraps rather than
    // being cut short with large text.
    final title = MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: scaler.clamp(maxScaleFactor: 1.6)),
      child: KaLargeTitle(title: l10n.lib2LibraryTitle),
    );
    final actions = <Widget>[
      if (!desktop) const StreakBadge(),
      const _SortButton(),
      Builder(
        builder: (anchor) => KaIconButton(
          icon: context.icons.add,
          tooltip: l10n.lib2AddBook,
          onPressed: () => _startImport(anchor, ref),
        ),
      ),
      if (showSettings)
        KaIconButton(
          icon: context.icons.tune,
          tooltip: l10n.settings,
          onPressed: () {
            Haptics.tap();
            Navigator.of(
              context,
            ).push(KaPageRoute(builder: (_) => const SettingsScreen()));
          },
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        topInset + (desktop ? 30 : 14),
        gutter - 6,
        desktop ? 10 : 8,
      ),
      child: roomy
          ? Row(
              children: [
                Expanded(child: title),
                ...actions,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
                const SizedBox(height: 4),
                Padding(padding: const EdgeInsets.only(right: 6), child: title),
              ],
            ),
    );
  }
}

/// The compact bar: a band of the page itself (paper or ink with its
/// grain), ruled off at the foot, with the small title. The paper turns
/// solid within the first few points of scroll, so the search line,
/// collections and books always pass *under* it and never show through;
/// the small title fades in once the large one has gone.
class _CompactBar extends StatelessWidget {
  const _CompactBar({
    required this.progress,
    required this.topInset,
    required this.title,
  });

  /// The scroll offset, clamped to [settled].
  final ValueListenable<double> progress;
  final double topInset;
  final String title;

  /// Past this offset the bar is fully drawn.
  static const double settled = 56;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: progress,
      builder: (context, offset, _) {
        if (offset <= 0) return const SizedBox.shrink();
        // Only the large title's own top is under the band while the
        // paper firms up; everything below it arrives under solid paper.
        final paper = (offset / KaSpace.s).clamp(0.0, 1.0);
        final label = ((offset - 32) / 24).clamp(0.0, 1.0);
        return IgnorePointer(
          ignoring: label < 1,
          child: Opacity(
            opacity: paper,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KaPaper(
                  vignette: false,
                  child: KaBand(
                    color: Colors.transparent,
                    child: Container(
                      height: topInset + 48,
                      padding: EdgeInsets.only(top: topInset),
                      alignment: Alignment.center,
                      child: Opacity(
                        opacity: label,
                        child: Text(
                          title,
                          style: ka.display(size: 18, weight: FontWeight.w500),
                        ),
                      ),
                    ),
                  ),
                ),
                // Under the rule the page melts in over a few points, so
                // a line of type passing beneath fades out rather than
                // being sliced by the rule.
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [ka.canvas, ka.canvas.withValues(alpha: 0)],
                    ),
                  ),
                  child: const SizedBox(height: KaSpace.xl),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// "All books · 6" above the grid.
class _ShelfHeader extends StatelessWidget {
  const _ShelfHeader({required this.name, required this.count});

  final String name;
  final int count;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaSectionHeader(title: name, detail: l10n.lib2BookCount(count));
  }
}

/// Opens a popover to reorder the library, with a check on the active sort.
class _SortButton extends ConsumerWidget {
  const _SortButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return KaIconButton(
      icon: context.icons.sort,
      tooltip: l10n.sortLibrary,
      onPressed: () async {
        final current = ref.read(librarySortProvider);
        final selected = await showLibraryMenu<LibrarySort>(
          context,
          width: 220,
          items: [
            for (final s in LibrarySort.values)
              LibraryMenuItem(
                value: s,
                label: s.label(context),
                selected: s == current,
              ),
          ],
        );
        if (selected != null) {
          ref.read(librarySortProvider.notifier).set(selected);
        }
      },
    );
  }
}

/// Desktop sidebar: brand, the top-level destinations (Library, Stats,
/// Settings), the collection list, the streak and a quiet import control.
/// A translucent column of compact rows; the selected row sits on a soft
/// rounded fill. Owned by the home shell so it stays in place whichever tab
/// is showing.
class LibrarySidebar extends ConsumerWidget {
  const LibrarySidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final inShell = HomeShellScope.of(context);
    final tab = inShell ? ref.watch(homeTabProvider) : HomeTab.library;

    void go(HomeTab target) {
      Haptics.tap();
      if (inShell) {
        ref.read(homeTabProvider.notifier).select(target);
      } else if (target == HomeTab.settings) {
        Navigator.of(
          context,
        ).push(KaPageRoute(builder: (_) => const SettingsScreen()));
      }
    }

    Widget nav(
      HomeTab target,
      IconData icon,
      IconData activeIcon,
      String label,
    ) => _SidebarRow(
      label: label,
      leadingIcon: tab == target ? activeIcon : icon,
      selected: tab == target,
      onTap: () => go(target),
    );

    return SizedBox(
      width: 248,
      // A column of the page in the raised paper, ruled off from the
      // content beside it.
      child: KaPaper(
        color: ka.surface,
        vignette: false,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(right: BorderSide(color: ka.hairline, width: 0.6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  22,
                  MediaQuery.paddingOf(context).top + 30,
                  16,
                  22,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: ka.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text('Ka-Chaow', style: ka.display(size: 19)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  children: [
                    nav(
                      HomeTab.library,
                      context.icons.navLibrary,
                      context.icons.navLibraryActive,
                      l10n.uiNavLibrary,
                    ),
                    if (inShell)
                      nav(
                        HomeTab.stats,
                        context.icons.navStats,
                        context.icons.navStatsActive,
                        l10n.uiNavStats,
                      ),
                    if (inShell && SocialConfig.supported)
                      nav(
                        HomeTab.friends,
                        context.navFriends,
                        context.navFriendsActive,
                        l10n.socialFriends,
                      ),
                    nav(
                      HomeTab.settings,
                      context.icons.navSettings,
                      context.icons.navSettingsActive,
                      l10n.uiNavSettings,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: _SidebarCollections(active: tab == HomeTab.library),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: const StreakBadge(expanded: true),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                child: Builder(
                  builder: (anchor) => KaButton(
                    label: l10n.importBook,
                    icon: context.icons.add,
                    style: KaButtonStyle.tonal,
                    expand: true,
                    onPressed: () => _startImport(anchor, ref),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Desktop sidebar section: All books, each collection, and a quiet
/// "New collection" row at the end.
class _SidebarCollections extends ConsumerWidget {
  const _SidebarCollections({required this.active});

  /// False while another tab is showing: rows still work (and jump back to
  /// the library) but don't claim a selection the content doesn't reflect.
  final bool active;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final collections = ref.watch(collectionsProvider).value ?? const [];
    final selected = ref.watch(selectedCollectionProvider);
    final inShell = HomeShellScope.of(context);

    void select(String? id) {
      Haptics.tap();
      ref.read(selectedCollectionProvider.notifier).select(id);
      if (inShell) ref.read(homeTabProvider.notifier).select(HomeTab.library);
    }

    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          child: Text(
            l10n.collections,
            style: ka
                .ui(size: 11, weight: FontWeight.w600, color: ka.inkFaint)
                .copyWith(letterSpacing: 0.8),
          ),
        ),
        _SidebarRow(
          label: l10n.allBooks,
          leadingIcon: context.icons.book,
          selected: active && selected == null,
          onTap: () => select(null),
        ),
        for (final c in collections)
          _SidebarRow(
            label: c.name,
            dot: collectionColor(c.colorSeed, ka),
            selected: active && selected == c.id,
            onTap: () => select(active && selected == c.id ? null : c.id),
            onManage: (anchor) => showCollectionMenu(anchor, ref, c),
            manageLabel: l10n.uiManageCollection(c.name),
          ),
        _SidebarRow(
          label: l10n.newCollection,
          leadingIcon: context.icons.add,
          muted: true,
          selected: false,
          trailing: collectionNeedsPro(collections.length)
              ? const ProBadge()
              : null,
          onTap: () => createCollectionFlow(context, ref),
        ),
      ],
    );
  }
}

/// A compact sidebar entry. Collection rows also carry a "⋯" manage
/// button — shown on hover, focus or selection so the list stays calm —
/// plus right-click and long-press as shortcuts to the same menu.
class _SidebarRow extends StatefulWidget {
  const _SidebarRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.onManage,
    this.manageLabel,
    this.dot,
    this.leadingIcon,
    this.muted = false,
    this.trailing,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// After the label (the Pro badge on "New collection").
  final Widget? trailing;

  /// Opens the rename/delete menu, anchored at the given context.
  final void Function(BuildContext anchor)? onManage;
  final String? manageLabel;
  final Color? dot;
  final IconData? leadingIcon;
  final bool muted;

  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final selected = widget.selected;
    final dot = widget.dot;
    final leadingIcon = widget.leadingIcon;
    final onManage = widget.onManage;
    final showManage = onManage != null && (_hovered || selected);
    final fill = selected
        ? ka.ink.withValues(alpha: dark ? 0.11 : 0.075)
        : _hovered
        ? ka.ink.withValues(alpha: dark ? 0.05 : 0.035)
        : Colors.transparent;
    final labelColor = widget.muted ? ka.inkMuted : ka.ink;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onSecondaryTap: onManage == null ? null : () => onManage(context),
        child: KaPressable(
          onTap: widget.onTap,
          onLongPress: onManage == null ? null : () => onManage(context),
          selected: selected,
          pressedScale: 1,
          pressedOpacity: 0.6,
          hoverColor: Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          child: AnimatedContainer(
            duration: KaMotion.duration(context, KaMotion.quick),
            margin: const EdgeInsets.symmetric(vertical: 1),
            constraints: const BoxConstraints(minHeight: 34),
            padding: EdgeInsets.fromLTRB(10, 0, onManage != null ? 0 : 10, 0),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: Center(
                    child: leadingIcon != null
                        ? Icon(
                            leadingIcon,
                            size: 17,
                            color: selected
                                ? ka.accent
                                : widget.muted
                                ? ka.inkFaint
                                : ka.inkMuted,
                          )
                        : Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: dot ?? ka.inkMuted,
                              shape: BoxShape.circle,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka.ui(
                      size: 14,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: labelColor,
                    ),
                  ),
                ),
                if (widget.trailing != null) ...[
                  const SizedBox(width: 6),
                  widget.trailing!,
                ],
                if (onManage != null)
                  // Kept in the layout (just invisible) so rows don't shift
                  // as the pointer moves down the list.
                  Opacity(
                    opacity: showManage ? 1 : 0,
                    child: Builder(
                      builder: (anchor) => KaPressable(
                        onTap: () => onManage(anchor),
                        tooltip: widget.manageLabel,
                        semanticLabel: widget.manageLabel,
                        pressedScale: 0.85,
                        hoverColor: Colors.transparent,
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Icon(
                            context.icons.more,
                            size: 16,
                            color: ka.inkMuted,
                          ),
                        ),
                      ),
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

/// A search result, set as an index entry: a small book, its title, a
/// dotted leader to how far you are, the author as a note beneath.
class _IndexEntry extends StatelessWidget {
  const _IndexEntry({required this.book, required this.onOpen});

  final Book book;
  final void Function(Book book) onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = _bookProgress(book);
    final folio = p >= 0.999
        ? l10n.lib2Finished
        : p > 0.001
        ? l10n.lib2Percent((p * 100).round())
        : l10n.lib2New;
    return KaIndexRow(
      title: book.title,
      subtitle: book.author.isEmpty ? null : book.author,
      folio: folio,
      semanticLabel: l10n.lib2CardSemantics(book.title, folio),
      leading: SizedBox(
        width: 34,
        height: 51,
        child: BookCoverHero(book: book, radius: 3),
      ),
      onTap: () {
        Haptics.tap();
        onOpen(book);
      },
    );
  }
}

/// Empty-library state: three generated books standing on a shelf, a
/// warm title, the invitation opened with a drop cap, one clear "Add your
/// first book" action, a quiet way to a free classic, and the formats the
/// app opens set as a line of small capitals.
class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary();

  static const _formats = [
    'EPUB',
    'PDF',
    'MOBI',
    'AZW3',
    'DOCX',
    'ODT',
    'FB2',
    'RTF',
    'HTML',
    'MD',
    'TXT',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KaSpace.xxl + 4,
          KaSpace.s,
          KaSpace.xxl + 4,
          KaSpace.xxl,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CoverFan(
                titles: [
                  l10n.lib2EmptyCover1,
                  l10n.lib2EmptyCover2,
                  l10n.lib2EmptyCover3,
                ],
              ),
              const SizedBox(height: KaSpace.xxxl),
              Semantics(
                header: true,
                child: Text(
                  l10n.lib2EmptyTitle,
                  style: ka.display(size: 32, weight: FontWeight.w500),
                ),
              ),
              const SizedBox(height: KaSpace.l),
              KaDropCap(
                text: l10n.lib2EmptyBody,
                style: ka.serif(size: 17, color: ka.ink),
              ),
              const SizedBox(height: KaSpace.xxl + 2),
              Builder(
                builder: (anchor) => KaButton(
                  label: l10n.lib2AddFirstBook,
                  large: true,
                  expand: true,
                  onPressed: () => _startImport(anchor, ref),
                ),
              ),
              const SizedBox(height: KaSpace.s),
              Center(
                child: KaButton(
                  label: l10n.clsEmptyTry,
                  style: KaButtonStyle.plain,
                  onPressed: () => showStarterBooksSheet(context),
                ),
              ),
              const SizedBox(height: KaSpace.xxl),
              const KaRule.hairline(),
              const SizedBox(height: KaSpace.m),
              Text(
                l10n.lib2WorksWith,
                style: ka.marginNote.copyWith(color: ka.inkFaint),
              ),
              const SizedBox(height: KaSpace.xs),
              Text(
                _formats.join('  ·  '),
                style: ka.label(size: 12.5, color: ka.inkMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Three generated books standing on a shelf, the middle one turned a
/// little toward you.
class _CoverFan extends StatelessWidget {
  const _CoverFan({required this.titles});

  final List<String> titles;

  @override
  Widget build(BuildContext context) {
    Widget book(String title, double w, {double tilt = 0}) => SizedBox(
      width: w,
      height: w * 1.5,
      child: BookCoverFrame(
        tilt: tilt,
        child: GeneratedCover(title: title, author: 'Ka-Chaow'),
      ),
    );
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                book(titles[0], 84),
                const SizedBox(width: KaSpace.m),
                book(titles[1], 104, tilt: 0.18),
                const SizedBox(width: KaSpace.m),
                // The third leans on its neighbour.
                Transform.rotate(
                  angle: 0.09,
                  alignment: Alignment.bottomLeft,
                  child: book(titles[2], 80),
                ),
              ],
            ),
          ),
          const KaShelfPlank(),
        ],
      ),
    );
  }
}

/// Shown when a selected collection has no books yet.
class _EmptyCollection extends StatelessWidget {
  const _EmptyCollection();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: KaEmptyState(
        compact: true,
        icon: context.icons.book,
        title: l10n.lib2EmptyCollectionTitle,
        message: l10n.emptyCollectionSubtitle,
      ),
    );
  }
}

/// The book grid as a sliver. Column count comes from the width so covers
/// stay between a comfortable minimum and a clamped maximum (they never
/// balloon on a wide window); every tile's height is the 2:3 cover plus the
/// fixed caption, so rows line up exactly.
class _BookGrid extends ConsumerStatefulWidget {
  const _BookGrid({required this.books, required this.isDesktop});

  final List<Book> books;
  final bool isDesktop;

  @override
  ConsumerState<_BookGrid> createState() => _BookGridState();
}

class _BookGridState extends ConsumerState<_BookGrid>
    with SingleTickerProviderStateMixin {
  int? _heldColumns;

  /// The entrance stagger plays once per app session — not on every
  /// rebuild, sort change, or return from the reader.
  static bool _entrancePlayed = false;

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: KaMotion.gridEntrance,
  );

  void _onLiveResize() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    WindowChrome.liveResize.addListener(_onLiveResize);
    if (!_entrancePlayed) {
      _entrancePlayed = true;
      _entrance.forward();
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    WindowChrome.liveResize.removeListener(_onLiveResize);
    _entrance.dispose();
    super.dispose();
  }

  /// Per-tile fade + rise, offset by grid position, all inside the one
  /// entrance controller so there's a single vsync ticking.
  Widget _staggered(int index, Widget child) {
    if (_entrance.isCompleted || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final start = (index * 0.055).clamp(0.0, 0.6);
    final anim = CurvedAnimation(
      parent: _entrance,
      curve: Interval(
        start,
        (start + 0.4).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
    return FadeTransition(
      opacity: anim,
      child: AnimatedBuilder(
        animation: anim,
        builder: (context, c) => Transform.translate(
          offset: Offset(0, 12 * (1 - anim.value)),
          child: c,
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = widget.isDesktop;
    // Phones show three columns (two on the narrowest): more of the shelf
    // at a glance, the shelves above carry the big artwork.
    final gap = desktop ? 30.0 : 18.0;
    // Larger text needs wider captions: fewer, wider columns.
    final textScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.6);
    final minCover = desktop ? 148.0 : 96.0 * textScale;
    final maxCover = desktop ? 184.0 : 150.0;
    final caption = BookCard.coverGap + BookCard.captionHeight(context);
    Widget card(Book book, {bool row = false}) => BookCard(
      book: book,
      row: row,
      // Each tile carries its stretch of shelf into half the gap, so a
      // row of books stands on one plank: the grid is a bookcase.
      shelfOverhang: gap / 2,
      // The root navigator, so detail (and the reader after it) cover the
      // tab bar.
      onOpen: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push(KaPageRoute(builder: (_) => BookDetailScreen(bookId: book.id))),
      onDelete: () => _confirmDelete(context, ref, book),
      onRename: (title) =>
          ref.read(libraryRepositoryProvider).renameBook(book.id, title),
    );
    // Large text: one column of rows, so titles wrap in full.
    if (!desktop && librarySingleColumn(context)) {
      return SliverList.separated(
        itemCount: widget.books.length,
        separatorBuilder: (_, _) => const SizedBox(height: 18),
        itemBuilder: (context, index) =>
            _staggered(index, card(widget.books[index], row: true)),
      );
    }
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final avail = constraints.crossAxisExtent;
        var columns = math.max(2, ((avail + gap) / (minCover + gap)).floor());
        double coverW() => (avail - gap * (columns - 1)) / columns;
        while (coverW() > maxCover) {
          columns++;
        }
        // Mid live-resize (the macOS full-screen animation), hold the
        // column count so tiles scale smoothly instead of re-flowing.
        final held = _heldColumns;
        if (WindowChrome.liveResize.value && held != null) {
          columns = held;
        } else {
          _heldColumns = columns;
        }
        final w = coverW();
        return SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: desktop ? 36 : 30,
            mainAxisExtent: w * 1.5 + caption,
          ),
          itemCount: widget.books.length,
          itemBuilder: (context, index) =>
              _staggered(index, card(widget.books[index])),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Book book,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showKaDialog(
      context,
      title: l10n.deleteBookTitle,
      message: l10n.deleteBookMessage(book.title),
      confirmLabel: l10n.delete,
      destructive: true,
    );
    if (confirmed) {
      await ref.read(libraryRepositoryProvider).deleteBook(book);
    }
  }
}
