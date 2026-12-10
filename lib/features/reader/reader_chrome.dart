import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import '../../providers.dart';
import '../../l10n/app_localizations.dart';
import 'sleep_timer.dart';
import 'wpm_gauge.dart';

/// The glyph for a reading mode, resolved to the active icon set.
IconData _modeIcon(BuildContext context, ReaderMode mode) {
  final icons = context.icons;
  return switch (mode) {
    ReaderMode.kaChaow => icons.focusCrosshair,
    ReaderMode.normal => icons.readPages,
    ReaderMode.audio => icons.catSound,
  };
}

/// One-line explanations under each mode in the picker, so the three modes
/// are told apart by what they do rather than by name alone.
String _modeDescription(BuildContext context, ReaderMode mode) {
  final l10n = AppLocalizations.of(context)!;
  return switch (mode) {
    ReaderMode.kaChaow => l10n.readerKaChaowModeDesc,
    ReaderMode.normal => l10n.readerReadModeDesc,
    ReaderMode.audio => l10n.readerListenModeDesc,
  };
}

/// Reading-mode labels, shared by the top-bar pill and its menu.
String _modeLabel(BuildContext context, ReaderMode mode) {
  final l10n = AppLocalizations.of(context)!;
  return switch (mode) {
    ReaderMode.kaChaow => l10n.readingModeKaChaow,
    ReaderMode.normal => l10n.readingModeNormal,
    ReaderMode.audio => l10n.readingModeAudio,
  };
}

/// Labels for the Ka-Chaow sub-modes (word / sentence / book).
String _styleLabel(BuildContext context, KaChaowStyle style) {
  final l10n = AppLocalizations.of(context)!;
  return switch (style) {
    KaChaowStyle.word => l10n.readingModeWord,
    KaChaowStyle.sentence => l10n.readingModeSentence,
    KaChaowStyle.book => l10n.readingModeBook,
  };
}

/// Top bar: back, title, mode pill, one mode-specific chip (scrub lock while
/// pacing, the bookmark ribbon while reading), the reader menu, progress.
/// A single quiet chip vocabulary keeps it cohesive and out of the way.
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

  /// When set (Read mode), shows the bookmark-ribbon chip in place of the
  /// scrub lock — there is no pace cursor to protect while reading.
  final VoidCallback? onToggleBookmark;

  /// Whether the spot being read already carries a bookmark.
  final bool bookmarked;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
      child: Row(
        children: [
          _RoundIconButton(
            icon: context.icons.back,
            tooltip: l10n.tooltipLibrary,
            ka: ka,
            onTap: () {
              Haptics.tap();
              Navigator.of(context).maybePop();
            },
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka
                  .ui(size: 13.5, weight: FontWeight.w500)
                  .copyWith(color: ka.inkMuted, letterSpacing: 0.1),
            ),
          ),
          const SizedBox(width: 8),
          _ModeMenu(
            value: readingMode,
            style: kaChaowStyle,
            ka: ka,
            onChanged: onChangeMode,
          ),
          const SizedBox(width: 6),
          if (onToggleBookmark != null)
            _ChipIconButton(
              icon: bookmarked
                  ? context.icons.bookmarkFilled
                  : context.icons.bookmark,
              active: bookmarked,
              tooltip: bookmarked
                  ? l10n.readerRemoveBookmark
                  : l10n.readerBookmarkPage,
              ka: ka,
              onTap: () {
                Haptics.press();
                onToggleBookmark!();
              },
            )
          else
            _ChipIconButton(
              icon: positionLocked
                  ? context.icons.lock
                  : context.icons.lockOpen,
              active: positionLocked,
              tooltip: positionLocked
                  ? l10n.tooltipScrubLocked
                  : l10n.tooltipLockScrub,
              ka: ka,
              onTap: () {
                Haptics.tick();
                onToggleLock();
              },
            ),
          const SizedBox(width: 6),
          _ChipIconButton(
            icon: context.icons.more,
            active: false,
            tooltip: l10n.readerMenu,
            ka: ka,
            onTap: () {
              Haptics.tap();
              onMenu();
            },
          ),
          const SizedBox(width: 8),
          _ProgressChip(controller: controller, ka: ka),
        ],
      ),
    );
  }
}

/// Kindle-style progress readout: tap to cycle percentage → time left in
/// book → time left in chapter (skipped when the book has no headings).
/// The choice persists in settings.
class _ProgressChip extends ConsumerStatefulWidget {
  const _ProgressChip({required this.controller, required this.ka});

