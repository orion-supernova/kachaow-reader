import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format/letter_case.dart';
import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import 'book_typography.dart';
import 'line_guide_menu.dart';
import '../audio/sleep_timer_sheet.dart';
import 'reader_icons.dart';
import 'reader_sheet_kit.dart';
import 'sleep_timer.dart';
import 'wpm_gauge.dart';

/// The four reading surfaces as the reader presents them: one picker,
/// four plain names. (Guided is Ka-Chaow's book style under the hood.)
enum ReaderSurface { read, listen, guided, kaChaow }

/// The surface shown for a stored mode + Ka-Chaow style.
ReaderSurface readerSurfaceOf(ReaderMode mode, KaChaowStyle style) =>
    switch (mode) {
      ReaderMode.normal => ReaderSurface.read,
      ReaderMode.audio => ReaderSurface.listen,
      ReaderMode.kaChaow =>
        style == KaChaowStyle.book
            ? ReaderSurface.guided
            : ReaderSurface.kaChaow,
    };

/// The surface's name, as the mode picker shows it.
String readerSurfaceLabel(AppLocalizations l10n, ReaderSurface s) =>
    switch (s) {
      ReaderSurface.read => l10n.readingModeNormal,
      ReaderSurface.listen => l10n.readingModeAudio,
      ReaderSurface.guided => l10n.readingModeBook,
      ReaderSurface.kaChaow => l10n.readingModeKaChaow,
    };

/// The surface's glyph.
IconData readerSurfaceIcon(BuildContext context, ReaderSurface s) {
  final icons = context.icons;
  return switch (s) {
    ReaderSurface.read => icons.readPages,
    ReaderSurface.listen => icons.catSound,
    ReaderSurface.guided => icons.book,
    ReaderSurface.kaChaow => icons.focusCrosshair,
  };
}

// ---------------------------------------------------------------------------
// Title band (top)
// ---------------------------------------------------------------------------

/// The reader's top band, set where a page prints its running head: a
/// strip of the page's own paper ruled off from the text by a hairline
/// ([KaBand]), the close glyph at the leading edge (or, while listening
/// in the dock, the glyph that shrinks the book to the mini-player), the
/// book in small capitals and its chapter in italic in one quiet line, and
/// bare ink glyphs at the trailing edge (Ask, or the voice while
/// listening). The line itself takes no touch: the page keeps the screen,
/// and on macOS the strip around it stays the window's drag area.
///
/// While the Line Guide is on ([onLineGuide] set), the line reads "Line
/// Guide: On" instead, as in Apple Books, and that label (only) takes a
/// tap: it opens the guide's menu.
class ReaderTitleLine extends StatelessWidget {
  const ReaderTitleLine({
    super.key,
    required this.title,
    this.chapter,
    this.onLineGuide,
    this.leading,
    this.trailing = const [],
  });

  final String title;
  final String? chapter;

  /// Opens the Line Guide menu, under the given anchor (the label's
  /// global rect). Null while the guide is off.
  final void Function(Rect? anchor)? onLineGuide;

  /// The glyph at the leading edge (see [ReaderTopButton]).
  final Widget? leading;

