import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../social/private_books.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'format_label.dart';
import 'library_menu.dart';

/// Rough page estimate for a book — a standard printed page is ~275 words.
int estimatePages(int words) => words < 1 ? 0 : (words / 275).ceil();

/// A single library tile: the hero-tagged cover on top (the star of the
/// tile), then a calm caption — title, author, and a slim progress line or a
/// "New" / "Finished" state. Tapping opens the book's detail screen (the
/// cover flies there); long-press (or right-click) opens the context menu.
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

  /// Gap between the cover and the caption.
  static const double coverGap = 12;

  static const double _titleSize = 14;
  static const double _titleHeight = 1.25;
  static const double _authorSize = 13;
  static const double _statusHeight = 18;

  /// Height of the caption under the cover at the current text scale: two
  /// reserved title lines, one author line and the status row, so every
  /// tile in a row lines up whatever its title length.
  static double captionHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final title = (scaler.scale(_titleSize) * _titleHeight * 2).ceilToDouble();
    final author = scaler.scale(_authorSize) * 1.3;
    return (title + 3 + author + 8 + statusHeight(context)).ceilToDouble() + 1;
  }

  /// The status row's box: room for the "New" tag at the current scale.
  static double statusHeight(BuildContext context) => math
      .max(_statusHeight, MediaQuery.textScalerOf(context).scale(11) * 1.4 + 6)
      .ceilToDouble();

  @override
  State<BookCard> createState() => _BookCardState();
}

class _BookCardState extends State<BookCard> {
  bool _pressed = false;
  bool _hovered = false;

  Book get book => widget.book;

  double get _progress =>
      book.tokenCount < 2 ? 0 : book.currentToken / (book.tokenCount - 1);

  void _setPressed(bool value) {
    if (_pressed != value && mounted) setState(() => _pressed = value);
  }

  String _status(AppLocalizations l10n) {
    final p = _progress;
    if (p >= 0.999) return l10n.lib2Finished;
    if (p > 0.001) return l10n.lib2Percent((p * 100).round());
    return l10n.lib2New;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    // RawGestureDetector because GestureDetector can't shorten the 500 ms
    // long-press default — the context menu should come up quickly.
    final gestures = RawGestureDetector(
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: AnimatedScale(
              scale: _pressed ? 0.96 : (_hovered && !reduce ? 1.025 : 1.0),
              duration: Duration(milliseconds: _pressed ? 110 : 220),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: Align(
                alignment: Alignment.bottomLeft,
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: BookCoverHero(book: book),
                ),
              ),
            ),
          ),
          const SizedBox(height: BookCard.coverGap),
          SizedBox(
            height: BookCard.captionHeight(context),
            child: _caption(context, ka),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: l10n.lib2CardSemantics(book.title, _status(l10n)),
      // The gestures below are excluded, so their actions are named here:
      // open on activation, the book's menu as an action (it is a long
      // press or right click by touch and mouse).
      onTap: widget.onOpen,
      onLongPress: () => _showMenu(context),
      customSemanticsActions: {
        CustomSemanticsAction(label: l10n.lg3More): () => _showMenu(context),
      },
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _hovered = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onOpen();
              return null;
            },
          ),
        },
        child: ExcludeSemantics(child: gestures),
      ),
    );
  }

  Widget _caption(BuildContext context, KaTheme ka) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleBox =
        (scaler.scale(BookCard._titleSize) * BookCard._titleHeight * 2)
            .ceilToDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: titleBox),
          child: Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            strutStyle: const StrutStyle(
              fontFamily: kUiFamily,
              fontSize: BookCard._titleSize,
              height: BookCard._titleHeight,
              forceStrutHeight: true,
            ),
            style: ka
                .ui(size: BookCard._titleSize, weight: FontWeight.w600)
                .copyWith(height: BookCard._titleHeight),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          book.author.isNotEmpty ? book.author : formatLabel(book.format),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ka
              .ui(size: BookCard._authorSize, color: ka.inkMuted)
              .copyWith(height: 1.3),
        ),
        // Status pinned to the bottom, so it lines up across a row however
        // many lines the title took.
        const Spacer(),
        SizedBox(
          height: BookCard.statusHeight(context),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _StatusLine(progress: _progress),
          ),
        ),
      ],
    );
  }

  Future<void> _showMenu(BuildContext context, {Offset? at}) async {
    final l10n = AppLocalizations.of(context)!;
    final privacy = privateBookMenuItem(context, book.id);
    final action = await showLibraryMenu<String>(
      context,
      at: at ?? _cardCenter(context),
      items: [
        LibraryMenuItem(
          value: 'collection',
          icon: context.icons.add,
          label: l10n.addToCollection,
        ),
        LibraryMenuItem(
          value: 'rename',
          icon: context.icons.rename,
          label: l10n.rename,
        ),
        ?privacy,
        LibraryMenuItem(
          value: 'delete',
          icon: context.icons.delete,
          label: l10n.deleteFromLibrary,
          destructive: true,
        ),
      ],
    );
    if (action == kPrivateBookAction && context.mounted) {
      await togglePrivateBook(context, book.id);
    } else if (action == 'delete') {
      widget.onDelete();
    } else if (action == 'collection' && context.mounted) {
      showCollectionPicker(context, bookId: book.id);
    } else if (action == 'rename' && context.mounted) {
      final name = await _promptRename(context);
      if (name != null && name != book.title) widget.onRename(name);
    }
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

/// The tile's quiet status: a slim progress line with its percentage while
/// reading, or a small "New" / "Finished" label.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final numbers = ka
        .ui(size: 12, weight: FontWeight.w500, color: ka.inkMuted)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    if (progress >= 0.999) {
      return Row(
        children: [
          Icon(context.icons.check, size: 13, color: ka.inkMuted),
          const SizedBox(width: 4),
          Flexible(child: Text(l10n.lib2Finished, style: numbers, maxLines: 1)),
        ],
      );
    }
    if (progress <= 0.001) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: ka.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            l10n.lib2New,
            maxLines: 1,
            style: ka.ui(size: 11, weight: FontWeight.w700, color: ka.accent),
          ),
        ),
      );
    }
    return Row(
      children: [
        Expanded(child: LibraryProgressBar(value: progress)),
        const SizedBox(width: 8),
        Text(l10n.lib2Percent((progress * 100).round()), style: numbers),
      ],
    );
  }
}

/// A slim rounded progress line: accent fill over a faint ink track.
class LibraryProgressBar extends StatelessWidget {
  const LibraryProgressBar({
    super.key,
    required this.value,
    this.height = 3,
    this.color,
    this.track,
  });

  final double value;
  final double height;
  final Color? color;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: track ?? ka.ink.withValues(alpha: 0.10)),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0.0, 1.0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color ?? ka.accent,
                  borderRadius: BorderRadius.circular(height),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
