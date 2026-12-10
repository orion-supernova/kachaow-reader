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
import '../../../core/ui/ka_ui.dart';
import '../../../data/db/app_database.dart';
import '../../../l10n/app_localizations.dart';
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
        maxWidth: math.min(constraints.maxWidth - margin * 2, 560),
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

/// The capsule's own colours: a deep ink surface in every theme, so it
/// reads as a tool floating over the page rather than part of it.
class _PillColors {
  const _PillColors(this.ka);

  final KaTheme ka;

  bool get _dark => ka.brightness == Brightness.dark;

  Color get surface =>
      _dark ? const Color(0xFF2E2E37) : const Color(0xFF26211C);
  Color get text => const Color(0xFFF7F3EC);
  Color get muted => const Color(0xFFF7F3EC).withValues(alpha: 0.62);
  Color get rule => Colors.white.withValues(alpha: _dark ? 0.1 : 0.12);
  Color get press => Colors.white.withValues(alpha: 0.1);
}

/// The floating selection menu: a dark capsule with the five inks (and
/// the underline style, plus Delete when editing) over a row of labelled
/// actions that scrolls sideways when it doesn't fit.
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
    final pill = _PillColors(ka);
    final l10n = AppLocalizations.of(context)!;
    final icons = context.icons;
    final edit = editing;
    final hasNote = edit?.note?.trim().isNotEmpty ?? false;

    final actions = <Widget>[
      if (edit == null)
        _ActionButton(
          label: l10n.hlHighlight,
          dot: lastColor.ink,
          onTap: onHighlight,
        ),
      _ActionButton(
        label: hasNote ? l10n.hlEditNote : l10n.hlNote,
        onTap: onNote,
      ),
      _ActionButton(label: l10n.hlCopy, onTap: onCopy),
      _ActionButton(label: l10n.hlLookUp, onTap: onLookUp),
      _ActionButton(label: l10n.hlTranslate, onTap: onTranslate),
      _ActionButton(label: l10n.hlShare, onTap: onShare),
      _ActionButton(label: l10n.hlSearch, onTap: onSearch),
      _ActionButton(label: l10n.hlBookmark, onTap: onBookmark),
    ];
    final separated = <Widget>[
      for (final (i, a) in actions.indexed) ...[
        if (i > 0) Container(width: 0.6, height: 18, color: pill.rule),
        a,
      ],
    ];

    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.hlSelectionMenu,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: ka.brightness == Brightness.dark ? 0.55 : 0.22,
                ),
                blurRadius: 28,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: pill.surface,
              child: DefaultTextStyle(
                style: ka.ui(size: 14.5, color: pill.text),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 4, 4),
                      child: Row(
                        children: [
                          for (final c in HighlightColor.values)
                            _ColorDot(
                              color: c,
                              ring: pill.text,
                              selected:
                                  edit != null &&
                                  edit.color == c &&
                                  !edit.underline,
                              label: l10n.hlColorSemantics(
                                highlightColorName(l10n, c),
                              ),
                              onTap: () => onColor(c),
                            ),
                          Container(
                            width: 0.6,
                            height: 20,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            color: pill.rule,
                          ),
                          _IconToggle(
                            icon: icons.underline,
                            label: l10n.hlUnderline,
                            active: edit?.underline ?? false,
                            color: pill.text,
                            activeColor: (edit?.color ?? lastColor).ink,
                            onTap: onUnderline,
                          ),
                          const Spacer(),
                          if (onDelete != null)
                            _IconToggle(
                              icon: icons.delete,
                              label: l10n.hlDelete,
                              active: false,
                              color: pill.text,
                              activeColor: ka.accent,
                              onTap: onDelete!,
                            ),
                        ],
                      ),
                    ),
                    Container(height: 0.6, color: pill.rule),
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(
                        colors: [
                          Colors.white,
                          Colors.white,
                          Colors.transparent,
                        ],
                        stops: [0, 0.9, 1],
                      ).createShader(r),
                      blendMode: BlendMode.dstIn,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(4, 0, 20, 0),
                        child: Row(children: separated),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, required this.onTap, this.dot});

  final String label;
  final VoidCallback onTap;

  /// A small ink dot before the label (Highlight shows the ink it'll use).
  final Color? dot;

  @override
  Widget build(BuildContext context) {
    final pill = _PillColors(KaTheme.of(context));
    return KaPressable(
      onTap: onTap,
      semanticLabel: label,
      pressedScale: 0.94,
      pressedOpacity: 0.6,
      hoverColor: pill.press,
      borderRadius: BorderRadius.circular(10),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dot != null) ...[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                label,
                maxLines: 1,
                style: DefaultTextStyle.of(
                  context,
                ).style.copyWith(fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.ring,
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final HighlightColor color;
  final Color ring;
  final bool selected;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: KaPressable(
        onTap: onTap,
        pressedScale: 0.85,
        haptic: false,
        hoverColor: Colors.transparent,
        child: SizedBox(
          width: 38,
          height: 40,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              width: selected ? 28 : 24,
              height: selected ? 28 : 24,
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? ring : Colors.transparent,
                  width: 2,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: color.ink,
                  shape: BoxShape.circle,
                ),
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
    required this.color,
    required this.activeColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final Color color;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: active,
      label: label,
      excludeSemantics: true,
      child: KaPressable(
        onTap: onTap,
        tooltip: label,
        pressedScale: 0.85,
        haptic: false,
        hoverColor: Colors.transparent,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? activeColor.withValues(alpha: 0.22)
                    : Colors.transparent,
              ),
              child: Icon(
                icon,
                size: 18,
                color: active ? activeColor : color,
              ),
            ),
          ),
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
