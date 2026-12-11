import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
import 'speech_engine.dart' show listenWpm;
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

/// Tabular figures in the UI face: numbers that don't jitter as they tick.
const _tabular = [FontFeature.tabularFigures()];

// ---------------------------------------------------------------------------
// Title line (top)
// ---------------------------------------------------------------------------

/// The reader's top bar, set where a page prints its running head, on the
/// paper itself (a scrim of the reader's canvas covers the head beneath):
/// a round glass button at the leading edge (close, or minimize while
/// listening in the dock), the book and its chapter in one quiet line, and
/// round glass buttons at the trailing edge (the reserved Ask slot, then
/// the menu). The line itself takes no touch: the page keeps the screen,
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

  /// The round button at the leading edge (see [ReaderTopButton]).
  final Widget? leading;

  /// Round buttons at the trailing edge, in order.
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final paper = ka.readerCanvas;
    final cap = chapter?.trim();
    final showCap = cap != null && cap.isNotEmpty && cap != title.trim();
    final pad = MediaQuery.paddingOf(context);
    final style = ka.ui(
      size: 12.5,
      weight: FontWeight.w600,
      color: ka.inkMuted,
    );
    final guide = onLineGuide != null;
    final fade = Duration(
      milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 200,
    );
    final hasButtons = leading != null || trailing.isNotEmpty;
    // Buttons sit close to the edges; a bare title keeps the page margin.
    final edge = hasButtons ? 10.0 : 28.0;
    // Solid over the page's own running head, then an eased melt into the
    // page (no visible edge where the chrome ends and the paper begins).
    const melt = 30.0;
    final solid =
        (pad.top + kBookHeaderBand) / (pad.top + kBookHeaderBand + melt);
    final scrim = IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              paper,
              paper,
              paper.withValues(alpha: 0.8),
              paper.withValues(alpha: 0.35),
              paper.withValues(alpha: 0),
            ],
            stops: [
              0,
              solid,
              solid + (1 - solid) * 0.3,
              solid + (1 - solid) * 0.65,
              1,
            ],
          ),
        ),
        child: SizedBox(height: pad.top + kBookHeaderBand + melt),
      ),
    );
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
              curve: Curves.easeOut,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                  if (showCap) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      child: Text(
                        '·',
                        style: style.copyWith(color: ka.inkFaint),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: c.maxWidth * 0.45),
                      child: Text(
                        cap,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ka.ui(size: 12.5, color: ka.inkMuted),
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
    // Equal room both sides keeps the line centred on the page.
    Widget side(Widget? child, {bool end = false}) =>
        child ?? const SizedBox.shrink();
    final trailingRow = trailing.isEmpty
        ? null
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, w) in trailing.indexed) ...[
                if (i > 0) const SizedBox(width: 2),
                w,
              ],
            ],
          );
    return Stack(
      children: [
        // Full width under the bar (a bare SizedBox in a Stack would take
        // no width and leave the page's head showing through).
        Positioned.fill(child: scrim),
        Padding(
          // With buttons, the bar sits a few points down: the very top edge
          // stays the page's (a drag from it curls the page by its corner).
          padding: EdgeInsets.fromLTRB(
            pad.left + edge,
            pad.top + (hasButtons ? 6 : 0),
            pad.right + edge,
            14,
          ),
          child: SizedBox(
            height: kBookHeaderBand,
            child: hasButtons
                ? _TopBarLayout(
                    leading: side(leading),
                    title: Stack(
                      alignment: Alignment.center,
                      children: [line, _guideLabel(guide, fade)],
                    ),
                    trailing: side(trailingRow, end: true),
                  )
                : Stack(
                    alignment: Alignment.center,
                    children: [line, _guideLabel(guide, fade)],
                  ),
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
      curve: Curves.easeOut,
      child: AnimatedScale(
        scale: guide ? 1 : 0.94,
        duration: fade,
        curve: Curves.easeOutCubic,
        child: guide
            ? LineGuideStatusLabel(onTap: onLineGuide!)
            : const SizedBox.shrink(),
      ),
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

/// One round glass button of the reader's top bar.
class ReaderTopButton extends StatelessWidget {
  const ReaderTopButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.label,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// A short word beside the icon (for the few actions worth naming).
  final String? label;

  @override
  Widget build(BuildContext context) => ReaderPanelAnchor(
    child: KaGlassIconButton(
      icon: icon,
      tooltip: tooltip,
      label: label,
      onPressed: onPressed,
      size: 38,
      iconSize: 18,
    ),
  );
}

// ---------------------------------------------------------------------------
// Action bar (bottom)
// ---------------------------------------------------------------------------

/// The reader's controls, down where the thumb rests: one floating glass
/// capsule — the reading mode, then Contents, Aa, the bookmark (or, while
/// pacing, the scrub lock) and full screen. Close and the menu live in the
/// top bar ([ReaderTitleLine]); where a caller still passes them here
/// (narrow layouts, older call sites) close sits on its own at the leading
/// edge and the menu ends the capsule. Too narrow for all of it, full
/// screen steps into the menu (where it always is too).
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
        filled: selected,
        size: 38,
        iconSize: 20,
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        // Close + capsule with every button needs ~360pt; below that full
        // screen moves to the menu. Wide windows name the mode too.
        final roomy = c.maxWidth >= (onClose == null ? 300 : 366);
        final wide = c.maxWidth >= 480;
        final capsule = KaGlass(
          borderRadius: BorderRadius.circular(KaTheme.radiusPill),
          opacity: 0.9,
          shadow: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 2, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ReaderModeButton(
                  key: modeButtonKey,
                  surface: surface,
                  showLabel: wide,
                  onPressed: onPickMode,
                ),
                const _CapsuleDivider(),
                btn(glyphs.contents, l10n.readerContents, onContents),
                btn(glyphs.appearance, l10n.readerAppearance, onAppearance),
                if (onToggleBookmark != null)
                  btn(
                    bookmarked ? icons.bookmarkFilled : icons.bookmark,
                    bookmarked
                        ? l10n.readerRemoveBookmark
                        : l10n.readerBookmarkPage,
                    () {
                      Haptics.press();
                      onToggleBookmark!();
                    },
                    selected: bookmarked,
                  )
                else if (onToggleLock != null)
                  btn(
                    positionLocked ? icons.lock : icons.lockOpen,
                    positionLocked
                        ? l10n.tooltipScrubLocked
                        : l10n.tooltipLockScrub,
                    () {
                      Haptics.tick();
                      onToggleLock!();
                    },
                    selected: positionLocked,
                  ),
                if (onToggleFullscreen != null && roomy)
                  btn(
                    fullscreen ? glyphs.exitFullscreen : glyphs.enterFullscreen,
                    fullscreen
                        ? l10n.rc2ExitFullscreen
                        : l10n.rc2EnterFullscreen,
                    // Never lit: while full screen is on, the bar only
                    // shows as a peek, and then this button is the way
                    // out (the exit glyph says so), not an "active" mode.
                    onToggleFullscreen,
                  ),
                if (onMenu != null) btn(icons.more, l10n.readerMenu, onMenu),
              ],
            ),
          ),
        );
        if (onClose == null) {
          // Text scaled past what fits (or a narrow window) shrinks the
          // capsule rather than clipping a button.
          return Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: capsule),
          );
        }
        return Row(
          children: [
            KaGlass(
              borderRadius: BorderRadius.circular(KaTheme.radiusPill),
              opacity: 0.9,
              shadow: true,
              child: KaIconButton(
                icon: icons.close,
                tooltip: l10n.rc2CloseBook,
                filled: false,
                size: 38,
                iconSize: 19,
                onPressed: onClose,
              ),
            ),
            // Text scaled past what fits (or a narrow window) shrinks the
            // capsule rather than clipping a button.
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(fit: BoxFit.scaleDown, child: capsule),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _CapsuleDivider extends StatelessWidget {
  const _CapsuleDivider();

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.only(left: 4, right: 2),
      color: ka.hairline,
    );
  }
}

