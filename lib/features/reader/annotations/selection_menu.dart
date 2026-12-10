import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/theme/ka_toast.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/highlight_color.dart';
import '../../../models/token.dart';
import '../../../providers.dart';
import 'annotation_painting.dart';
import 'lookup_service.dart';
import 'note_editor.dart';
import 'notes_export.dart';
import 'reader_selection.dart';

/// The localised name of a highlighter ink.
String highlightColorName(AppLocalizations l10n, HighlightColor c) =>
    switch (c) {
      HighlightColor.yellow => l10n.hlColorYellow,
      HighlightColor.green => l10n.hlColorGreen,
      HighlightColor.blue => l10n.hlColorBlue,
      HighlightColor.pink => l10n.hlColorPink,
      HighlightColor.purple => l10n.hlColorPurple,
    };

// ---- Placement -----------------------------------------------------------

/// Floats [child] (the action pill) next to [anchor] — the selection's
/// visible bounds in global coordinates: above it when there's room, else
/// below it (clear of the end handle's knob), else pinned inside the safe
/// area. Never off-screen, never under the notch or home indicator.
class SelectionMenuOverlay extends StatelessWidget {
  const SelectionMenuOverlay({
    super.key,
    required this.anchor,
    required this.child,
  });

  final Rect anchor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final overlayBox =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final local = overlayBox != null && overlayBox.hasSize
        ? Rect.fromPoints(
            overlayBox.globalToLocal(anchor.topLeft),
            overlayBox.globalToLocal(anchor.bottomRight),
          )
        : anchor;
    return CustomSingleChildLayout(
      delegate: SelectionMenuLayout(
        anchor: local,
        padding: MediaQuery.paddingOf(context),
      ),
      child: child,
    );
  }
}

/// Positions the selection menu; public so the placement rules are unit
/// testable on their own.
class SelectionMenuLayout extends SingleChildLayoutDelegate {
  SelectionMenuLayout({required this.anchor, required this.padding});

  final Rect anchor;
  final EdgeInsets padding;

  static const double margin = 12;

  /// Clearance above the first line (the start handle's knob lives there)
  /// and below the last (the end handle's knob).
  static const double gapAbove = 18;
  static const double gapBelow = 26;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(constraints.maxWidth - margin * 2, 400),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double x = (anchor.center.dx - childSize.width / 2).clamp(
      margin,
      math.max(margin, size.width - childSize.width - margin),
    );
    final minY = padding.top + margin;
    final maxY = size.height - padding.bottom - margin - childSize.height;
    final above = anchor.top - gapAbove - childSize.height;
    final below = anchor.bottom + gapBelow;
    final double y;
    if (above >= minY) {
      y = above;
    } else if (below <= maxY) {
      y = below;
    } else {
      y = minY;
    }
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(SelectionMenuLayout old) =>
      old.anchor != anchor || old.padding != padding;
}

/// The pill's entrance: a quick fade with a slight rise in scale, like the
/// system edit menus. Re-keyed to replay when the menu changes mode.
class SelectionMenuAppear extends StatelessWidget {
  const SelectionMenuAppear({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        // Announced the moment it appears, not once the fade is done.
        alwaysIncludeSemantics: true,
        child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
      ),
    );
  }
}

// ---- The pill ------------------------------------------------------------

/// The floating action pill: an ink row (five colour dots and the
/// underline style, plus Delete when editing) over a row of actions.
///
/// Creating: a dot highlights in that colour; "Highlight" uses the last
/// ink. Editing an existing highlight: the dots recolour it, Underline
/// toggles its style, and the action row offers its note.
class SelectionMenu extends StatelessWidget {
  const SelectionMenu({
    super.key,
    required this.editing,
    required this.lastColor,
    required this.onColor,
    required this.onHighlight,
    required this.onUnderline,
    required this.onNote,
    required this.onCopy,
    required this.onLookUp,
    required this.onTranslate,
    required this.onShare,
    required this.onSearch,
    required this.onBookmark,
    this.onDelete,
  });

  /// The highlight being edited; null while making a fresh selection.
  final Highlight? editing;
  final HighlightColor lastColor;
  final ValueChanged<HighlightColor> onColor;
  final VoidCallback onHighlight;
  final VoidCallback onUnderline;
  final VoidCallback onNote;
  final VoidCallback onCopy;
  final VoidCallback onLookUp;
  final VoidCallback onTranslate;
  final VoidCallback onShare;
  final VoidCallback onSearch;
  final VoidCallback onBookmark;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final edit = editing;
    final hasNote = edit?.note?.trim().isNotEmpty ?? false;

