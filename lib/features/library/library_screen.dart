import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/nav/home_tab.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../data/db/app_database.dart';
import '../../ingestion/enrichment/orp_calculator.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../settings/settings_screen.dart';
import '../stats/streak_badge.dart';
import 'book_card.dart';
import 'book_detail_screen.dart';
import 'collection_chips.dart';
import 'continue_reading_card.dart';
import 'import_flow.dart';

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

/// The library tab: header, collection filter, an optional "Continue
/// reading" hero, and the book grid. Mobile: full-bleed. Desktop
/// (>= [kDesktopBreakpoint]): the content area beside [LibrarySidebar] —
/// which the home shell owns, so it stays put across tabs.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= kDesktopBreakpoint;
    final inShell = HomeShellScope.of(context);

    final body = books.when(
      data: (list) {
        if (list.isEmpty) return const _EmptyLibrary();
        var visible = list;
        if (selectedCollection != null) {
          final ids = collectionIds ?? const <String>{};
          visible = list.where((b) => ids.contains(b.id)).toList();
        }
        // The hero belongs to the whole library, not a filtered shelf.
        final resume = selectedCollection == null
            ? continueReadingBook(list)
            : null;
        if (visible.isEmpty) return const _EmptyCollection();
        return _BookGrid(
          books: _sortBooks(visible, sort),
          isDesktop: isDesktop,
          resume: resume,
        );
      },
      error: (e, _) => Center(
        child: Text(AppLocalizations.of(context)!.libraryFailedToLoad('$e')),
      ),
      loading: () => const Center(child: KaLoader()),
    );

    if (isDesktop) {
      final content = Column(
        children: [
          const _LibraryHeader(dense: true),
          Expanded(child: body),
        ],
      );
      return Scaffold(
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

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _LibraryHeader(dense: false, showSettings: !inShell),
            const CollectionChips(),
            const SizedBox(height: 4),
            Expanded(child: body),
          ],
        ),
      ),
      floatingActionButton: const _ImportButton(),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
    );
  }
}

class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({required this.dense, this.showSettings = false});

  final bool dense;

  /// Outside the home shell there's no Settings tab, so the header carries
  /// a shortcut instead.
  final bool showSettings;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsets.fromLTRB(24, dense ? 20 : 28, 24, 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.library,
                  style: ka
                      .ui(size: 11, weight: FontWeight.w600)
                      .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                ),
                const SizedBox(height: 4),
                Text(l10n.appTitle, style: ka.display(size: dense ? 24 : 30)),
              ],
            ),
          ),
          if (!dense) const StreakBadge(),
          const SizedBox(width: 2),
          const _SortButton(),
          if (!dense && showSettings) ...[
            IconButton(
              tooltip: l10n.settings,
              onPressed: () {
                Haptics.tap();
                Navigator.of(
                  context,
                ).push(KaPageRoute(builder: (_) => const SettingsScreen()));
              },
              icon: Icon(context.icons.tune, color: ka.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens a refined menu to reorder the library. A plain [IconButton] (clean
/// circular splash) anchors a styled menu with a check on the active sort.
class _SortButton extends ConsumerWidget {
  const _SortButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      tooltip: l10n.sortLibrary,
      icon: Icon(context.icons.sort, color: ka.inkMuted),
      onPressed: () {
        Haptics.tap();
        _open(context, ref, ka);
      },
    );
  }

  Future<void> _open(BuildContext context, WidgetRef ref, KaTheme ka) async {
    final current = ref.read(librarySortProvider);
    final button = context.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (button == null || overlay == null) return;
    final origin = button.localToGlobal(
      button.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final position = RelativeRect.fromLTRB(
      origin.dx - 220,
      origin.dy + 4,
      overlay.size.width - origin.dx,
      0,
    );
    final selected = await showMenu<LibrarySort>(
      context: context,
      position: position,
      color: ka.surface,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      // Clip item highlights to the rounded shape.
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ka.hairline),
      ),
      constraints: const BoxConstraints(minWidth: 216),
      items: [
        for (final s in LibrarySort.values)
          PopupMenuItem<LibrarySort>(
            value: s,
            height: 44,
            child: _SortRow(
              label: s.label(context),
              selected: s == current,
              ka: ka,
            ),
          ),
      ],
    );
    if (selected != null) {
      ref.read(librarySortProvider.notifier).set(selected);
    }
  }
}

class _SortRow extends StatelessWidget {
  const _SortRow({
    required this.label,
    required this.selected,
    required this.ka,
  });

  final String label;
  final bool selected;
  final KaTheme ka;

  @override
  Widget build(BuildContext context) {
    final color = selected ? ka.accent : ka.ink;
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: ka
                .ui(
                  size: 14,
                  weight: selected ? FontWeight.w600 : FontWeight.w500,
                )
                .copyWith(color: color),
          ),
        ),
        if (selected) Icon(context.icons.check, size: 17, color: ka.accent),
      ],
    );
  }
}