/// The reading-mode button at the head of the capsule: the mode's glyph on
/// a soft accent wash, its name where there is room, and a small caret
/// saying it opens a choice.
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
    final dark = ka.brightness == Brightness.dark;
    final label = readerSurfaceLabel(l10n, surface);
    final reduce = MediaQuery.disableAnimationsOf(context);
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
      borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      hoverColor: Colors.transparent,
      child: SizedBox(
        height: KaA11y.minTarget(context),
        child: Center(
          child: Container(
            height: 34,
            padding: EdgeInsets.fromLTRB(10, 0, 8, 0),
            decoration: BoxDecoration(
              color: ka.accent.withValues(alpha: dark ? 0.2 : 0.11),
              borderRadius: BorderRadius.circular(17),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: Duration(milliseconds: reduce ? 0 : 200),
                  child: Icon(
                    readerSurfaceIcon(context, surface),
                    key: ValueKey(surface),
                    size: 18,
                    color: ka.accent,
                  ),
                ),
                if (showLabel) ...[
                  const SizedBox(width: 7),
                  Text(
                    label,
                    maxLines: 1,
                    style: ka.ui(
                      size: 13.5,
                      weight: FontWeight.w600,
                      color: ka.ink,
                    ),
                  ),
                ],
                const SizedBox(width: 3),
                Icon(
                  context.icons.chevronDown,
                  size: 12,
                  color: ka.accent.withValues(alpha: 0.85),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mode picker
// ---------------------------------------------------------------------------

/// Opens the reading-mode picker: a small glass card rising from the mode
/// button ([anchor], global) with the four ways to read, each named and
/// explained in a line, and — in Ka-Chaow — its own choice of one word or
/// a whole sentence beneath. Keyboard: Tab / ↑ ↓ move, Return picks, 1–4
/// pick directly, Esc closes.
Future<void> showReaderModePicker(
  BuildContext context, {
  required Rect anchor,
  required ReaderSurface current,
  required ValueChanged<ReaderSurface> onPick,
  KaChaowStyle? flashStyle,
  ValueChanged<KaChaowStyle>? onFlashStyle,
}) {
  final ka = KaTheme.of(context);
  final dark = ka.brightness == Brightness.dark;
  final reduce = MediaQuery.disableAnimationsOf(context);
  final themes = InheritedTheme.capture(
    from: context,
    to: Navigator.of(context).context,
  );
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black.withValues(alpha: dark ? 0.24 : 0.08),
    transitionDuration: Duration(milliseconds: reduce ? 0 : 220),
    pageBuilder: (dialogContext, _, _) {
      void close() => Navigator.of(dialogContext).pop();
      final card = ReaderModePicker(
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
      return themes.wrap(
        anchor == Rect.zero
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: card,
                ),
              )
            : ReaderAnchoredLayout(anchor: anchor, maxWidth: 340, child: card),
      );
    },
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: t,
        child: ScaleTransition(
          alignment: anchor == Rect.zero
              ? Alignment.center
              : ReaderAnchoredLayout.growFrom(context, anchor),
          scale: Tween(begin: 0.9, end: 1.0).animate(t),
          child: child,
        ),
      );
    },
  );
}