    final actions = <Widget>[
      if (edit == null)
        _ActionButton(
          icon: icons.highlighter,
          label: l10n.hlHighlight,
          tint: highlightStroke(lastColor, ka.brightness),
          onTap: onHighlight,
        ),
      _ActionButton(
        icon: icons.noteEdit,
        label: hasNote ? l10n.hlEditNote : l10n.hlNote,
        onTap: onNote,
      ),
      _ActionButton(icon: icons.copy, label: l10n.hlCopy, onTap: onCopy),
      _ActionButton(icon: icons.lookUp, label: l10n.hlLookUp, onTap: onLookUp),
      _ActionButton(
        icon: icons.translate,
        label: l10n.hlTranslate,
        onTap: onTranslate,
      ),
      _ActionButton(icon: icons.share, label: l10n.hlShare, onTap: onShare),
      _ActionButton(icon: icons.search, label: l10n.hlSearch, onTap: onSearch),
      _ActionButton(
        icon: icons.bookmark,
        label: l10n.hlBookmark,
        onTap: onBookmark,
      ),
    ];

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.hlSelectionMenu,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          decoration: BoxDecoration(
            color: ka.surfaceRaised,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ka.hairline),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: ka.brightness == Brightness.dark ? 0.5 : 0.16,
                ),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 6, 4),
                  child: Row(
                    children: [
                      for (final c in HighlightColor.values)
                        _ColorDot(
                          color: c,
                          selected:
                              edit != null && edit.color == c && !edit.underline,
                          label: l10n.hlColorSemantics(
                            highlightColorName(l10n, c),
                          ),
                          onTap: () => onColor(c),
                        ),
                      Container(
                        width: 1,
                        height: 22,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        color: ka.hairline,
                      ),
                      _IconToggle(
                        icon: icons.underline,
                        label: l10n.hlUnderline,
                        active: edit?.underline ?? false,
                        activeColor: highlightStroke(
                          edit?.color ?? lastColor,
                          ka.brightness,
                        ),
                        onTap: onUnderline,
                      ),
                      const Spacer(),
                      if (onDelete != null)
                        _IconToggle(
                          icon: icons.delete,
                          label: l10n.hlDelete,
                          active: false,
                          activeColor: ka.accent,
                          onTap: onDelete!,
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: ka.hairline),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  child: Row(children: actions),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.tint,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 58),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: tint ?? ka.ink),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  style: ka
                      .ui(size: 11, weight: FontWeight.w600)
                      .copyWith(color: ka.inkMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final HighlightColor color;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: color.ink,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? ka.surfaceRaised : Colors.transparent,
                  width: 2,
                ),
                boxShadow: [
                  if (selected)
                    BoxShadow(
                      color: highlightStroke(color, ka.brightness),
                      spreadRadius: 2,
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

class _IconToggle extends StatelessWidget {
  const _IconToggle({
    required this.icon,
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Semantics(
      button: true,
      toggled: active,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 20,
        child: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active
                ? activeColor.withValues(alpha: 0.18)
                : Colors.transparent,
          ),
          child: Icon(icon, size: 19, color: active ? activeColor : ka.ink),
        ),
      ),
    );
  }
}

// ---- Actions -------------------------------------------------------------

/// Carries out what the selection menu asks for. One instance per surface;
/// it reads the live selection, writes through the repository and talks to
/// the platform (clipboard, share sheet, dictionary).
class AnnotationActions {
  AnnotationActions({
    required this.ref,
    required this.context,
    required this.book,
    required this.tokens,
    required this.selection,
    required this.host,
    required this.anchor,
  });

  final WidgetRef ref;
  final BuildContext context;
  final Book book;
  final List<Token> tokens;
  final ReaderSelection selection;
  final AnnotationHost? host;

  /// The selection's visible bounds (global), for popovers.
  final Rect? Function() anchor;

  /// The highlight being edited, from the live list.
  Highlight? get editing {
    final id = selection.highlightId;
    if (id == null) return null;
    final list = ref.read(highlightsProvider(book.id)).value ?? const [];
    for (final h in list) {
      if (h.id == id) return h;
    }
    return null;
  }

  String get _passage {
    final r = selection.range;
    return r == null ? '' : passageText(tokens, r.start, r.end);
  }

