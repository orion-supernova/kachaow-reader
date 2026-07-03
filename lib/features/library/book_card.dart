import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import 'cover_generator.dart';

/// A single library tile: cover (embedded image or generated), a thin
/// progress bar, and title/author beneath. Long-press (or right-click)
/// opens a menu to delete.
class BookCard extends StatelessWidget {
  const BookCard({
    super.key,
    required this.book,
    required this.onOpen,
    required this.onDelete,
  });

  final Book book;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return GestureDetector(
      onTap: onOpen,
      onLongPress: () => _showMenu(context),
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
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final position = at ?? _cardCenter(context);
    if (overlay == null) return;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        overlay.size.width - position.dx,
        overlay.size.height - position.dy,
      ),
      items: const [
        PopupMenuItem(value: 'delete', child: Text('Delete from library')),
      ],
    );
    if (selected == 'delete') onDelete();
  }

  Offset _cardCenter(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return Offset.zero;
    return box.localToGlobal(box.size.center(Offset.zero));
  }
}
