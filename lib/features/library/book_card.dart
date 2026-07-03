import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import 'cover_generator.dart';

/// A single library tile: cover (embedded image or generated), a thin
/// progress bar, and title/author beneath. Long-press (or right-click)
/// opens a sheet to rename or delete.
class BookCard extends StatelessWidget {
  const BookCard({
    super.key,
    required this.book,
    required this.onOpen,
    required this.onDelete,
    required this.onRename,
  });

  final Book book;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final ValueChanged<String> onRename;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return GestureDetector(
      onTap: onOpen,
      onLongPressStart: (d) => _showMenu(context, at: d.globalPosition),
      onSecondaryTapDown: (d) => _showMenu(context, at: d.globalPosition),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _cover(ka),
                  // Progress bar pinned to the bottom of the cover.
                  if (_progress > 0.001)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(
                        height: 3,
                        color: Colors.black.withValues(alpha: 0.25),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: _progress.clamp(0, 1),
                          child: Container(color: ka.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ka.ui(size: 13, weight: FontWeight.w600),
          ),
          if (book.author.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                book.author,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              _progress > 0.001
                  ? '${(_progress * 100).round()}% · ${book.format.toUpperCase()}'
                  : book.format.toUpperCase(),
              style: ka.mono(size: 10).copyWith(color: ka.inkFaint),
            ),
          ),
        ],
      ),
    );
  }

  Widget _cover(KaTheme ka) {
    final path = book.coverPath;
    if (path != null && File(path).existsSync()) {
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        errorBuilder: (context, error, stack) => _generated(),
      );
    }
    return _generated();
  }

  Widget _generated() => GeneratedCover(
    title: book.title,
    author: book.author,
    seed: book.coverSeed,
    format: book.format,
  );

  Future<void> _showMenu(BuildContext context, {Offset? at}) async {
    final ka = KaTheme.of(context);
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = at ?? _cardCenter(context);
    final action = await showMenu<String>(
      context: context,
      color: ka.surface,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ka.hairline),
      ),
      constraints: const BoxConstraints(minWidth: 208),
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        overlay.size.width - position.dx,
        overlay.size.height - position.dy,
      ),
      items: [
        _menuItem(
          ka,
          value: 'rename',
          icon: context.icons.rename,
          label: 'Rename',
        ),
        _menuItem(
          ka,
          value: 'delete',
          icon: context.icons.delete,
          label: 'Delete from library',
          destructive: true,
        ),
      ],
    );
    if (action == 'delete') {
      onDelete();
    } else if (action == 'rename' && context.mounted) {
      final name = await _promptRename(context);
      if (name != null && name != book.title) onRename(name);
    }
  }

  PopupMenuItem<String> _menuItem(
    KaTheme ka, {
    required String value,
    required IconData icon,
    required String label,
    bool destructive = false,
  }) {
    final color = destructive ? ka.accent : ka.ink;
    return PopupMenuItem<String>(
      value: value,
      height: 46,
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 13),
          Text(
            label,
            style: ka.ui(size: 14, weight: FontWeight.w500).copyWith(
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Offset _cardCenter(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return Offset.zero;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  Future<String?> _promptRename(BuildContext context) async {
    final ka = KaTheme.of(context);
    final controller = TextEditingController(text: book.title);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: ka.surface,
        title: Text('Rename book', style: ka.display(size: 19)),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          style: ka.ui(size: 15),
          decoration: InputDecoration(
            hintText: 'Title',
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: ka.accent),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: ka.hairline),
            ),
          ),
          onSubmitted: (v) => Navigator.of(dialogContext).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: TextButton.styleFrom(foregroundColor: ka.inkMuted),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: ka.accent,
              foregroundColor: Colors.white,
            ),
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    final trimmed = result?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