  final RsvpController controller;
  final KaTheme ka;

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
    Haptics.tick();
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
    final ka = widget.ka;
    var display = ref.watch(settingsProvider.select((s) => s.progressDisplay));
    if (display == ProgressDisplay.chapterTimeLeft && _chapterStarts.isEmpty) {
      display = ProgressDisplay.bookTimeLeft;
    }
    return Tooltip(
      message: _tooltip(display),
      child: GestureDetector(
        onTap: _cycle,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          // Generous hit target for what is visually just a label.
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ValueListenableBuilder<int>(
            valueListenable: widget.controller.currentIndex,
            builder: (context, index, _) => Text(
              _label(display, index),
              textAlign: TextAlign.right,
              style: ka
                  .mono(size: 12)
                  .copyWith(
                    color: ka.inkMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A borderless, subtly-hoverable round icon button (back arrow).
class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.ka,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(icon, size: 22, color: ka.inkMuted),
        ),
      ),
    );
  }
}

/// A 34pt rounded-square chip button; tints toward the accent when [active].
class _ChipIconButton extends StatelessWidget {
  const _ChipIconButton({
    required this.icon,
    required this.active,
    required this.tooltip,
    required this.ka,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final String tooltip;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: active,
        label: tooltip,
        excludeSemantics: true,
        child: Material(
          color: active ? ka.accent.withValues(alpha: 0.12) : ka.surface,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(11),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: active
                      ? ka.accent.withValues(alpha: 0.4)
                      : ka.hairline,
                ),
              ),
              child: Icon(
                icon,
                size: 18,
                color: active ? ka.accent : ka.inkMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A mode selection carried through the popup: the mode plus, for Ka-Chaow,
/// which of its three surfaces (word / sentence / book) to show.
class _ModeChoice {
  const _ModeChoice(this.mode, [this.style]);

  final ReaderMode mode;
  final KaChaowStyle? style;
}

/// The reading-mode selector: a labelled pill that opens a refined menu.
/// Ka-Chaow leads with an indented word / sentence / book sub-choice row.
class _ModeMenu extends StatelessWidget {
  const _ModeMenu({
    required this.value,
    required this.style,
    required this.ka,
    required this.onChanged,
  });

  final ReaderMode value;
  final KaChaowStyle style;
  final KaTheme ka;
  final void Function(ReaderMode mode, {KaChaowStyle? style}) onChanged;

  @override
  Widget build(BuildContext context) {
    final isKaChaow = value == ReaderMode.kaChaow;
    // The pill names what's on screen — "Word", "Read", "Listen". The
    // crosshair icon already says "Ka-Chaow", and a two-part label didn't
    // fit beside the other chips on a 320pt phone.
    final label = isKaChaow
        ? _styleLabel(context, style)
        : _modeLabel(context, value);
    final icon = isKaChaow && style == KaChaowStyle.book
        ? context.icons.book
        : _modeIcon(context, value);
    return PopupMenuButton<_ModeChoice>(
      tooltip: AppLocalizations.of(context)!.tooltipReadingMode,
      onOpened: Haptics.tap,
      onSelected: (choice) {
        Haptics.tick();
        onChanged(choice.mode, style: choice.style);
      },
      position: PopupMenuPosition.under,
      offset: const Offset(0, 8),
      color: ka.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.3),
      // Round the trigger's own tap highlight to match the pill, and clip
      // item highlights to the menu's rounded shape.
      borderRadius: BorderRadius.circular(11),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: ka.hairline),
      ),
      constraints: const BoxConstraints(minWidth: 236, maxWidth: 300),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: const _ModeChoice(ReaderMode.normal),
          height: 52,
          child: _ModeMenuRow(
            mode: ReaderMode.normal,
            selected: value == ReaderMode.normal,
            ka: ka,
          ),
        ),
        const PopupMenuDivider(height: 8),
        PopupMenuItem(
          value: const _ModeChoice(ReaderMode.kaChaow),
          height: 52,
          child: _ModeMenuRow(
            mode: ReaderMode.kaChaow,
            selected: isKaChaow,
            ka: ka,
          ),
        ),
        // The sub-choice row isn't itself a menu item — each chip pops the
        // menu with its own mode+style choice.
        PopupMenuItem(
          enabled: false,
          height: 40,
          padding: const EdgeInsets.only(left: 16, right: 12),
          child: Row(
            children: [
              const SizedBox(width: 30),
              for (final s in KaChaowStyle.values) ...[
                _StyleChip(
                  label: _styleLabel(context, s),
                  active: isKaChaow && s == style,
                  ka: ka,
                  onTap: () => Navigator.pop(
                    context,
                    _ModeChoice(ReaderMode.kaChaow, s),
                  ),
                ),
                if (s != KaChaowStyle.values.last) const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        const PopupMenuDivider(height: 8),
        PopupMenuItem(
          value: const _ModeChoice(ReaderMode.audio),
          height: 52,
          child: _ModeMenuRow(
            mode: ReaderMode.audio,
            selected: value == ReaderMode.audio,
            ka: ka,
          ),
        ),
      ],
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: ka.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: ka.hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: ka.accent),
            const SizedBox(width: 7),
            Text(label, style: ka.ui(size: 12.5, weight: FontWeight.w600)),
            const SizedBox(width: 3),
            Icon(context.icons.chevronDown, size: 17, color: ka.inkFaint),
          ],
        ),
      ),
    );
  }
}

