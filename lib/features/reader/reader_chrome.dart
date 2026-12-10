import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../audio/sleep_timer_sheet.dart';
import 'reader_icons.dart';
import 'sleep_timer.dart';
import 'wpm_gauge.dart';

/// The four reading surfaces as the reader presents them: one switcher,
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

String _surfaceLabel(AppLocalizations l10n, ReaderSurface s) => switch (s) {
  ReaderSurface.read => l10n.readingModeNormal,
  ReaderSurface.listen => l10n.readingModeAudio,
  ReaderSurface.guided => l10n.readingModeBook,
  ReaderSurface.kaChaow => l10n.readingModeKaChaow,
};

IconData _surfaceIcon(BuildContext context, ReaderSurface s) {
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
// Top bar
// ---------------------------------------------------------------------------

/// One trailing/leading action in the top bar, with its drop priority
/// (lower survives longer on a narrow screen).
class _BarAction {
  const _BarAction(this.priority, this.leading, this.button);

  final int priority;
  final bool leading;
  final Widget button;
}

/// The reader's top chrome: a frosted bar with a round close button, a
/// centred title (book, with the chapter beneath), round actions —
/// Contents, search, Aa, bookmark (or the scrub lock while pacing), full
/// screen and more — and, beneath, the mode switcher. On narrow screens the
/// least essential actions step out (they all live in the "more" menu too),
/// so nothing ever crowds or truncates the title to a stub.
class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.controller,
    required this.book,
    required this.positionLocked,
    required this.onToggleLock,
    required this.readingMode,
    required this.kaChaowStyle,
    required this.onChangeMode,
    required this.onMenu,
    this.onToggleBookmark,
    this.bookmarked = false,
    this.onContents,
    this.onSearch,
    this.onAppearance,
    this.onToggleFullscreen,
    this.fullscreen = false,
    this.chapterTitle,
    this.flashStyle = KaChaowStyle.word,
  });

  final RsvpController controller;
  final Book book;
  final bool positionLocked;
  final VoidCallback onToggleLock;
  final ReaderMode readingMode;
  final KaChaowStyle kaChaowStyle;
  final void Function(ReaderMode mode, {KaChaowStyle? style}) onChangeMode;

  /// Opens the reader menu (contents, search, appearance, Line Guide).
  final VoidCallback onMenu;

  /// When set (Read mode), shows the bookmark ribbon in place of the
  /// scrub lock — there is no pace cursor to protect while reading.
  final VoidCallback? onToggleBookmark;

  /// Whether the spot being read already carries a bookmark.
  final bool bookmarked;

  final VoidCallback? onContents;
  final VoidCallback? onSearch;
  final VoidCallback? onAppearance;
  final VoidCallback? onToggleFullscreen;

  /// The reader is in full screen: the button offers the way out.
  final bool fullscreen;

  /// The chapter being read, under the book title.
  final String? chapterTitle;

  /// The Ka-Chaow flash style to return to when the switcher picks
  /// Ka-Chaow from another surface (word or sentence, never book).
  final KaChaowStyle flashStyle;

  void _pickSurface(ReaderSurface s) {
    switch (s) {
      case ReaderSurface.read:
        onChangeMode(ReaderMode.normal);
      case ReaderSurface.listen:
        onChangeMode(ReaderMode.audio);
      case ReaderSurface.guided:
        onChangeMode(ReaderMode.kaChaow, style: KaChaowStyle.book);
      case ReaderSurface.kaChaow:
        onChangeMode(
          ReaderMode.kaChaow,
          style: flashStyle == KaChaowStyle.book
              ? KaChaowStyle.word
              : flashStyle,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final glyphs = context.readerGlyphs;
    final surface = readerSurfaceOf(readingMode, kaChaowStyle);
    final isFlash = surface == ReaderSurface.kaChaow;

    Widget btn(
      IconData icon,
      String tooltip,
      VoidCallback? onTap, {
      bool selected = false,
    }) => KaIconButton(
      icon: icon,
      tooltip: tooltip,
      onPressed: onTap,
      selected: selected,
      size: 36,
      iconSize: 18,
    );

    final actions = <_BarAction>[
      if (onContents != null)
        _BarAction(
          4,
          true,
          btn(glyphs.contents, l10n.readerContents, onContents),
        ),
      if (onSearch != null)
        _BarAction(
          5,
          true,
          btn(context.icons.search, l10n.readerSearch, onSearch),
        ),
      if (onAppearance != null)
        _BarAction(
          3,
          false,
          btn(glyphs.appearance, l10n.readerAppearance, onAppearance),
        ),
      if (onToggleBookmark != null)
        _BarAction(
          2,
          false,
          btn(
            bookmarked ? context.icons.bookmarkFilled : context.icons.bookmark,
            bookmarked ? l10n.readerRemoveBookmark : l10n.readerBookmarkPage,
            () {
              Haptics.press();
              onToggleBookmark!();
            },
            selected: bookmarked,
          ),
        )
      else
        _BarAction(
          2,
          false,
          btn(
            positionLocked ? context.icons.lock : context.icons.lockOpen,
            positionLocked ? l10n.tooltipScrubLocked : l10n.tooltipLockScrub,
            () {
              Haptics.tick();
              onToggleLock();
            },
            selected: positionLocked,
          ),
        ),
      if (onToggleFullscreen != null)
        _BarAction(
          1,
          false,
          btn(
            fullscreen ? glyphs.exitFullscreen : glyphs.enterFullscreen,
            fullscreen ? l10n.rc2ExitFullscreen : l10n.rc2EnterFullscreen,
            onToggleFullscreen,
            selected: fullscreen,
          ),
        ),
      _BarAction(0, false, btn(context.icons.more, l10n.readerMenu, onMenu)),
    ];

    return KaGlass(
      opacity: 0.84,
      border: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: ka.hairline, width: 0.6)),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
            child: LayoutBuilder(
              builder: (context, c) {
                // Wide windows: one row — title at the left, the switcher
                // dead centre, actions at the right. Phones: the actions row
                // with the title between, the switcher beneath.
                final wide = c.maxWidth >= 980;
                const slot = 44.0;
                const switcherW = 420.0;
                // Shed actions from the least essential up until the row
                // fits with a comfortable title.
                final titleMin = wide
                    ? 0.0
                    : (c.maxWidth < 500 ? 150.0 : 110.0);
                final room = c.maxWidth - slot - titleMin;
                final fit = wide
                    ? actions.length
                    : math.max(1, (room / slot).floor());
                final kept = [...actions]
                  ..sort((a, b) => a.priority.compareTo(b.priority));
                final shown = kept.take(fit).toSet();
                final lead = [
                  for (final a in actions)
                    if (a.leading && shown.contains(a)) a.button,
                ];
                final trail = [
                  for (final a in actions)
                    if (!a.leading && shown.contains(a)) a.button,
                ];
                final close = KaIconButton(
                  icon: context.icons.close,
                  tooltip: l10n.rc2CloseBook,
                  size: 36,
                  iconSize: 17,
                  onPressed: () => Navigator.of(context).maybePop(),
                );
                final switcher = ReaderModeSwitcher(
                  value: surface,
                  onChanged: _pickSurface,
                );
                // Ka-Chaow's own sub-choice: one word or a whole sentence.
                final flashRow = AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: isFlash
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Semantics(
                            label: l10n.rc2FlashStyle,
                            child: SizedBox(
                              width: 200,
                              child: KaSegmented<KaChaowStyle>(
                                height: 30,
                                value: kaChaowStyle,
                                options: [
                                  (KaChaowStyle.word, l10n.readingModeWord),
                                  (
                                    KaChaowStyle.sentence,
                                    l10n.readingModeSentence,
                                  ),
                                ],
                                onChanged: (s) =>
                                    onChangeMode(ReaderMode.kaChaow, style: s),
                              ),
                            ),
                          ),
                        )
                      : const SizedBox(width: double.infinity),
                );
                if (wide) {
                  final titleMax = math.max(
                    0.0,
                    (c.maxWidth - switcherW) / 2 -
                        slot * (1 + lead.length) -
                        16,
                  );
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 48,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Row(
                              children: [
                                close,
                                ...lead,
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: titleMax,
                                  ),
                                  child: _TitleBlock(
                                    title: book.title,
                                    caption: chapterTitle,
                                    alignStart: true,
                                  ),
                                ),
                                const Spacer(),
                                ...trail,
                              ],
                            ),
                            SizedBox(width: switcherW, child: switcher),
                          ],
                        ),
                      ),
                      flashRow,
                    ],
                  );
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          close,
                          ...lead,
                          Expanded(
                            child: _TitleBlock(
                              title: book.title,
                              caption: chapterTitle,
                            ),
                          ),
                          ...trail,
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: switcher,
                      ),
                    ),
                    flashRow,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The bar's centred title: the book, and the chapter in a quieter line.