/// Desktop sidebar: brand, the top-level destinations (Library, Stats,
/// Settings), import, the streak badge and the collection list. Owned by the
/// home shell so it stays in place whichever tab is showing.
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

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: ka.surface,
        border: Border(right: BorderSide(color: ka.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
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
          const _ImportButton(expanded: true),
          const SizedBox(height: 14),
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
                nav(
                  HomeTab.settings,
                  context.icons.navSettings,
                  context.icons.navSettingsActive,
                  l10n.uiNavSettings,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: StreakBadge(expanded: true),
          ),
          const SizedBox(height: 6),
          Expanded(child: _SidebarCollections(active: tab == HomeTab.library)),
        ],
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
          child: Text(
            l10n.collections,
            style: ka
                .ui(size: 10, weight: FontWeight.w700)
                .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
          ),
        ),
        _SidebarRow(
          label: l10n.allBooks,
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
          selected: false,
          onTap: () => createCollectionFlow(context, ref),
        ),
      ],
    );
  }
}

/// A sidebar entry. Collection rows also carry a "⋯" manage button —
/// shown on hover, focus or selection so the list stays calm — plus
/// right-click and long-press as shortcuts to the same menu.
class _SidebarRow extends StatefulWidget {
  const _SidebarRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.onManage,
    this.manageLabel,
    this.dot,
    this.leadingIcon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Opens the rename/delete menu, anchored at the given context.
  final void Function(BuildContext anchor)? onManage;
  final String? manageLabel;
  final Color? dot;
  final IconData? leadingIcon;

  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final label = widget.label;
    final selected = widget.selected;
    final dot = widget.dot;
    final leadingIcon = widget.leadingIcon;
    final onManage = widget.onManage;
    final showManage = onManage != null && (_hovered || selected);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: onManage == null ? null : () => onManage(context),
          onSecondaryTap: onManage == null ? null : () => onManage(context),
          onFocusChange: (f) => setState(() => _hovered = f),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 38),
            padding: EdgeInsets.fromLTRB(10, 0, onManage != null ? 2 : 10, 0),
            decoration: BoxDecoration(
              color: selected
                  ? ka.accent.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                if (leadingIcon != null)
                  Icon(
                    leadingIcon,
                    size: 15,
                    color: selected ? ka.accent : ka.inkMuted,
                  )
                else if (dot != null)
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  )
                else
                  Icon(context.icons.book, size: 15, color: ka.inkMuted),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ka
                        .ui(
                          size: 13,
                          weight: selected ? FontWeight.w600 : FontWeight.w400,
                        )
                        .copyWith(color: selected ? ka.accent : ka.ink),
                  ),
                ),
                if (onManage != null)
                  // Kept in the layout (just invisible) so rows don't shift
                  // as the pointer moves down the list.
                  Opacity(
                    opacity: showManage ? 1 : 0,
                    child: Builder(
                      builder: (anchor) => IconButton(
                        tooltip: widget.manageLabel,
                        visualDensity: VisualDensity.compact,
                        iconSize: 17,
                        icon: Icon(context.icons.more, color: ka.inkMuted),
                        onPressed: () => onManage(anchor),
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

/// Import CTA. The pre-picker/ingestion loading feedback lives in
/// [runImportFlow] as a modal dialog, so the button stays static.
class _ImportButton extends ConsumerWidget {
  const _ImportButton({this.expanded = false});

  final bool expanded;

  Future<void> _startImport(BuildContext context, WidgetRef ref) async {
    Haptics.tap();
    await runImportFlow(context, ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    if (expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: ka.accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () => _startImport(context, ref),
          icon: Icon(context.icons.add, size: 20),
          label: Text(
            l10n.importBook,
            style: ka
                .ui(size: 14, weight: FontWeight.w600)
                .copyWith(color: Colors.white),
          ),
        ),
      );
    }
    // A neat centered pill rather than a stock circular FAB — reads as
    // "designed" and platform-neutral.
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        boxShadow: [
          BoxShadow(
            color: ka.accent.withValues(alpha: 0.32),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Material(
          color: ka.accent,
          child: InkWell(
            onTap: () => _startImport(context, ref),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 24, 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(context.icons.add, size: 20, color: Colors.white),
                  const SizedBox(width: 9),
                  Text(
                    l10n.addToLibrary,
                    style: ka
                        .ui(size: 14.5, weight: FontWeight.w600)
                        .copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Empty-library state: a live ORP demo word slowly cycling, pivot letter
/// in accent — the app quietly demonstrating itself.
class _EmptyLibrary extends StatefulWidget {
  const _EmptyLibrary();

  @override
  State<_EmptyLibrary> createState() => _EmptyLibraryState();
}

class _EmptyLibraryState extends State<_EmptyLibrary> {
  Timer? _timer;
  int _index = 0;

  /// The demo words, in the app language (comma-separated in the ARB).
  List<String> _words(BuildContext context) => AppLocalizations.of(context)!
      .uiDemoWords
      .split(',')
      .map((w) => w.trim())
      .where((w) => w.isNotEmpty)
      .toList();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 1600), (_) {
      if (mounted) setState(() => _index++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final words = _words(context);
    final word = words.isEmpty ? 'kachaow' : words[_index % words.length];
    final orp = orpIndexFor(word);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 46,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 420),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: RichText(
                key: ValueKey(word),
                text: TextSpan(
                  style: ka.display(size: 34, weight: FontWeight.w500),
                  children: [
                    TextSpan(text: word.substring(0, orp)),
                    TextSpan(
                      text: word[orp],
                      style: TextStyle(color: ka.accent),
                    ),
                    TextSpan(text: word.substring(orp + 1)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            l10n.emptyLibrarySubtitle,
            textAlign: TextAlign.center,
            style: ka.ui(size: 14).copyWith(color: ka.inkMuted, height: 1.6),
          ),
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
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          l10n.emptyCollectionSubtitle,
          textAlign: TextAlign.center,
          style: ka.ui(size: 14).copyWith(color: ka.inkMuted, height: 1.6),
        ),
      ),
    );
  }
}

class _BookGrid extends ConsumerStatefulWidget {
  const _BookGrid({required this.books, required this.isDesktop, this.resume});

  final List<Book> books;
  final bool isDesktop;

  /// Shown as the "Continue reading" hero above the grid, when set.
  final Book? resume;

  @override
  ConsumerState<_BookGrid> createState() => _BookGridState();
}

class _BookGridState extends ConsumerState<_BookGrid>
    with SingleTickerProviderStateMixin {
  /// The entrance stagger plays once per app session — not on every
  /// rebuild, sort change, or return from the reader.
  static bool _entrancePlayed = false;

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );

  @override
  void initState() {
    super.initState();
    if (!_entrancePlayed) {
      _entrancePlayed = true;
      _entrance.forward();
    } else {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  /// Per-tile fade + rise, offset by grid position, all inside the one
  /// entrance controller so there's a single vsync ticking.
  Widget _staggered(int index, Widget child) {
    if (_entrance.isCompleted) return child;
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
    final resume = widget.resume;
    return CustomScrollView(
      slivers: [
        if (resume != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 18),
            sliver: SliverToBoxAdapter(
              child: Align(
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: ContinueReadingCard(book: resume),
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: widget.isDesktop ? 176 : 148,
              mainAxisSpacing: 22,
              crossAxisSpacing: 18,
              // Thin, tall tiles so the cover reads like a real book
              // spine-forward (~2:3.2). The cover fills via BoxFit.cover —
              // no letterbox white.
              childAspectRatio: 0.47,
            ),
            itemCount: widget.books.length,
            itemBuilder: (context, index) {
              final book = widget.books[index];
              return _staggered(
                index,
                BookCard(
                  book: book,
                  // The root navigator, so detail (and the reader after it)
                  // cover the tab bar.
                  onOpen: () => Navigator.of(context, rootNavigator: true).push(
                    KaPageRoute(
                      builder: (_) => BookDetailScreen(bookId: book.id),
                    ),
                  ),
                  onDelete: () => _confirmDelete(context, ref, book),
                  onRename: (title) => ref
                      .read(libraryRepositoryProvider)
                      .renameBook(book.id, title),
                ),
              );
            },
          ),
        ),
      ],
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