  /// A single-word passage stripped of the punctuation glued to it
  /// ("Zephyr," → "Zephyr"), for the dictionary and search.
  String get _term {
    final p = _passage.trim();
    return p
        .replaceAll(
          RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true),
          '',
        )
        .trim();
  }

  AppLocalizations get _l10n => AppLocalizations.of(context)!;

  Widget buildMenu() => SelectionMenu(
    editing: editing,
    lastColor: ref.read(lastHighlightColorProvider),
    onColor: color,
    onHighlight: () => color(ref.read(lastHighlightColorProvider)),
    onUnderline: underline,
    onNote: note,
    onCopy: copy,
    onLookUp: lookUp,
    onTranslate: translate,
    onShare: share,
    onSearch: search,
    onBookmark: bookmark,
    onDelete: selection.isEditing ? delete : null,
  );

  Future<void> color(HighlightColor c) async {
    final range = selection.range;
    if (range == null) return;
    Haptics.tick();
    ref.read(lastHighlightColorProvider.notifier).set(c);
    final repo = ref.read(libraryRepositoryProvider);
    final edit = editing;
    if (edit != null) {
      await repo.updateHighlight(edit.id, color: c, underline: false);
      return;
    }
    final id = await repo.addHighlight(
      bookId: book.id,
      startToken: range.start,
      endToken: range.end,
      color: c,
    );
    await _adopt(id);
  }

  Future<void> underline() async {
    final range = selection.range;
    if (range == null) return;
    Haptics.tick();
    final repo = ref.read(libraryRepositoryProvider);
    final edit = editing;
    if (edit != null) {
      await repo.updateHighlight(edit.id, underline: !edit.underline);
      return;
    }
    final id = await repo.addHighlight(
      bookId: book.id,
      startToken: range.start,
      endToken: range.end,
      color: ref.read(lastHighlightColorProvider),
      underline: true,
    );
    await _adopt(id);
  }

  /// After creating, the menu stays up on the new highlight in edit mode
  /// so its ink can be changed straight away (merges may have widened it).
  Future<void> _adopt(int id) async {
    final h = await ref.read(libraryRepositoryProvider).getHighlight(id);
    if (h == null) return;
    selection.select(
      TokenRange(h.startToken, h.endToken),
      highlightId: h.id,
    );
  }

  Future<void> note() async {
    final range = selection.range;
    if (range == null) return;
    Haptics.tap();
    final repo = ref.read(libraryRepositoryProvider);
    var target = editing;
    if (target == null) {
      final id = await repo.addHighlight(
        bookId: book.id,
        startToken: range.start,
        endToken: range.end,
        color: ref.read(lastHighlightColorProvider),
      );
      target = await repo.getHighlight(id);
      if (target == null) return;
    }
    selection.clear();
    if (!context.mounted) return;
    final text = await showNoteEditor(
      context,
      quote: passageText(tokens, target.startToken, target.endToken),
      color: target.color,
      initialNote: target.note,
    );
    if (text == null) return;
    await repo.updateHighlight(target.id, note: Value(text));
  }

  Future<void> copy() async {
    final text = _passage;
    if (text.isEmpty) return;
    Haptics.tick();
    await Clipboard.setData(ClipboardData(text: text));
    selection.clear();
    if (context.mounted) {
      KaToast.show(context, message: _l10n.hlCopied, icon: context.icons.copy);
    }
  }

  Future<void> lookUp() => _platform(
    (s, rect) => s.lookUp(_term.isEmpty ? _passage : _term, anchor: rect),
    _l10n.hlLookupUnavailable,
  );

  Future<void> translate() => _platform(
    (s, rect) => s.translate(
      _passage,
      anchor: rect,
      targetLanguage: Localizations.localeOf(context).languageCode,
    ),
    _l10n.hlTranslateUnavailable,
  );

  Future<void> _platform(
    Future<bool> Function(LookupService, Rect?) call,
    String unavailable,
  ) async {
    if (selection.range == null) return;
    Haptics.tap();
    final rect = anchor();
    final service = ref.read(lookupServiceProvider);
    final future = call(service, rect);
    selection.clear();
    final ok = await future;
    if (!ok && context.mounted) {
      KaToast.show(context, message: unavailable, icon: context.icons.info);
    }
  }

  Future<void> share() async {
    final text = _passage;
    if (text.isEmpty) return;
    Haptics.tap();
    final rect = anchor();
    final shareFn = ref.read(shareTextProvider);
    selection.clear();
    await shareFn(
      shareText(quote: text, title: book.title, author: book.author),
      subject: book.title,
      origin: rect,
    );
  }

  void search() {
    final term = _term.isEmpty ? _passage : _term;
    if (term.isEmpty) return;
    Haptics.tap();
    selection.clear();
    host?.onSearch(term.length > 80 ? term.substring(0, 80) : term);
  }

  Future<void> bookmark() async {
    final range = selection.range;
    if (range == null) return;
    Haptics.press();
    final words = passageText(
      tokens,
      range.start,
      math.min(tokens.length, math.max(range.end, range.start + 18)),
      paragraphBreak: ' ',
      lineBreak: ' ',
    );
    selection.clear();
    await ref
        .read(libraryRepositoryProvider)
        .addBookmark(
          bookId: book.id,
          tokenIndex: range.start,
          preview: words.length <= 96 ? words : '${words.substring(0, 96)}…',
        );
    if (context.mounted) {
      KaToast.show(
        context,
        message: _l10n.bookmarkAdded,
        icon: context.icons.bookmarkFilled,
      );
    }
  }

  Future<void> delete() async {
    final h = editing;
    if (h == null) return;
    Haptics.tick();
    final repo = ref.read(libraryRepositoryProvider);
    selection.clear();
    await repo.removeHighlight(h.id);
    if (!context.mounted) return;
    KaToast.show(
      context,
      message: _l10n.hlHighlightRemoved,
      icon: context.icons.delete,
      actionLabel: _l10n.undo,
      onAction: () => unawaited(
        repo.addHighlight(
          bookId: h.bookId,
          startToken: h.startToken,
          endToken: h.endToken,
          color: h.color,
          underline: h.underline,
          note: h.note,
        ),
      ),
    );
  }
}