  /// Glyphs at the trailing edge, in order.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final cap = chapter?.trim();
    final showCap = cap != null && cap.isNotEmpty && cap != title.trim();
    final pad = MediaQuery.paddingOf(context);
    final guide = onLineGuide != null;
    final fade = KaMotion.duration(context, KaMotion.quick);
    final hasButtons = leading != null || trailing.isNotEmpty;
    // Glyphs sit close to the edges; a bare title keeps the page margin.
    final edge = hasButtons ? KaSpace.xs : KaSpace.xxl + KaSpace.xs;
    final line = IgnorePointer(
      child: Semantics(
        container: true,
        header: true,
        label: showCap ? '$title, $cap' : title,
        child: ExcludeSemantics(
          child: LayoutBuilder(
            // The chapter keeps up to 45% of the line; the title has the
            // rest, and only what doesn't fit is elided.
            builder: (context, c) => AnimatedOpacity(
              opacity: guide || c.maxWidth < 72 ? 0 : 1,
              duration: fade,
              curve: KaMotion.standard,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      context.upper(title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ka.smallCaps(size: 12, color: ka.inkMuted),
                    ),
                  ),
                  if (showCap) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KaSpace.s,
                      ),
                      child: KaPivotDot(size: 3, color: ka.inkFaint),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: c.maxWidth * 0.45),
                      child: Text(
                        cap,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka.serif(
                          size: 13.5,
                          color: ka.inkMuted,
                          style: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final trailingRow = trailing.isEmpty
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: trailing);
    final center = Stack(
      alignment: Alignment.center,
      children: [line, _guideLabel(guide, fade)],
    );
    return Stack(
      children: [
        // The band's paper and rule cover the page's own running head;
        // only the glyphs take touches.
        Positioned.fill(
          child: IgnorePointer(
            child: KaBand(
              color: ka.readerCanvas,
              child: const SizedBox.expand(),
            ),
          ),
        ),
        Padding(
          // With glyphs, the bar sits a few points down: the very top edge
          // stays the page's (a drag from it curls the page by its corner).
          padding: EdgeInsets.fromLTRB(
            pad.left + edge,
            pad.top + (hasButtons ? KaSpace.xs + KaSpace.xxs : 0),
            pad.right + edge,
            KaSpace.xs,
          ),
          child: SizedBox(
            height: kBookHeaderBand,
            child: hasButtons
                ? _TopBarLayout(
                    leading: leading ?? const SizedBox.shrink(),
                    title: center,
                    trailing: trailingRow ?? const SizedBox.shrink(),
                  )
                : center,
          ),
        ),
      ],
    );
  }

  Widget _guideLabel(bool guide, Duration fade) => IgnorePointer(
    ignoring: !guide,
    child: AnimatedOpacity(
      opacity: guide ? 1 : 0,
      duration: fade,
      curve: KaMotion.standard,
      child: guide
          ? LineGuideStatusLabel(onTap: onLineGuide!)
          : const SizedBox.shrink(),
    ),
  );
}

/// Lays out the top bar: [leading] and [trailing] at their natural widths
/// at the edges, and [title] centred on the bar in the room left between
/// them (equal on both sides, so it sits on the page's centre line).
class _TopBarLayout extends StatelessWidget {
  const _TopBarLayout({
    required this.leading,
    required this.title,
    required this.trailing,
  });

  final Widget leading;
  final Widget title;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return CustomMultiChildLayout(
      delegate: _TopBarDelegate(),
      children: [
        LayoutId(id: _TopSlot.leading, child: leading),
        LayoutId(id: _TopSlot.trailing, child: trailing),
        LayoutId(id: _TopSlot.title, child: title),
      ],
    );
  }
}

enum _TopSlot { leading, title, trailing }

class _TopBarDelegate extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final loose = BoxConstraints.loose(size);
    final l = layoutChild(_TopSlot.leading, loose);
    final t = layoutChild(_TopSlot.trailing, loose);
    positionChild(_TopSlot.leading, Offset(0, (size.height - l.height) / 2));
    positionChild(
      _TopSlot.trailing,
      Offset(size.width - t.width, (size.height - t.height) / 2),
    );
    final side = math.max(l.width, t.width) + 6;
    final w = math.max(0.0, size.width - side * 2);
    layoutChild(
      _TopSlot.title,
      BoxConstraints.tightFor(width: w, height: size.height),
    );
    positionChild(_TopSlot.title, Offset(side, 0));
  }

  @override
  bool shouldRelayout(_TopBarDelegate oldDelegate) => false;
}

/// One control of the reader's top band: a bare ink glyph ([KaIconButton])
/// with a full touch target, or, with a [label], the glyph and a word (for
/// the few actions worth naming, such as the voice while listening).
class ReaderTopButton extends StatelessWidget {
  const ReaderTopButton({
    super.key,
    this.icon,
    this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.label,
  });

  final IconData? icon;

  /// A drawn mark in place of [icon] (Ask's margin note, close).
  final Widget? glyph;
  final String tooltip;
  final VoidCallback? onPressed;