class _TitleBlock extends StatelessWidget {
  const _TitleBlock({
    required this.title,
    this.caption,
    this.alignStart = false,
  });

  final String title;
  final String? caption;

  /// Left-aligned (the wide one-row bar) instead of centred.
  final bool alignStart;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final cap = caption?.trim();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: alignStart
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: alignStart ? TextAlign.start : TextAlign.center,
            style: ka
                .ui(size: 14, weight: FontWeight.w600, color: ka.ink)
                .copyWith(letterSpacing: -0.1),
          ),
          if (cap != null && cap.isNotEmpty && cap != title)
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Text(
                cap,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: alignStart ? TextAlign.start : TextAlign.center,
                style: ka.ui(size: 11.5, color: ka.inkMuted),
              ),
            ),
        ],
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

/// Read / Listen / Guided / Ka-Chaow, one tap each.
class ReaderModeSwitcher extends StatelessWidget {
  const ReaderModeSwitcher({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ReaderSurface value;
  final ValueChanged<ReaderSurface> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.tooltipReadingMode,
      container: true,
      child: _CapsuleSegmented<ReaderSurface>(
        value: value,
        onChanged: onChanged,
        options: [
          for (final s in ReaderSurface.values)
            (s, _surfaceIcon(context, s), _surfaceLabel(l10n, s)),
        ],
      ),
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
            height: 32,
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
                  top: 16 - knob / 2,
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
  const _ProgressChip({required this.controller});

  final RsvpController controller;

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
    final wpm = widget.controller.settings.targetWpm;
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
        constraints: const BoxConstraints(minWidth: 40, minHeight: 32),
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
        _ProgressChip(controller: controller),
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

    final speed = AnimatedBuilder(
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
                    Haptics.tick();
                    controller.adjustWpm(-controller.settings.wpmStep);
                  },
                ),
                Expanded(
                  child: Center(child: WpmGauge(controller: controller)),
                ),
                KaIconButton(
                  icon: context.icons.add,
                  tooltip: l10n.rc2Faster,
                  size: 38,
                  iconSize: 17,
                  onPressed: () {
                    Haptics.tick();
                    controller.adjustWpm(controller.settings.wpmStep);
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
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 32,
              constraints: const BoxConstraints(minWidth: 32),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 0 : 10),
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
          );
        },
      ),
    );
  }
}

