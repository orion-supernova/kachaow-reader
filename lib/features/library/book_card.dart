import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../social/private_books.dart';
import '../../core/constants.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_input_dialog.dart';
import '../../data/db/app_database.dart';
import '../../l10n/app_localizations.dart';
import 'collection_picker.dart';
import 'cover_art.dart';
import 'format_label.dart';
import 'library_menu.dart';

/// Text at or above this scale (iOS/Android "larger text", 150% and up)
/// switches the library's grid and shelves to one column of rows, so
/// titles wrap in full instead of being cut to "Darkn…".
const double kLibrarySingleColumnTextScale = 1.5;

/// Whether the library should lay books out as a single column of rows.
bool librarySingleColumn(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >= kLibrarySingleColumnTextScale;

/// Rough page estimate for a book — a standard printed page is ~275 words.
int estimatePages(int words) => words < 1 ? 0 : (words / 275).ceil();

/// A single library tile: the hero-tagged cover on top (the star of the
/// tile) wearing its state — a slim progress sliver along its foot while
/// reading, a small "New" or "Finished" tag in its corner — then a calm
/// two-part caption: title and author. Tapping opens the book's detail screen (the
/// cover flies there); long-press (or right-click) opens the context menu.
class BookCard extends StatefulWidget {
  const BookCard({
    super.key,
    required this.book,
    required this.onOpen,
    required this.onDelete,
    required this.onRename,
    this.row = false,
  });

  final Book book;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final ValueChanged<String> onRename;

  /// Lay out as a row (a small cover beside a caption that wraps in full)
  /// for the single-column library at large text sizes
  /// ([librarySingleColumn]).
  final bool row;

  /// Cover width in [row] layout.
  static const double rowCoverWidth = 72;

  /// Gap between the cover and the caption.
  static const double coverGap = 12;

  static const double _titleSize = 14;
  static const double _titleHeight = 1.25;
  static const double _authorSize = 13;

  /// Height of the caption under the cover at the current text scale: room
  /// for two title lines and the author, so every tile in a row has the
  /// same box whatever its title length (covers line up along the top).
  static double captionHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final title = (scaler.scale(_titleSize) * _titleHeight * 2).ceilToDouble();
    final author = scaler.scale(_authorSize) * 1.3;
    return (title + 3 + author).ceilToDouble() + 2;
  }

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
      child: widget.row
          ? _rowLayout(context, ka, l10n, reduce)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: AnimatedScale(
                    scale: _pressed
                        ? 0.96
                        : (_hovered && !reduce ? 1.025 : 1.0),
                    duration: Duration(milliseconds: _pressed ? 110 : 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.bottomCenter,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: AspectRatio(
                        aspectRatio: 2 / 3,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            BookCoverHero(book: book),
                            _CoverState(progress: _progress),
                          ],
                        ),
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

  /// Cover beside a caption: title and author wrap in full, and the
  /// state is spelled out in words (a tag would crowd the small cover).
  Widget _rowLayout(
    BuildContext context,
    KaTheme ka,
    AppLocalizations l10n,
    bool reduce,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: _pressed ? 0.96 : (_hovered && !reduce ? 1.025 : 1.0),
          duration: Duration(milliseconds: _pressed ? 110 : 220),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: BookCard.rowCoverWidth,
            height: BookCard.rowCoverWidth * 1.5,
            child: Stack(
              fit: StackFit.expand,
              children: [
                BookCoverHero(book: book),
                _CoverState(progress: _progress, tags: false),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                book.title,
                style: ka
                    .ui(size: BookCard._titleSize, weight: FontWeight.w600)
                    .copyWith(height: BookCard._titleHeight),
              ),
              const SizedBox(height: 3),
              Text(
                book.author.isNotEmpty ? book.author : formatLabel(book.format),
                style: ka
                    .ui(size: BookCard._authorSize, color: ka.inkMuted)
                    .copyWith(height: 1.3),
              ),
              const SizedBox(height: 3),
              Text(
                _status(l10n),
                style: ka.tabular(
                  ka.ui(size: BookCard._authorSize, color: ka.inkMuted),
                ),
              ),
            ],
          ),
        ),
      ],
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

/// The tile's state, worn on the cover: a slim progress sliver along the
/// foot while reading, a small "New" tag (the accent, as news) or a quiet
/// "Finished" tag in the top corner. Shelf tiles show progress the same
/// way, so one glance reads the same everywhere.
class _CoverState extends StatelessWidget {
  const _CoverState({required this.progress, this.tags = true});

  final double progress;

  /// Show the "New" / "Finished" tags (off where the caption says it).
  final bool tags;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The tag stays small on a small cover, whatever the text size (the
    // state is part of the tile's spoken label).
    final tagScale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.15);
    Widget tag(Widget child) => Positioned(
      top: 6,
      right: 6,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: tagScale),
        child: child,
      ),
    );
    if (!tags && (progress >= 0.999 || progress <= 0.001)) {
      return const SizedBox.shrink();
    }
    if (progress >= 0.999) {
      return Stack(
        children: [
          tag(
            KaTag(
              label: l10n.lib2Finished,
              icon: context.icons.check,
              tone: KaTagTone.onArtQuiet,
            ),
          ),
        ],
      );
    }
    if (progress <= 0.001) {
      return Stack(
        children: [tag(KaTag(label: l10n.lib2New, tone: KaTagTone.onArt))],
      );
    }
    return Stack(
      children: [
        Positioned(
          left: 7,
          right: 7,
          bottom: 7,
          child: LibraryProgressBar(
            value: progress,
            height: 3,
            track: Colors.black.withValues(alpha: 0.35),
          ),
        ),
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
