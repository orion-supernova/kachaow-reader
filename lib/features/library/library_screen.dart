import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import '../settings/settings_screen.dart';
import 'book_card.dart';
import 'import_flow.dart';

/// Ways to order the library grid.
enum LibrarySort { lastAdded, lastRead, titleAZ, byType, byProgress }

extension on LibrarySort {
  String get label => switch (this) {
    LibrarySort.lastAdded => 'Last added',
    LibrarySort.lastRead => 'Last read',
    LibrarySort.titleAZ => 'Title A–Z',
    LibrarySort.byType => 'File type',
    LibrarySort.byProgress => 'Progress',
  };
}

class LibrarySortNotifier extends Notifier<LibrarySort> {
  @override
  LibrarySort build() => LibrarySort.lastRead;
  void set(LibrarySort value) => state = value;
}

final librarySortProvider =
    NotifierProvider<LibrarySortNotifier, LibrarySort>(LibrarySortNotifier.new);

double _bookProgress(Book b) =>
    b.tokenCount < 2 ? 0 : b.currentToken / (b.tokenCount - 1);

List<Book> _sortBooks(List<Book> books, LibrarySort sort) {
  final list = [...books];
  switch (sort) {
    case LibrarySort.lastAdded:
      list.sort((a, b) => b.importedAt.compareTo(a.importedAt));
    case LibrarySort.lastRead:
      list.sort((a, b) {
        final ax = a.lastOpenedAt, bx = b.lastOpenedAt;
        // Never-opened books fall to the bottom, then by most recent import.
        if (ax == null && bx == null) return b.importedAt.compareTo(a.importedAt);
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

/// Home screen: the user's library. Mobile: full-bleed grid. Desktop
/// (>= [kDesktopBreakpoint]): sidebar + content area.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final sort = ref.watch(librarySortProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= kDesktopBreakpoint;

    final body = books.when(
      data: (list) => list.isEmpty
          ? const _EmptyLibrary()
          : _BookGrid(books: _sortBooks(list, sort), isDesktop: isDesktop),
      error: (e, _) => Center(child: Text('Library failed to load: $e')),
      loading: () => const Center(child: CircularProgressIndicator()),
    );

    if (isDesktop) {
      return Scaffold(
        body: Row(
          children: [
            const _Sidebar(),
            Expanded(
              child: Column(
                children: [
                  const _LibraryHeader(dense: true),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const _LibraryHeader(dense: false),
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
  const _LibraryHeader({required this.dense});

  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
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
                  'LIBRARY',
                  style: ka
                      .ui(size: 11, weight: FontWeight.w600)
                      .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
                ),
                const SizedBox(height: 4),
                Text('Ka-Chaow Reader', style: ka.display(size: dense ? 24 : 30)),
              ],
            ),
          ),
          const _SortButton(),
          if (!dense) ...[
            IconButton(
              tooltip: 'Settings',
              onPressed: () {
                Haptics.tap();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                );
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
    return IconButton(
      tooltip: 'Sort library',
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
            child: _SortRow(label: s.label, selected: s == current, ka: ka),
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
                .ui(size: 14, weight: selected ? FontWeight.w600 : FontWeight.w500)
                .copyWith(color: color),
          ),
        ),
        if (selected)
          Icon(context.icons.check, size: 17, color: ka.accent),
      ],
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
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
          const Spacer(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: ListTile(
              dense: true,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: Icon(context.icons.tune, color: ka.inkMuted, size: 20),
              title: Text('Settings', style: ka.ui(size: 13.5)),
              onTap: () {
                Haptics.tap();
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const SettingsScreen()),
                );
              },
            ),
          ),
        ],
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
            'Import book',
            style: ka
                .ui(size: 14, weight: FontWeight.w600)
                .copyWith(color: Colors.white),
          ),
        ),
      );
    }
    // A neat centered pill rather than a stock circular FAB — reads as
    // "designed" and platform-neutral.
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _startImport(context, ref),
        borderRadius: BorderRadius.circular(30),
        child: Ink(
          decoration: BoxDecoration(
            color: ka.accent,
            borderRadius: BorderRadius.circular(30),
            boxShadow: [
              BoxShadow(
                color: ka.accent.withValues(alpha: 0.32),
                blurRadius: 22,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 24, 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(context.icons.add, size: 20, color: Colors.white),
                const SizedBox(width: 9),
                Text(
                  'Add to library',
                  style: ka
                      .ui(size: 14.5, weight: FontWeight.w600)
                      .copyWith(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibrary extends StatelessWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // A quiet nod to the reader: a mock ORP word.
          RichText(
            text: TextSpan(
              style: ka.display(size: 34, weight: FontWeight.w500),
              children: [
                const TextSpan(text: 'rea'),
                TextSpan(
                  text: 'd',
                  style: TextStyle(color: ka.accent),
                ),
                const TextSpan(text: 'ing'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Your library is empty.\nImport an EPUB, PDF, DOCX, TXT or MD to begin.',
            textAlign: TextAlign.center,
            style: ka.ui(size: 14).copyWith(color: ka.inkMuted, height: 1.6),
          ),
        ],
      ),
    );
  }
}

class _BookGrid extends ConsumerWidget {
  const _BookGrid({required this.books, required this.isDesktop});

  final List<Book> books;
  final bool isDesktop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: isDesktop ? 176 : 148,
        mainAxisSpacing: 22,
        crossAxisSpacing: 18,
        // Thin, tall tiles so the cover reads like a real book spine-forward
        // (~2:3.2). The cover fills via BoxFit.cover — no letterbox white.
        childAspectRatio: 0.47,
      ),
      itemCount: books.length,
      itemBuilder: (context, index) {
        final book = books[index];
        return BookCard(
          book: book,
          onOpen: () => Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => ReaderScreen(book: book))),
          onDelete: () => _confirmDelete(context, ref, book),
          onRename: (title) =>
              ref.read(libraryRepositoryProvider).renameBook(book.id, title),
        );
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Book book,
  ) async {
    final ka = KaTheme.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete book'),
        content: Text(
          'Remove “${book.title}” and its reading progress?',
          style: ka.ui(size: 14).copyWith(color: ka.inkMuted, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: ka.accent),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(libraryRepositoryProvider).deleteBook(book);
    }
  }
}
