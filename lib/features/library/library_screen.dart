import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../providers.dart';
import '../reader/reader_screen.dart';
import '../settings/settings_screen.dart';
import 'book_card.dart';
import 'import_flow.dart';

/// Home screen: the user's library. Mobile: full-bleed grid. Desktop
/// (>= [kDesktopBreakpoint]): sidebar + content area.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final books = ref.watch(booksProvider);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= kDesktopBreakpoint;

    final body = books.when(
      data: (list) => list.isEmpty
          ? const _EmptyLibrary()
          : _BookGrid(books: list, isDesktop: isDesktop),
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
                Text('KaChow Reader', style: ka.display(size: dense ? 24 : 30)),
              ],
            ),
          ),
          if (!dense) ...[
            IconButton(
              tooltip: 'Settings',
              onPressed: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              icon: Icon(context.icons.tune, color: ka.inkMuted),
            ),
          ],
        ],
      ),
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
                Text('KaChow', style: ka.display(size: 19)),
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
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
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
        maxCrossAxisExtent: isDesktop ? 190 : 156,
        mainAxisSpacing: 22,
        crossAxisSpacing: 20,
        childAspectRatio: 0.54,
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
