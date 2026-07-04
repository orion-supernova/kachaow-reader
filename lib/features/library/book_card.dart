import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../data/repositories/cover_paths.dart';
import 'cover_generator.dart';

/// Rough page estimate for a book — a standard printed page is ~275 words.
int estimatePages(int words) => words < 1 ? 0 : (words / 275).ceil();

/// A single library tile: cover (embedded image or generated), a thin
/// progress bar, and title/author beneath. Long-press (or right-click)
/// opens a sheet to rename or delete.
class BookCard extends StatelessWidget {
  const BookCard({super.key, required this.book, required this.onOpen, required this.onDelete, required this.onRename});

  final Book book;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final ValueChanged<String> onRename;

  double get _progress => book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  String? get _coverFile => CoverPaths.resolve(book.coverPath);

  bool get _hasCover {
    final path = _coverFile;
    return path != null && File(path).existsSync();
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String _formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    // RawGestureDetector because GestureDetector can't shorten the 500 ms
    // long-press default — the context menu should come up quickly.
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        TapGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(),
              (t) => t
                ..onTap = () {
                  Haptics.tap();
                  onOpen();
                }
                ..onSecondaryTapDown =
                    (d) => _showMenu(context, at: d.globalPosition),
            ),
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: kQuickLongPress),
              (l) => l.onLongPressStart = (d) {
                Haptics.press();
                _showMenu(context, at: d.globalPosition);
              },
            ),
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Cover fills all space left over by the fixed-height caption, so
          // every card's cover is identical regardless of title length.
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Generated gradient sits behind the image: it's the cover
                  // for books with no art, AND the bed that shows through any
                  // transparency or during load — so a cover never leaks white.
                  _generated(),
                  if (_hasCover)
                    Image.file(
                      File(_coverFile!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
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
          _caption(ka),
        ],
      ),
    );
  }

  Widget _caption(KaTheme ka) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Reserve exactly two lines so 1- and 2-line titles leave the cover
        // at the same height — and neither clips.
        SizedBox(
          height: 34,
          child: Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: ka.ui(size: 13, weight: FontWeight.w600).copyWith(height: 1.22),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          book.author.isNotEmpty ? book.author : ' ',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
        ),
        const SizedBox(height: 2),
        Text(
          _progress > 0.001
              ? '${(_progress * 100).round()}% · ${book.format.toUpperCase()}'
              : book.format.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka.mono(size: 9.5).copyWith(color: ka.inkFaint),
        ),
        Text(
          _formatDate(book.importedAt),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka.ui(size: 9.5).copyWith(color: ka.inkFaint),
        ),
      ],
    );
  }

  Widget _cover(KaTheme ka) {
    final path = _coverFile;
    if (path != null && File(path).existsSync()) {
      return Image.file(File(path), fit: BoxFit.cover, errorBuilder: (context, error, stack) => _generated());
    }
    return _generated();
  }

  Widget _generated() =>
      GeneratedCover(title: book.title, author: book.author, seed: book.coverSeed, format: book.format);

  Future<void> _showMenu(BuildContext context, {Offset? at}) async {
    final ka = KaTheme.of(context);
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final position = at ?? _cardCenter(context);
    final action = await showMenu<String>(
      context: context,
      color: ka.surface,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      // Clip item highlights to the rounded shape — without this the first
      // and last items flash square corners.
      clipBehavior: Clip.antiAlias,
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
        _menuItem(ka, value: 'info', icon: context.icons.info, label: 'Info'),
        _menuItem(ka, value: 'rename', icon: context.icons.rename, label: 'Rename'),
        _menuItem(ka, value: 'delete', icon: context.icons.delete, label: 'Delete from library', destructive: true),
      ],
    );
    if (action == 'delete') {
      onDelete();
    } else if (action == 'info' && context.mounted) {
      _showDetails(context);
    } else if (action == 'rename' && context.mounted) {
      final name = await _promptRename(context);
      if (name != null && name != book.title) onRename(name);
    }
  }

  Future<void> _showDetails(BuildContext context) async {
    final ka = KaTheme.of(context);
    final lastRead = book.lastOpenedAt;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ka.surface,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(width: 52, height: 74, child: _cover(ka)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(book.title, style: ka.display(size: 19)),
                        if (book.author.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(book.author, style: ka.ui(size: 13.5).copyWith(color: ka.inkMuted)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _DetailRow(label: 'Format', value: book.format.toUpperCase(), ka: ka),
              _DetailRow(label: 'Progress', value: '${(_progress * 100).round()}%', ka: ka),
              _DetailRow(label: 'Added', value: _formatDate(book.importedAt), ka: ka),
              _DetailRow(label: 'Last read', value: lastRead != null ? _formatDate(lastRead) : 'Not yet', ka: ka),
              _DetailRow(
                label: 'Pages',
                value: book.pageCount != null
                    ? _grouped(book.pageCount!)
                    : '≈ ${_grouped(estimatePages(book.tokenCount))}',
                ka: ka,
              ),
              if (book.chapterCount != null)
                _DetailRow(label: 'Chapters', value: _grouped(book.chapterCount!), ka: ka),
              _DetailRow(label: 'Words', value: _grouped(book.tokenCount), ka: ka),
              _DetailRow(label: 'Sentences', value: _grouped(book.sentenceCount), ka: ka),
              _DetailRow(label: 'Reading time', value: _readingTime(book.tokenCount), ka: ka),
              if (book.language != null && book.language!.isNotEmpty)
                _DetailRow(label: 'Language', value: book.language!.toUpperCase(), ka: ka),
              if (book.publisher != null && book.publisher!.isNotEmpty)
                _DetailRow(label: 'Publisher', value: book.publisher!, ka: ka),
              _DetailRow(label: 'Paragraphs', value: _grouped(book.paragraphCount), ka: ka, last: true),
              if (book.description != null && book.description!.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'ABOUT',
                  style: ka
                      .ui(size: 10.5, weight: FontWeight.w700)
                      .copyWith(color: ka.inkFaint, letterSpacing: 2.2),
                ),
                const SizedBox(height: 6),
                Text(
                  book.description!,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 12.5).copyWith(color: ka.inkMuted, height: 1.5),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Rough total reading time at a typical 250 wpm pace.
  static String _readingTime(int words) {
    final mins = (words / 250).ceil();
    if (mins < 60) return '≈ $mins min';
    return '≈ ${mins ~/ 60}h ${mins % 60}m';
  }

  static String _grouped(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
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
            style: ka.ui(size: 14, weight: FontWeight.w500).copyWith(color: color),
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
            style: FilledButton.styleFrom(backgroundColor: ka.accent, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    final trimmed = result?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }
}

/// A label/value line in the book details sheet.
class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value, required this.ka, this.last = false});

  final String label;
  final String value;
  final KaTheme ka;
  final bool last;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            children: [
              Text(label, style: ka.ui(size: 13).copyWith(color: ka.inkMuted)),
              const Spacer(),
              Text(value, style: ka.ui(size: 13, weight: FontWeight.w600)),
            ],
          ),
        ),
        if (!last) Divider(height: 1, color: ka.hairline),
      ],
    );
  }
}