  /// A short word beside the glyph.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final word = label;
    if (word == null) {
      return ReaderPanelAnchor(
        child: KaIconButton(
          icon: icon ?? context.icons.more,
          glyph: glyph,
          tooltip: tooltip,
          onPressed: onPressed,
          size: 38,
          iconSize: 20,
        ),
      );
    }
    final ink = onPressed == null ? ka.inkFaint : ka.ink;
    return ReaderPanelAnchor(
      child: KaPressable(
        onTap: onPressed,
        pressedScale: 0.94,
        tooltip: tooltip,
        semanticLabel: tooltip,
        hoverColor: Colors.transparent,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: KaA11y.minTarget(context)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (glyph case final g?)
                    IconTheme.merge(
                      data: IconThemeData(color: ink, size: 19),
                      child: g,
                    )
                  else
                    Icon(icon, size: 18, color: ink),
                  const SizedBox(width: KaSpace.s - 2),
                  Text(
                    word,
                    maxLines: 1,
                    // The band has a fixed height: the word grows only a
                    // little with large text (the tooltip says it in full).
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.2),
                    style: ka.ui(size: 14, weight: FontWeight.w600, color: ink),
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

// ---------------------------------------------------------------------------
// Action band (bottom)
// ---------------------------------------------------------------------------

/// The reader's controls, down where the thumb rests: a row of bare ink
/// glyphs on the bottom band. The reading mode leads at the start (its
/// glyph, and its name where there's room); then Contents, Aa and the
/// bookmark (or, while pacing, the scrub lock); full screen and the menu
/// (…) close the row at the trailing edge, the menu last, in the bottom
/// right corner. Where a caller still passes [onClose] (narrow layouts,
/// older call sites) the close glyph leads the row. Too narrow for all of
/// it, full screen steps into the menu (where it always is too).
class ReaderActionBar extends StatelessWidget {
  const ReaderActionBar({
    super.key,
    required this.surface,
    required this.onPickMode,
    required this.onContents,
    required this.onAppearance,
    this.onClose,
    this.onMenu,
    this.modeButtonKey,
    this.onToggleBookmark,
    this.bookmarked = false,
    this.positionLocked = false,
    this.onToggleLock,
    this.onToggleFullscreen,
    this.fullscreen = false,
  });

  final ReaderSurface surface;
  final VoidCallback? onClose;

  /// Opens the mode picker, given the mode button's rect on screen.
  final void Function(Rect anchor) onPickMode;
  final VoidCallback onContents;
  final VoidCallback onAppearance;
  final VoidCallback? onMenu;
  final Key? modeButtonKey;

  /// Read mode: the bookmark ribbon. Null on the pacing surfaces, which
  /// get the scrub lock ([onToggleLock]) in its place.
  final VoidCallback? onToggleBookmark;
  final bool bookmarked;
  final bool positionLocked;
  final VoidCallback? onToggleLock;
  final VoidCallback? onToggleFullscreen;
  final bool fullscreen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final glyphs = context.readerGlyphs;
    final icons = context.icons;

    Widget btn(
      IconData icon,
      String tooltip,
      VoidCallback? onTap, {
      bool selected = false,
    }) => ReaderPanelAnchor(
      child: KaIconButton(
        icon: icon,
        tooltip: tooltip,
        onPressed: onTap,
        selected: selected,
        size: 38,
        iconSize: 20,
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        // Every glyph needs ~44pt: below ~340pt (or ~380 with close) full
        // screen moves to the menu. Wide windows name the mode too.
        final roomy = c.maxWidth >= (onClose == null ? 336 : 380);
        final wide = c.maxWidth >= 400;
        final head = <Widget>[
          if (onClose != null)
            ReaderPanelAnchor(
              child: KaIconButton(
                icon: icons.close,
                glyph: const KaMark.close(),
                tooltip: l10n.rc2CloseBook,
                size: 38,
                iconSize: 19,
                onPressed: onClose,
              ),
            ),
          ReaderModeButton(
            key: modeButtonKey,
            surface: surface,
            showLabel: wide,
            onPressed: onPickMode,
          ),
        ];
        final tail = <Widget>[
          btn(glyphs.contents, l10n.readerContents, onContents),
          btn(glyphs.appearance, l10n.readerAppearance, onAppearance),
          if (onToggleBookmark != null)
            btn(
              bookmarked ? icons.bookmarkFilled : icons.bookmark,
              bookmarked ? l10n.readerRemoveBookmark : l10n.readerBookmarkPage,
              () {
                Haptics.press();
                onToggleBookmark!();
              },
              selected: bookmarked,
            )
          else if (onToggleLock != null)
            btn(
              positionLocked ? icons.lock : icons.lockOpen,
              positionLocked ? l10n.tooltipScrubLocked : l10n.tooltipLockScrub,
              () {
                Haptics.tick();
                onToggleLock!();
              },
              selected: positionLocked,
            ),
          if (onToggleFullscreen != null && roomy)
            btn(
              fullscreen ? glyphs.exitFullscreen : glyphs.enterFullscreen,
              fullscreen ? l10n.rc2ExitFullscreen : l10n.rc2EnterFullscreen,
              // Never lit: while full screen is on, the bar only shows as a
              // peek, and then this button is the way out (the exit glyph
              // says so), not an "active" mode.
              onToggleFullscreen,
            ),
          if (onMenu != null) btn(icons.more, l10n.readerMenu, onMenu),
        ];
        // The mode at the start, the glyphs gathered at the trailing edge so
        // the menu lands in the bottom-right corner. Text scaled past what
        // fits (or a narrow window) shrinks the row rather than clipping a
        // glyph.
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: math.max(0, c.maxWidth)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: head),
                const SizedBox(width: KaSpace.s),
                Row(mainAxisSize: MainAxisSize.min, children: tail),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The reading-mode control at the start of the action band: the mode's
/// glyph in ink, its name in small capitals where there is room, and a
/// fine caret saying it opens a choice.
class ReaderModeButton extends StatelessWidget {
  const ReaderModeButton({
    super.key,
    required this.surface,
    required this.onPressed,
    this.showLabel = false,
  });

  final ReaderSurface surface;
  final void Function(Rect anchor) onPressed;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final label = readerSurfaceLabel(l10n, surface);
    return KaPressable(
      onTap: () {
        final box = context.findRenderObject() as RenderBox?;
        onPressed(
          box == null || !box.hasSize
              ? Rect.zero
              : box.localToGlobal(Offset.zero) & box.size,
        );
      },
      pressedScale: 0.94,
      tooltip: l10n.tooltipReadingMode,
      semanticLabel: l10n.rx4ModeButton(label),
      hoverColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: KaA11y.minTarget(context),
          minWidth: KaA11y.minTarget(context),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.s),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Nothing moves on the page: the glyph simply changes.
              Icon(
                readerSurfaceIcon(context, surface),
                key: ValueKey(surface),
                size: 20,
                color: ka.ink,
              ),
              if (showLabel) ...[
                const SizedBox(width: KaSpace.s),
                Text(
                  context.upper(label),
                  maxLines: 1,
                  style: ka.smallCaps(size: 12.5, color: ka.ink),
                ),
              ],
              const SizedBox(width: KaSpace.xs),
              Icon(context.icons.chevronDown, size: 11, color: ka.inkMuted),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mode picker
// ---------------------------------------------------------------------------

/// Opens the reading-mode picker: a paper popover ([showKaPopover]) rising
/// from the mode button ([anchor], global) with the four ways to read,
/// each named and explained in a line, and in Ka-Chaow its own choice of
/// one word or a whole sentence beneath. Keyboard: Tab / ↑ ↓ move, Return
/// picks, 1–4 pick directly, Esc closes.
Future<void> showReaderModePicker(
  BuildContext context, {
  required Rect anchor,
  required ReaderSurface current,
  required ValueChanged<ReaderSurface> onPick,
  KaChaowStyle? flashStyle,
  ValueChanged<KaChaowStyle>? onFlashStyle,
}) {
  return showKaPopover<void>(
    context,
    anchor: anchor,
    maxWidth: 340,
    barrierColor: KaTheme.of(context).scrim,
    builder: (popContext) {
      void close() => Navigator.of(popContext).pop();
      return ReaderModePicker(
        current: current,
        onPick: (s) {
          close();
          if (s != current) onPick(s);
        },
        flashStyle: flashStyle,
        onFlashStyle: onFlashStyle == null
            ? null
            : (s) {
                close();
                onFlashStyle(s);
              },
      );
    },
  );
}

/// The mode picker's content (see [showReaderModePicker]): a small-caps
/// heading over a section rule, the four modes as entries in an index,
/// the current one led by the pivot dot.
class ReaderModePicker extends StatelessWidget {
  const ReaderModePicker({
    super.key,
    required this.current,
    required this.onPick,
    this.flashStyle,
    this.onFlashStyle,
  });

  final ReaderSurface current;
  final ValueChanged<ReaderSurface> onPick;
  final KaChaowStyle? flashStyle;
  final ValueChanged<KaChaowStyle>? onFlashStyle;

  static bool get _desktop =>
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    String desc(ReaderSurface s) => switch (s) {
      ReaderSurface.read => l10n.readerReadModeDesc,
      ReaderSurface.listen => l10n.readerListenModeDesc,
      ReaderSurface.guided => l10n.rx4ModeGuidedDesc,
      ReaderSurface.kaChaow => l10n.rx4ModeKaChaowDesc,
    };
    final style = flashStyle;
    final pickStyle = onFlashStyle;
    final showStyle =
        current == ReaderSurface.kaChaow && style != null && pickStyle != null;
    final rows = <Widget>[];
    for (final (i, s) in ReaderSurface.values.indexed) {
      if (i > 0) {
        rows.add(
          const KaRule.hairline(indent: KaSpace.l, endIndent: KaSpace.l),
        );
      }
      rows.add(
        _ModeRow(
          surface: s,
          description: desc(s),
          selected: s == current,
          shortcut: _desktop ? (mac ? '⌘${i + 1}' : 'Ctrl ${i + 1}') : null,
          onTap: () => onPick(s),
        ),
      );
    }
    return Shortcuts(
      shortcuts: {
        const SingleActivator(LogicalKeyboardKey.arrowDown):
            const NextFocusIntent(),
        const SingleActivator(LogicalKeyboardKey.arrowUp):
            const PreviousFocusIntent(),
        for (final (i, key) in const [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
        ].indexed)
          SingleActivator(key): _PickIntent(ReaderSurface.values[i]),
      },
      child: Actions(
        actions: {
          _PickIntent: CallbackAction<_PickIntent>(
            onInvoke: (i) {
              onPick(i.surface);
              return null;
            },
          ),
        },
        child: FocusScope(
          autofocus: true,
          child: Semantics(
            explicitChildNodes: true,
            label: l10n.tooltipReadingMode,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      KaSpace.l,
                      KaSpace.s,
                      KaSpace.l,
                      KaSpace.s,
                    ),
                    child: KaSmallCaps(
                      l10n.tooltipReadingMode,
                      header: true,
                      color: ka.inkMuted,
                    ),
                  ),
                  KaRule.section(
                    indent: KaSpace.l,
                    endIndent: KaSpace.l,
                    color: ka.ink.withValues(alpha: ka.isDark ? 0.5 : 0.7),
                  ),
                  ...rows,
                  if (showStyle)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        KaSpace.l,
                        KaSpace.xs,
                        KaSpace.l,
                        KaSpace.s,
                      ),
                      child: Semantics(
                        label: l10n.rc2FlashStyle,
                        container: true,
                        child: KaSegmented<KaChaowStyle>(
                          height: 34,
                          value: style == KaChaowStyle.book
                              ? KaChaowStyle.word
                              : style,
                          options: [
                            (KaChaowStyle.word, l10n.readingModeWord),
                            (KaChaowStyle.sentence, l10n.readingModeSentence),
                          ],
                          onChanged: pickStyle,
                        ),
                      ),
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

class _PickIntent extends Intent {
  const _PickIntent(this.surface);
  final ReaderSurface surface;
}

/// One way to read: its glyph in ink, its name, a line of explanation in
/// italic; the current one led by the pivot dot in the margin.
class _ModeRow extends StatelessWidget {
  const _ModeRow({
    required this.surface,
    required this.description,
    required this.selected,
    required this.onTap,
    this.shortcut,
  });

  final ReaderSurface surface;
  final String description;
  final bool selected;
  final VoidCallback onTap;
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final name = readerSurfaceLabel(l10n, surface);
    return KaPressable(
      onTap: onTap,
      pressedScale: 1,
      pressedOpacity: 0.55,
      selected: selected,
      semanticLabel: '$name. $description',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          KaSpace.l,
          KaSpace.m,
          KaSpace.l,
          KaSpace.m,
        ),
        child: ExcludeSemantics(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: KaSpace.l,
                child: selected
                    ? const Padding(
                        padding: EdgeInsets.only(top: KaSpace.s),
                        child: KaPivotDot(size: KaRules.dot - 1),
                      )
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.only(top: KaSpace.xxs),
                child: Icon(
                  readerSurfaceIcon(context, surface),
                  size: 19,
                  color: selected ? ka.ink : ka.inkMuted,
                ),
              ),
              const SizedBox(width: KaSpace.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      style: ka
                          .serif(size: 17)
                          .copyWith(
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            height: 1.2,
                          ),
                    ),
                    const SizedBox(height: KaSpace.xxs),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ka.marginNoteSmall,
                    ),
                  ],
                ),
              ),
              if (shortcut != null) ...[
                const SizedBox(width: KaSpace.s),
                Text(
                  shortcut!,
                  style: ka.tabular(ka.smallCaps(size: 11, color: ka.inkFaint)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Read mode's layout switch: turn pages, or scroll one continuous page.
/// The shared [KaSegmented]: two words over a hairline, the dot under the
/// chosen one.
class ReaderLayoutToggle extends StatelessWidget {
  const ReaderLayoutToggle({
    super.key,
    required this.scrolling,
    required this.onChanged,
    this.width = 172,
  });

  final bool scrolling;
  final ValueChanged<bool> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.rc2LayoutLabel,
      container: true,
      child: SizedBox(
        width: width,
        child: KaSegmented<bool>(
          height: 34,
          value: scrolling,
          onChanged: onChanged,
          options: [(false, l10n.rc2LayoutPages), (true, l10n.rc2LayoutScroll)],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Scrubber
// ---------------------------------------------------------------------------

/// The reader's position scrubber, drawn like every progress line in the
/// app: a hairline track, the distance read in ink, and the pivot dot at
/// its end, which swells a little under the pointer or finger. Null
/// [onChanged] = locked: the same line, quieter, the dot hollow.
class ReaderScrubber extends StatefulWidget {
  const ReaderScrubber({
    super.key,
    required this.value,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.semanticLabel,
    this.semanticValue,
  });

  /// 0–1.
  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final String? semanticLabel;
  final String? semanticValue;

  @override
  State<ReaderScrubber> createState() => _ReaderScrubberState();
}

class _ReaderScrubberState extends State<ReaderScrubber> {
  bool _hover = false;
  bool _drag = false;
  bool _focus = false;

  bool get _enabled => widget.onChanged != null;

  double _at(double dx, double w) {
    const inset = 9.0;
    return ((dx - inset) / math.max(1, w - inset * 2)).clamp(0.0, 1.0);
  }

  void _nudge(double by) {
    if (!_enabled) return;
    final v = (widget.value + by).clamp(0.0, 1.0);
    widget.onChangeStart?.call(widget.value);
    widget.onChanged!(v);
    widget.onChangeEnd?.call(v);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final rest = ka.hairline;
    final fill = _enabled ? ka.ink : ka.inkFaint;
    final big = _enabled && (_hover || _drag || _focus);
    final knob = big ? 15.0 : KaRules.progressDot + 3;
    final track = big ? KaRules.rule + 0.5 : KaRules.rule;
    final move = KaMotion.duration(context, KaMotion.quick);
    final f = widget.value.clamp(0.0, 1.0);
    // The track is thin; the hit band around it is a full touch target.
    final band = KaA11y.minTarget(context);

    Widget bar = LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        const inset = 9.0;
        final usable = math.max(0.0, w - inset * 2);
        final x = inset + usable * f;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled
              ? (d) {
                  widget.onChangeStart?.call(widget.value);
                  widget.onChanged!(_at(d.localPosition.dx, w));
                }
              : null,
          onTapUp: _enabled
              ? (d) => widget.onChangeEnd?.call(_at(d.localPosition.dx, w))
              : null,
          onHorizontalDragStart: _enabled
              ? (d) {
                  setState(() => _drag = true);
                  widget.onChangeStart?.call(widget.value);
                  widget.onChanged!(_at(d.localPosition.dx, w));
                }
              : null,
          onHorizontalDragUpdate: _enabled
              ? (d) => widget.onChanged!(_at(d.localPosition.dx, w))
              : null,
          onHorizontalDragEnd: _enabled
              ? (_) {
                  setState(() => _drag = false);
                  widget.onChangeEnd?.call(widget.value);
                }
              : null,
          child: SizedBox(
            height: band,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                Positioned(
                  left: inset,
                  right: inset,
                  child: AnimatedContainer(
                    duration: move,
                    height: KaRules.hairline,
                    color: rest,
                  ),
                ),
                Positioned(
                  left: inset,
                  width: math.max(0.0, x - inset),
                  child: AnimatedContainer(
                    duration: move,
                    height: track,
                    color: fill,
                  ),
                ),
                AnimatedPositioned(
                  duration: move,
                  curve: KaMotion.standard,
                  left: x - knob / 2,
                  width: knob,
                  height: knob,
                  top: band / 2 - knob / 2,
                  // The line ends in the pivot dot, as every progress line
                  // does; hollow while the position is locked.
                  child: KaPivotDot(size: knob, hollow: !_enabled),
                ),
              ],
            ),
          ),
        );
      },
    );

    bar = Focus(
      canRequestFocus: _enabled,
      onFocusChange: (v) => setState(() => _focus = v),
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
          return KeyEventResult.ignored;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
          _nudge(0.01);
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
          _nudge(-0.01);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: bar,
      ),
    );

    String pct(double v) => '${(v * 100).round()}%';
    return Semantics(
      slider: true,
      enabled: _enabled,
      label: widget.semanticLabel,
      value: widget.semanticValue ?? pct(f),
      increasedValue: _enabled ? pct((f + 0.01).clamp(0, 1)) : null,
      decreasedValue: _enabled ? pct((f - 0.01).clamp(0, 1)) : null,
      onIncrease: _enabled ? () => _nudge(0.01) : null,
      onDecrease: _enabled ? () => _nudge(-0.01) : null,
      child: bar,
    );
  }
}

// ---------------------------------------------------------------------------
// Progress readout
// ---------------------------------------------------------------------------

/// Kindle-style progress readout: tap to cycle percentage → time left in
/// book → time left in chapter (skipped when the book has no headings).
/// The choice persists in settings.
class _ProgressChip extends ConsumerStatefulWidget {
  const _ProgressChip({required this.controller, this.paceWpm});

  final RsvpController controller;

  /// Listen: the pace heard (time left is spoken time). Null: the target.
  final int Function()? paceWpm;

  @override
  ConsumerState<_ProgressChip> createState() => _ProgressChipState();
}

class _ProgressChipState extends ConsumerState<_ProgressChip> {
  /// Token index where each chapter (heading paragraph) starts, ascending.
  late final List<int> _chapterStarts;

  @override
  void initState() {
    super.initState();
    final tokens = widget.controller.tokens;
    _chapterStarts = <int>[
      for (var i = 0; i < tokens.length; i++)
        if (tokens[i].isHeading && (i == 0 || !tokens[i - 1].isHeading)) i,
    ];
  }

  void _cycle() {
    final current = ref.read(settingsProvider).progressDisplay;
    var next = ProgressDisplay
        .values[(current.index + 1) % ProgressDisplay.values.length];
    // No headings → no chapters to time; skip that stop on the dial.
    if (next == ProgressDisplay.chapterTimeLeft && _chapterStarts.isEmpty) {
      next = ProgressDisplay.percent;
    }
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(progressDisplay: next));
  }

  /// Minutes to read [words] at the current target pace, as a compact label.
  String _minutes(int words) {
    final l10n = AppLocalizations.of(context)!;
    final wpm = widget.paceWpm?.call() ?? widget.controller.settings.targetWpm;
    final mins = (words / (wpm <= 0 ? 250 : wpm)).ceil();
    if (mins < 1) return '<1${l10n.unitMinuteShort}';
    if (mins < 60) return '$mins${l10n.unitMinuteShort}';
    return '${mins ~/ 60}${l10n.unitHourShort} '
        '${(mins % 60).toString().padLeft(2, '0')}${l10n.unitMinuteShort}';
  }

  String _label(ProgressDisplay display, int index) {
    final c = widget.controller;
    final l10n = AppLocalizations.of(context)!;
    switch (display) {
      case ProgressDisplay.percent:
        return '${(c.progress * 100).toStringAsFixed(0)}%';
      case ProgressDisplay.bookTimeLeft:
        return l10n.timeLeftLabel(_minutes(c.length - 1 - index));
      case ProgressDisplay.chapterTimeLeft:
        // First chapter start strictly after the current position.
        var lo = 0, hi = _chapterStarts.length;
        while (lo < hi) {
          final mid = (lo + hi) >> 1;
          if (_chapterStarts[mid] <= index) {
            lo = mid + 1;
          } else {
            hi = mid;
          }
        }
        final end = lo < _chapterStarts.length
            ? _chapterStarts[lo]
            : c.length - 1;
        return l10n.timeInChapterLabel(_minutes(end - index));
    }
  }

  String _tooltip(ProgressDisplay display) {
    final l10n = AppLocalizations.of(context)!;
    return switch (display) {
      ProgressDisplay.percent => l10n.progressTapToChange,
      ProgressDisplay.bookTimeLeft => l10n.bookTimeLeftTapToChange,
      ProgressDisplay.chapterTimeLeft => l10n.chapterTimeLeftTapToChange,
    };
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    var display = ref.watch(settingsProvider.select((s) => s.progressDisplay));
    if (display == ProgressDisplay.chapterTimeLeft && _chapterStarts.isEmpty) {
      display = ProgressDisplay.bookTimeLeft;
    }
    return KaPressable(
      onTap: _cycle,
      tooltip: _tooltip(display),
      pressedScale: 0.94,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: KaA11y.minTarget(context),
          minHeight: KaA11y.minTarget(context),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: KaSpace.xs),
          child: Center(
            widthFactor: 1,
            child: ValueListenableBuilder<int>(
              valueListenable: widget.controller.currentIndex,
              builder: (context, index, _) => Text(
                _label(display, index),
                style: ka.tabular(
                  ka.serif(
                    size: 13.5,
                    color: ka.inkMuted,
                    style: FontStyle.italic,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Transport (Listen, Guided, Ka-Chaow)
// ---------------------------------------------------------------------------

/// The pacing modes' controls, set on the reader's bottom band above the
/// action glyphs: the position line with the progress readout, the speed
/// (a display numeral between bare steppers, with a slider beneath) and
/// the transport (sentence back, play / pause, sentence forward). Listen
/// adds the sleep timer.
class ReaderControls extends StatefulWidget {
  const ReaderControls({
    super.key,
    required this.controller,
    this.onScrubJump,
    this.audioMode = false,
    this.positionLocked = false,
    this.sleepTimer,
    this.speedControl,
    this.paceWpm,
  });

  final RsvpController controller;

  /// Fired when a scrubber drag moved the cursor, with the pre-drag index,
  /// so the reader can offer an undo.
  final void Function(int previousIndex)? onScrubJump;

  /// The reader's scrub lock: disables the scrubber and the sentence skips
  /// so a stray touch can't move the reading position.
  final bool positionLocked;

  /// Listen mode: the sleep-timer chip joins the scrubber row.
  final bool audioMode;
  final SleepTimerController? sleepTimer;

  /// Listen: its own speed control (the listening speed, a multiplier of
  /// the voice's pace) in place of the reading-WPM steppers.
  final Widget? speedControl;

  /// Listen: the pace heard in words a minute, for the time-left readout.
  final int Function()? paceWpm;

  @override
  State<ReaderControls> createState() => _ReaderControlsState();
}

class _ReaderControlsState extends State<ReaderControls> {
  int? _scrubStart;

  RsvpController get controller => widget.controller;

  /// The speed slider's span. Out-of-range targets (set by the steppers or
  /// keys, which allow 50–1500) simply pin the knob to an end.
  static const double _minWpm = 100;
  static const double _maxWpm = 1000;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final glyphs = context.readerGlyphs;
    final locked = widget.positionLocked;
    // Listen keeps its skips under the lock (it always has): they're its
    // transport, not a stray-touch hazard.
    final skipsEnabled = widget.audioMode || !locked;
    // Short screens (a 320pt phone, a squat window): the steppers alone set
    // the pace, so the stage keeps room for the word.
    final compact = MediaQuery.sizeOf(context).height < 700;

    final scrubRow = Row(
      children: [
        _ProgressChip(controller: controller, paceWpm: widget.paceWpm),
        const SizedBox(width: 6),
        Expanded(
          child: ValueListenableBuilder<int>(
            valueListenable: controller.currentIndex,
            builder: (context, index, _) => ReaderScrubber(
              semanticLabel: l10n.readerScrubToPage,
              value: controller.length < 2
                  ? 0
                  : (index / (controller.length - 1)).clamp(0.0, 1.0),
              onChangeStart: locked
                  ? null
                  : (_) => _scrubStart ??= controller.index,
              onChanged: locked
                  ? null
                  : (v) => controller.seekTo(
                      ((controller.length - 1) * v).round(),
                    ),
              onChangeEnd: locked
                  ? null
                  : (_) {
                      final start = _scrubStart;
                      if (start != null && controller.index != start) {
                        Haptics.tick();
                        widget.onScrubJump?.call(start);
                      }
                      _scrubStart = null;
                    },
            ),
          ),
        ),
        if (widget.sleepTimer != null) ...[
          const SizedBox(width: 6),
          _SleepChip(
            timer: widget.sleepTimer!,
            onTap: () =>
                showListenSleepSheet(context, timer: widget.sleepTimer!),
          ),
        ],
      ],
    );

    final Widget speed =
        widget.speedControl ??
        AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final wpm = controller.settings.targetWpm;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    KaIconButton(
                      icon: context.icons.minus,
                      tooltip: l10n.rc2Slower,
                      size: 38,
                      iconSize: 17,
                      onPressed: () {
                        final next = wpm - controller.settings.wpmStep;
                        // The slowest pace is felt, not just seen.
                        next <= _minWpm ? Haptics.boundary() : Haptics.tick();
                        controller.setTargetWpm(next);
                      },
                    ),
                    // Large text shrinks the figure to the room between the
                    // steppers rather than spilling under them.
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: WpmGauge(controller: controller),
                        ),
                      ),
                    ),
                    KaIconButton(
                      icon: context.icons.add,
                      tooltip: l10n.rc2Faster,
                      size: 38,
                      iconSize: 17,
                      onPressed: () {
                        final next = wpm + controller.settings.wpmStep;
                        next >= _maxWpm ? Haptics.boundary() : Haptics.tick();
                        controller.setTargetWpm(next);
                      },
                    ),
                  ],
                ),
                if (!compact)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: KaSlider(
                      value: wpm.toDouble().clamp(_minWpm, _maxWpm),
                      min: _minWpm,
                      max: _maxWpm,
                      divisions: ((_maxWpm - _minWpm) / 25).round(),
                      semanticLabel: l10n.rc2Speed,
                      semanticValue: '$wpm ${l10n.wpm}',
                      semanticFormat: (v) => '${v.round()} ${l10n.wpm}',
                      onChanged: (v) => controller.setTargetWpm(v.round()),
                    ),
                  ),
              ],
            );
          },
        );

    final transport = AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          KaIconButton(
            icon: glyphs.rewindSentence,
            tooltip: l10n.rc2PrevSentence,
            filled: false,
            size: 44,
            iconSize: 22,
            color: ka.inkMuted,
            onPressed: skipsEnabled
                ? () {
                    Haptics.tick();
                    controller.rewindSentence();
                  }
                : null,
          ),
          const SizedBox(width: KaSpace.xxl),
          ReaderPlayButton(
            playing: controller.isPlaying,
            onTap: () {
              Haptics.press();
              controller.toggle();
            },
          ),
          const SizedBox(width: KaSpace.xxl),
          KaIconButton(
            icon: glyphs.skipSentence,
            tooltip: l10n.rc2NextSentence,
            filled: false,
            size: 44,
            iconSize: 22,
            color: ka.inkMuted,
            onPressed: skipsEnabled
                ? () {
                    Haptics.tick();
                    controller.skipSentence();
                  }
                : null,
          ),
        ],
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            KaSpace.l,
            KaSpace.xs,
            KaSpace.l,
            KaSpace.s,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              scrubRow,
              const SizedBox(height: KaSpace.xs),
              speed,
              const SizedBox(height: KaSpace.xs),
              transport,
            ],
          ),
        ),
      ),
    );
  }
}