/// The mode picker's card (see [showReaderModePicker]).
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
    return KaGlass(
      borderRadius: BorderRadius.circular(24),
      opacity: 0.95,
      shadow: true,
      child: Shortcuts(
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
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, s) in ReaderSurface.values.indexed)
                      _ModeRow(
                        surface: s,
                        description: desc(s),
                        selected: s == current,
                        shortcut: _desktop
                            ? (mac ? '⌘${i + 1}' : 'Ctrl ${i + 1}')
                            : null,
                        onTap: () => onPick(s),
                      ),
                    if (showStyle)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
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
      ),
    );
  }
}

class _PickIntent extends Intent {
  const _PickIntent(this.surface);
  final ReaderSurface surface;
}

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
    final dark = ka.brightness == Brightness.dark;
    final name = readerSurfaceLabel(l10n, surface);
    return KaPressable(
      onTap: onTap,
      pressedScale: 0.98,
      selected: selected,
      semanticLabel: '$name. $description',
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
        decoration: BoxDecoration(
          color: selected
              ? ka.accent.withValues(alpha: dark ? 0.16 : 0.08)
              : null,
          borderRadius: BorderRadius.circular(18),
        ),
        child: ExcludeSemantics(
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: selected
                      ? ka.accent.withValues(alpha: dark ? 0.26 : 0.14)
                      : ka.fill,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  readerSurfaceIcon(context, surface),
                  size: 18,
                  color: selected ? ka.accent : ka.inkMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      style: ka.ui(
                        size: 15,
                        weight: FontWeight.w600,
                        color: selected ? ka.accent : ka.ink,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ka
                          .ui(size: 12.5, color: ka.inkMuted)
                          .copyWith(height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (selected)
                Icon(context.icons.check, size: 18, color: ka.accent)
              else if (shortcut != null)
                Text(
                  shortcut!,
                  style: ka
                      .ui(size: 12, color: ka.inkFaint)
                      .copyWith(fontFeatures: _tabular),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Capsule segmented controls (mode switcher, Pages / Scroll)
// ---------------------------------------------------------------------------

/// A capsule segmented control with a gliding thumb, icon + label per
/// segment. The reader's own take on a segmented control: fully round ends,
/// the selected glyph lit in the accent. Labels scale down rather than
/// truncate; icons step out when segments get narrow.
class _CapsuleSegmented<T> extends StatelessWidget {
  const _CapsuleSegmented({
    required this.value,
    required this.options,
    required this.onChanged,
    this.height = 36,
    this.iconMinSegment = 84,
  });

  final T value;
  final List<(T, IconData, String)> options;
  final ValueChanged<T> onChanged;
  final double height;

  /// Below this segment width the icons are left out.
  final double iconMinSegment;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final dark = ka.brightness == Brightness.dark;
    final thumb = dark ? Colors.white.withValues(alpha: 0.15) : Colors.white;
    final reduce = MediaQuery.disableAnimationsOf(context);
    var index = options.indexWhere((o) => o.$1 == value);
    if (index < 0) index = 0;
    return LayoutBuilder(
      builder: (context, c) {
        const pad = 3.0;
        final segW = (c.maxWidth - pad * 2) / options.length;
        final showIcons = segW >= iconMinSegment;
        return Container(
          height: height,
          padding: const EdgeInsets.all(pad),
          decoration: BoxDecoration(
            color: ka.fill,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: reduce
                    ? Duration.zero
                    : const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                left: segW * index,
                top: 0,
                bottom: 0,
                width: segW,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: thumb,
                    borderRadius: BorderRadius.circular(height / 2),
                    boxShadow: dark
                        ? null
                        : const [
                            BoxShadow(
                              color: Color(0x1A000000),
                              blurRadius: 10,
                              offset: Offset(0, 3),
                            ),
                            BoxShadow(
                              color: Color(0x0D000000),
                              blurRadius: 1,
                              offset: Offset(0, 0.5),
                            ),
                          ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final (i, (v, icon, label)) in options.indexed)
                    Expanded(
                      child: KaPressable(
                        onTap: i == index
                            ? () {}
                            : () {
                                Haptics.tick();
                                onChanged(v);
                              },
                        haptic: false,
                        pressedScale: 0.95,
                        semanticLabel: label,
                        selected: i == index,
                        hoverColor: i == index
                            ? Colors.transparent
                            : ka.ink.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(height / 2),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: ExcludeSemantics(
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (showIcons) ...[
                                      Icon(
                                        icon,
                                        size: 15,
                                        color: i == index
                                            ? ka.accent
                                            : ka.inkMuted,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Text(
                                      label,
                                      maxLines: 1,
                                      style: ka.ui(
                                        size: 13,
                                        weight: i == index
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: i == index
                                            ? ka.ink
                                            : ka.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Read mode's layout switch: turn pages, or scroll one continuous page.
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
    final glyphs = context.readerGlyphs;
    return Semantics(
      label: l10n.rc2LayoutLabel,
      container: true,
      child: SizedBox(
        width: width,
        child: _CapsuleSegmented<bool>(
          height: 34,
          iconMinSegment: 70,
          value: scrolling,
          onChanged: onChanged,
          options: [
            (false, glyphs.layoutPages, l10n.rc2LayoutPages),
            (true, glyphs.layoutScroll, l10n.rc2LayoutScroll),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Scrubber
// ---------------------------------------------------------------------------

/// The reader's slim position scrubber: a hairline-thin track with an
/// accent fill and a small knob that swells under the pointer or finger.
/// Null [onChanged] = locked: same shape, quieter, immovable.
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
    final dark = ka.brightness == Brightness.dark;
    final rest = ka.ink.withValues(alpha: dark ? 0.16 : 0.11);
    final fill = _enabled ? ka.accent : ka.accent.withValues(alpha: 0.4);
    final big = _enabled && (_hover || _drag || _focus);
    final knob = big ? 18.0 : 12.0;
    final track = big ? 4.0 : 3.0;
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
                    duration: const Duration(milliseconds: 160),
                    height: track,
                    decoration: BoxDecoration(
                      color: rest,
                      borderRadius: BorderRadius.circular(track),
                    ),
                  ),
                ),
                Positioned(
                  left: inset,
                  width: math.max(0.0, x - inset),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: track,
                    decoration: BoxDecoration(
                      color: fill,
                      borderRadius: BorderRadius.circular(track),
                    ),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  left: x - knob / 2,
                  width: knob,
                  height: knob,
                  top: band / 2 - knob / 2,
                  child: DecoratedBox(
                    // An accent bead in a white collar: reads on paper and
                    // on night alike.
                    decoration: BoxDecoration(
                      color: _enabled ? fill : rest,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _enabled ? Colors.white : Colors.transparent,
                        width: big ? 3 : 2,
                      ),
                      boxShadow: _enabled
                          ? const [
                              BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 5,
                                offset: Offset(0, 1.5),
                              ),
                            ]
                          : null,
                    ),
                  ),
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
  const _ProgressChip({required this.controller, this.maxWpm});

  final RsvpController controller;

  /// The Listen voice's pace ceiling, if any: time left is spoken time.
  final int? maxWpm;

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
    final wpm = listenWpm(widget.controller.settings.targetWpm, widget.maxWpm);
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
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: KaA11y.minTarget(context),
          minHeight: KaA11y.minTarget(context),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Center(
            widthFactor: 1,
            child: ValueListenableBuilder<int>(
              valueListenable: widget.controller.currentIndex,
              builder: (context, index, _) => Text(
                _label(display, index),
                style: ka
                    .ui(size: 12.5, weight: FontWeight.w600, color: ka.inkMuted)
                    .copyWith(fontFeatures: _tabular),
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

/// The pacing modes' controls on one floating glass card: position scrubber
/// with the progress readout, the speed (a big tabular readout between
/// round steppers, with a slider beneath) and the transport — sentence
/// back, play/pause, sentence forward. Listen adds the sleep-timer chip.
class ReaderControls extends StatefulWidget {
  const ReaderControls({
    super.key,
    required this.controller,
    this.onScrubJump,
    this.audioMode = false,
    this.positionLocked = false,
    this.sleepTimer,
    this.maxWpm,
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

  /// The fastest pace the Listen voice can say cleanly, or null for no
  /// ceiling. The speed controls stop there (with a note saying so) while
  /// the reader's own target WPM, shared with the other modes, is kept.
  final int? maxWpm;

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

  static int _capped(int wpm, int? cap) =>
      cap == null ? wpm : math.min(wpm, cap);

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
        _ProgressChip(controller: controller, maxWpm: widget.maxWpm),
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

    final cap = widget.maxWpm;
    final speed = AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final target = controller.settings.targetWpm;
        final wpm = listenWpm(target, cap);
        final atCap = cap != null && target >= cap;
        final sliderMax = cap == null
            ? _maxWpm
            : math.max(cap.toDouble(), _minWpm + 25);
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
                    // From the pace actually heard, not a target above it.
                    controller.setTargetWpm(next);
                  },
                ),
                // Large text shrinks the figure to the room between the
                // steppers rather than spilling under them.
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: WpmGauge(controller: controller, maxWpm: cap),
                    ),
                  ),
                ),
                KaIconButton(
                  icon: context.icons.add,
                  tooltip: l10n.rc2Faster,
                  size: 38,
                  iconSize: 17,
                  onPressed: atCap
                      ? null
                      : () {
                          final next = _capped(
                            wpm + controller.settings.wpmStep,
                            cap,
                          );
                          next >= (cap ?? _maxWpm)
                              ? Haptics.boundary()
                              : Haptics.tick();
                          controller.setTargetWpm(next);
                        },
                ),
              ],
            ),
            if (atCap)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 2),
                child: Text(
                  l10n.listenVoiceMaxWpm(cap),
                  textAlign: TextAlign.center,
                  style: ka.ui(
                    size: 12,
                    weight: FontWeight.w500,
                    color: ka.inkMuted,
                  ),
                ),
              ),
            if (!compact)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: KaSlider(
                  value: wpm.toDouble().clamp(_minWpm, sliderMax),
                  min: _minWpm,
                  max: sliderMax,
                  divisions: math.max(1, ((sliderMax - _minWpm) / 25).round()),
                  semanticLabel: l10n.rc2Speed,
                  semanticValue: '$wpm ${l10n.wpm}',
                  semanticFormat: (v) => '${v.round()} ${l10n.wpm}',
                  onChanged: (v) {
                    // The knob pinned at the voice's ceiling leaves a
                    // faster target (set in another mode) alone.
                    if (atCap && v.round() >= cap) return;
                    controller.setTargetWpm(_capped(v.round(), cap));
                  },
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
          const SizedBox(width: 22),
          ReaderPlayButton(
            playing: controller.isPlaying,
            onTap: () {
              Haptics.press();
              controller.toggle();
            },
          ),
          const SizedBox(width: 22),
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
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: KaGlass(
            borderRadius: BorderRadius.circular(28),
            opacity: 0.9,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  scrubRow,
                  const SizedBox(height: 4),
                  speed,
                  const SizedBox(height: 4),
                  transport,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The play / pause control: an inverted-ink disc (the strongest neutral,
/// not a loud colour) whose glyph morphs between states.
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
    final dark = ka.brightness == Brightness.dark;
    return KaPressable(
      onTap: onTap,
      haptic: false,
      pressedScale: 0.92,
      semanticLabel: playing ? l10n.rc2Pause : l10n.rc2Play,
      hoverColor: Colors.transparent,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: ka.ink,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.5 : 0.18),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: Tween(
              begin: 0.6,
              end: 1.0,
            ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)),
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

/// The sleep-timer chip: a quiet moon when off; accent-washed with the
/// remaining time (or the chapter marker) while armed.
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
    final dark = ka.brightness == Brightness.dark;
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
            borderRadius: BorderRadius.circular(16),
            child: KaTapTarget(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                height: 32,
                constraints: const BoxConstraints(minWidth: 32),
                padding: EdgeInsets.symmetric(
                  horizontal: label == null ? 0 : 10,
                ),
                decoration: BoxDecoration(
                  color: armed
                      ? ka.accent.withValues(alpha: dark ? 0.22 : 0.12)
                      : ka.fill,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      context.icons.sleep,
                      size: 15,
                      color: armed ? ka.accent : ka.inkMuted,
                    ),
                    if (label != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: ka
                            .ui(
                              size: 12,
                              weight: FontWeight.w600,
                              color: ka.accent,
                            )
                            .copyWith(fontFeatures: _tabular),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