/// A small selectable chip for the Ka-Chaow word / sentence / book choice.
class _StyleChip extends StatelessWidget {
  const _StyleChip({
    required this.label,
    required this.active,
    required this.ka,
    required this.onTap,
  });

  final String label;
  final bool active;
  final KaTheme ka;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? ka.accent.withValues(alpha: 0.12) : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: () {
          Haptics.tick();
          onTap();
        },
        borderRadius: BorderRadius.circular(9),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: active ? ka.accent.withValues(alpha: 0.4) : ka.hairline,
            ),
          ),
          child: Text(
            label,
            style: ka
                .ui(
                  size: 12,
                  weight: active ? FontWeight.w600 : FontWeight.w500,
                )
                .copyWith(color: active ? ka.accent : ka.inkMuted),
          ),
        ),
      ),
    );
  }
}

class _ModeMenuRow extends StatelessWidget {
  const _ModeMenuRow({
    required this.mode,
    required this.selected,
    required this.ka,
  });

  final ReaderMode mode;
  final bool selected;
  final KaTheme ka;

  @override
  Widget build(BuildContext context) {
    final label = _modeLabel(context, mode);
    final icon = _modeIcon(context, mode);
    final color = selected ? ka.accent : ka.ink;
    return Row(
      children: [
        Icon(icon, size: 18, color: selected ? ka.accent : ka.inkMuted),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: ka
                    .ui(
                      size: 14,
                      weight: selected ? FontWeight.w600 : FontWeight.w500,
                    )
                    .copyWith(color: color),
              ),
              Text(
                _modeDescription(context, mode),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(size: 11).copyWith(color: ka.inkMuted),
              ),
            ],
          ),
        ),
        if (selected) Icon(context.icons.check, size: 17, color: ka.accent),
      ],
    );
  }
}

/// Bottom controls: progress scrubber, WPM gauge + step, play/pause. Listens
/// to the controller for playback state and to currentIndex for live values.
/// In audio mode the play button gains sentence rewind/forward companions and
/// a sleep-timer chip.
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

  /// The reader's scrub lock: disables the progress slider so a stray drag
  /// can't move the reading position.
  final bool positionLocked;

  /// Audio mode: podcast-style transport (rewind / play / forward + sleep).
  final bool audioMode;
  final SleepTimerController? sleepTimer;

  @override
  State<ReaderControls> createState() => _ReaderControlsState();
}

class _ReaderControlsState extends State<ReaderControls> {
  int? _scrubStart;

