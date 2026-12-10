import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../core/format/dates.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'format_label.dart';

/// Rough page estimate for a book — a standard printed page is ~275 words.
int estimatePages(int words) => words < 1 ? 0 : (words / 275).ceil();

/// A single library tile: hero-tagged cover with a thin progress bar, and
/// title/author beneath. Tapping opens the book's detail screen (the cover
/// flies there); long-press (or right-click) opens the context menu.
class BookCard extends StatefulWidget {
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

  @override
  State<BookCard> createState() => _BookCardState();
}

class _BookCardState extends State<BookCard> {
  /// Press feedback: the whole tile dips to 97% while touched.
  bool _pressed = false;

  Book get book => widget.book;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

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
                // Block bodies throughout: an `=>` body would swallow the
                // next cascade section into the lambda.
                ..onTapDown = (_) {
                  _setPressed(true);
                }
                ..onTapCancel = () {
                  _setPressed(false);
                }
                ..onTapUp = (_) {
                  _setPressed(false);
                }
                ..onTap = () {
                  Haptics.tap();
                  widget.onOpen();
                }
                ..onSecondaryTapDown = (d) {
                  _showMenu(context, at: d.globalPosition);
                },
            ),
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: kQuickLongPress),
              (l) => l.onLongPressStart = (d) {
                _setPressed(false);
                Haptics.press();
                _showMenu(context, at: d.globalPosition);
              },
            ),
      },
      child: AnimatedScale(
        scale: _pressed ? 0.965 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Cover fills all space left over by the fixed-height caption, so
            // every card's cover is identical regardless of title length.
            Expanded(child: BookCoverHero(book: book)),
            const SizedBox(height: 8),
            _caption(context, ka),
          ],
        ),
      ),
    );
  }

  /// Title type metrics. A forced strut pins every line to exactly
  /// [_titleSize] × [_titleHeight], so the two-line box below can be sized
  /// from them rather than guessed.
  static const double _titleSize = 13;
  static const double _titleHeight = 1.22;

  Widget _caption(BuildContext context, KaTheme ka) {
    // Reserve exactly two lines so 1- and 2-line titles leave the cover at
    // the same height — and neither clips. The box follows the system text
    // scale (a fixed 34pt broke at 1.3×).
    final line =
        MediaQuery.textScalerOf(context).scale(_titleSize) * _titleHeight;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: (line * 2).ceilToDouble(),
          child: Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            strutStyle: const StrutStyle(
              fontFamily: kUiFamily,
              fontSize: _titleSize,
              height: _titleHeight,
              forceStrutHeight: true,
            ),
            style: ka
                .ui(size: _titleSize, weight: FontWeight.w600)
                .copyWith(height: _titleHeight),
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
              ? '${(_progress * 100).round()}% · ${formatLabel(book.format)}'
              : formatLabel(book.format),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka.mono(size: 9.5).copyWith(color: ka.inkFaint),
        ),
        Text(
          formatShortDate(context, book.importedAt),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka.ui(size: 9.5).copyWith(color: ka.inkFaint),
        ),
      ],
    );
  }

  Future<void> _showMenu(BuildContext context, {Offset? at}) async {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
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
        _menuItem(ka, value: 'collection', icon: context.icons.add, label: l10n.addToCollection),
        _menuItem(ka, value: 'rename', icon: context.icons.rename, label: l10n.rename),
        _menuItem(ka, value: 'delete', icon: context.icons.delete, label: l10n.deleteFromLibrary, destructive: true),
      ],
    );
    if (action == 'delete') {
      widget.onDelete();
    } else if (action == 'collection' && context.mounted) {
      showCollectionPicker(context, bookId: book.id);
    } else if (action == 'rename' && context.mounted) {
      final name = await _promptRename(context);
      if (name != null && name != book.title) widget.onRename(name);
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

  Future<String?> _promptRename(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return showKaInputDialog(
      context,
      title: l10n.renameBook,
      initial: book.title,
      hint: l10n.title,
      confirmLabel: l10n.rename,
    );
  }
}