/// The play / pause control: a solid ink disc (the strongest neutral, not a
/// loud colour, the one primary on the band) whose glyph changes with the
/// state. Flat: no shadow, it is printed on the band.
class ReaderPlayButton extends StatelessWidget {
  const ReaderPlayButton({
    super.key,
    required this.playing,
    required this.onTap,
    this.size = 60,
  });

  final bool playing;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final glyphs = context.readerGlyphs;
    return KaPressable(
      onTap: onTap,
      haptic: false,
      pressedScale: 0.92,
      semanticLabel: playing ? l10n.rc2Pause : l10n.rc2Play,
      hoverColor: Colors.transparent,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: ka.ink, shape: BoxShape.circle),
        child: AnimatedSwitcher(
          duration: KaMotion.duration(context, KaMotion.quick),
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: Tween(
              begin: 0.6,
              end: 1.0,
            ).animate(CurvedAnimation(parent: anim, curve: KaMotion.pop)),
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: Padding(
            key: ValueKey(playing),
            // Optical centring: a play triangle's mass sits left.
            padding: EdgeInsets.only(left: playing ? 0 : size * 0.05),
            child: Icon(
              playing ? glyphs.pause : glyphs.play,
              color: ka.canvas,
              size: size * 0.4,
            ),
          ),
        ),
      ),
    );
  }
}