/// The sleep-timer preset picker.
Future<void> showSleepTimerSheet(
  BuildContext context, {
  required SleepTimerController timer,
}) {
  final l10n = AppLocalizations.of(context)!;
  String presetLabel(SleepPreset p) => switch (p) {
    SleepPreset.off => l10n.sleepTimerOff,
    SleepPreset.m5 => l10n.sleepTimerMinutes(5),
    SleepPreset.m15 => l10n.sleepTimerMinutes(15),
    SleepPreset.m30 => l10n.sleepTimerMinutes(30),
    SleepPreset.m60 => l10n.sleepTimerMinutes(60),
    SleepPreset.endOfChapter => l10n.sleepTimerEndOfChapter,
  };
  return showKaSheet<void>(
    context,
    builder: (sheetContext) {
      final ka = KaTheme.of(sheetContext);
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KaSheetHeader(
                title: l10n.sleepTimer,
                onClose: () => Navigator.pop(sheetContext),
                closeTooltip: l10n.rc2Dismiss,
              ),
              KaGroup(
                margin: const EdgeInsets.only(top: 4),
                dividerIndent: 52,
                children: [
                  for (final p in SleepPreset.values)
                    KaListRow(
                      title: presetLabel(p),
                      chevron: false,
                      leading: Icon(
                        p == SleepPreset.off
                            ? sheetContext.icons.close
                            : sheetContext.icons.sleep,
                        size: 20,
                        color: p == timer.preset.value
                            ? ka.accent
                            : ka.inkMuted,
                      ),
                      trailing: p == timer.preset.value
                          ? Icon(
                              sheetContext.icons.check,
                              size: 18,
                              color: ka.accent,
                            )
                          : null,
                      onTap: () {
                        Haptics.tick();
                        timer.start(p);
                        Navigator.pop(sheetContext);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