  RsvpController get controller => widget.controller;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
      child: Column(
        children: [
          // Progress scrubber.
          AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              return ValueListenableBuilder<int>(
                valueListenable: controller.currentIndex,
                builder: (context, index, _) {
                  return SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      activeTrackColor: ka.accent,
                      inactiveTrackColor: ka.hairline,
                      thumbColor: ka.accent,
                      overlayColor: ka.accent.withValues(alpha: 0.14),
                      // Locked: same shape, quieter colours — the position
                      // readout stays legible, the thumb just won't move.
                      disabledActiveTrackColor: ka.accent.withValues(
                        alpha: 0.35,
                      ),
                      disabledInactiveTrackColor: ka.hairline,
                      disabledThumbColor: ka.accent.withValues(alpha: 0.5),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 15,
                      ),
                    ),
                    child: Slider(
                      value: controller.length < 2
                          ? 0
                          : (index / (controller.length - 1)).clamp(0.0, 1.0),
                      onChangeStart: widget.positionLocked
                          ? null
                          : (_) => _scrubStart = controller.index,
                      onChanged: widget.positionLocked
                          ? null
                          : (v) => controller.seekTo(
                              ((controller.length - 1) * v).round(),
                            ),
                      onChangeEnd: widget.positionLocked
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
                  );
                },
              );
            },
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _StepButton(
                icon: context.icons.minus,
                onTap: () {
                  Haptics.tick();
                  controller.adjustWpm(-controller.settings.wpmStep);
                },
              ),
              WpmGauge(controller: controller),
              _StepButton(
                icon: context.icons.add,
                onTap: () {
                  Haptics.tick();
                  controller.adjustWpm(controller.settings.wpmStep);
                },
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedBuilder(
            animation: controller,
            builder: (context, _) {
              final play = _PlayButton(
                isPlaying: controller.isPlaying,
                accent: ka.accent,
                onTap: () {
                  Haptics.press();
                  controller.toggle();
                },
              );
              if (!widget.audioMode) return play;
              return SizedBox(
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _TransportButton(
                          icon: context.icons.skipBack,
                          onTap: () {
                            Haptics.tick();
                            controller.rewindSentence();
                          },
                        ),
                        const SizedBox(width: 26),
                        play,
                        const SizedBox(width: 26),
                        _TransportButton(
                          icon: context.icons.skipForward,
                          onTap: () {
                            Haptics.tick();
                            controller.skipSentence();
                          },
                        ),
                      ],
                    ),
                    if (widget.sleepTimer != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: _SleepChip(
                          timer: widget.sleepTimer!,
                          ka: ka,
                          onTap: () => showSleepTimerSheet(
                            context,
                            timer: widget.sleepTimer!,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// A round sentence-skip button flanking the audio-mode play control.
class _TransportButton extends StatelessWidget {
  const _TransportButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Material(
      color: ka.surface,
      shape: CircleBorder(side: BorderSide(color: ka.hairline)),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 46,
          height: 46,
          child: Icon(icon, size: 20, color: ka.inkMuted),
        ),
      ),
    );
  }
}

/// The sleep-timer chip: quiet moon when off; accent-tinted with the
/// remaining time (or the chapter marker) while armed.
class _SleepChip extends StatelessWidget {
  const _SleepChip({
    required this.timer,
    required this.ka,
    required this.onTap,
  });

  final SleepTimerController timer;
  final KaTheme ka;
  final VoidCallback onTap;

  String _countdown(Duration d) {
    final mins = d.inMinutes;
    final secs = d.inSeconds % 60;
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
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
          return Tooltip(
            message: l10n.sleepTimer,
            child: Material(
              color: armed ? ka.accent.withValues(alpha: 0.12) : ka.surface,
              borderRadius: BorderRadius.circular(11),
              child: InkWell(
                onTap: () {
                  Haptics.tap();
                  onTap();
                },
                borderRadius: BorderRadius.circular(11),
                child: Container(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: armed
                          ? ka.accent.withValues(alpha: 0.4)
                          : ka.hairline,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        context.icons.sleep,
                        size: 16,
                        color: armed ? ka.accent : ka.inkMuted,
                      ),
                      if (label != null) ...[
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: ka
                              .mono(size: 11.5)
                              .copyWith(
                                color: ka.accent,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// The sleep-timer preset picker, styled after the bookmarks sheet.
Future<void> showSleepTimerSheet(
  BuildContext context, {
  required SleepTimerController timer,
}) {
  final ka = KaTheme.of(context);
  final l10n = AppLocalizations.of(context)!;
  String presetLabel(SleepPreset p) => switch (p) {
    SleepPreset.off => l10n.sleepTimerOff,
    SleepPreset.m5 => l10n.sleepTimerMinutes(5),
    SleepPreset.m15 => l10n.sleepTimerMinutes(15),
    SleepPreset.m30 => l10n.sleepTimerMinutes(30),
    SleepPreset.m60 => l10n.sleepTimerMinutes(60),
    SleepPreset.endOfChapter => l10n.sleepTimerEndOfChapter,
  };
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: ka.surface,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              l10n.sleepTimer.toUpperCase(),
              style: ka
                  .ui(size: 11, weight: FontWeight.w600)
                  .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
            ),
          ),
          for (final p in SleepPreset.values)
            ListTile(
              dense: true,
              leading: Icon(
                p == SleepPreset.off
                    ? sheetContext.icons.close
                    : sheetContext.icons.sleep,
                size: 18,
                color: p == timer.preset.value ? ka.accent : ka.inkMuted,
              ),
              title: Text(
                presetLabel(p),
                style: ka
                    .ui(
                      size: 14,
                      weight: p == timer.preset.value
                          ? FontWeight.w600
                          : FontWeight.w500,
                    )
                    .copyWith(
                      color: p == timer.preset.value ? ka.accent : ka.ink,
                    ),
              ),
              trailing: p == timer.preset.value
                  ? Icon(sheetContext.icons.check, size: 17, color: ka.accent)
                  : null,
              onTap: () {
                Haptics.tick();
                timer.start(p);
                Navigator.pop(sheetContext);
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return IconButton(
      onPressed: onTap,
      icon: Icon(icon, color: ka.inkMuted),
      style: IconButton.styleFrom(
        backgroundColor: ka.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: ka.hairline),
        ),
      ),
    );
  }
}

class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.isPlaying,
    required this.accent,
    required this.onTap,
  });

  final bool isPlaying;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: accent,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.35),
              blurRadius: 24,
              spreadRadius: 2,
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          child: Icon(
            isPlaying ? context.icons.pause : context.icons.play,
            key: ValueKey(isPlaying),
            color: Colors.white,
            size: 32,
          ),
        ),
      ),
    );
  }
}