/// The sleep timer: a bare moon glyph when off; armed, the pivot dot
/// under the moon and the time left (or the chapter marker) beside it.
class _SleepChip extends StatelessWidget {
  const _SleepChip({required this.timer, required this.onTap});

  final SleepTimerController timer;
  final VoidCallback onTap;

  String _countdown(Duration d) {
    final mins = d.inMinutes;
    final secs = d.inSeconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return ValueListenableBuilder<SleepPreset>(
      valueListenable: timer.preset,
      builder: (context, preset, _) => ValueListenableBuilder<Duration?>(
        valueListenable: timer.remaining,
        builder: (context, left, _) {
          final armed = preset != SleepPreset.off;
          final label = preset == SleepPreset.endOfChapter
              ? l10n.sleepTimerChapterChip
              : left != null
              ? _countdown(left)
              : null;
          return KaPressable(
            onTap: onTap,
            tooltip: l10n.sleepTimer,
            semanticLabel: l10n.sleepTimer,
            selected: armed,
            pressedScale: 0.94,
            child: KaTapTarget(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        context.icons.sleep,
                        size: 17,
                        color: armed ? ka.ink : ka.inkMuted,
                      ),
                      const SizedBox(height: KaSpace.xxs),
                      KaPivotDot(size: 4, hollow: !armed),
                    ],
                  ),
                  if (label != null) ...[
                    const SizedBox(width: KaSpace.xs + 1),
                    Text(
                      label,
                      style: ka.tabular(
                        ka.serif(
                          size: 13.5,
                          color: ka.ink,
                          style: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
