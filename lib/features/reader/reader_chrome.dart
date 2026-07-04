import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import 'wpm_gauge.dart';

/// Reading-mode labels, shared by the top-bar pill and its menu.
const _kModeLabels = <ReaderMode, String>{
  ReaderMode.flashWord: 'Word',
  ReaderMode.flashSentence: 'Sentence',
  ReaderMode.bookGuided: 'Book',
  ReaderMode.normal: 'Normal',
};

/// The glyph for a reading mode, resolved to the active icon set.
IconData _modeIcon(BuildContext context, ReaderMode mode) {
  final icons = context.icons;
  return switch (mode) {
    ReaderMode.flashWord => icons.focusCrosshair,
    ReaderMode.flashSentence => icons.notes,
    ReaderMode.bookGuided => icons.book,
    ReaderMode.normal => icons.bookmark,
  };
}

/// Top bar: back, title, mode pill, scrub lock, progress. A single quiet
/// chip vocabulary keeps it cohesive and out of the way of the reading.
class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.controller,
    required this.book,
    required this.positionLocked,
    required this.onToggleLock,
    required this.readingMode,
    required this.onChangeMode,
    this.onShowBookmarks,
  });

  final RsvpController controller;
  final Book book;
  final bool positionLocked;
  final VoidCallback onToggleLock;
  final ReaderMode readingMode;
  final ValueChanged<ReaderMode> onChangeMode;

  /// When set (Normal mode), shows a bookmark chip that opens the list.
  final VoidCallback? onShowBookmarks;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 12, 4),
      child: Row(
        children: [
          _RoundIconButton(
            icon: context.icons.back,
            tooltip: 'Library',
            ka: ka,
            onTap: () => Navigator.of(context).maybePop(),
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
          _ModeMenu(value: readingMode, ka: ka, onChanged: onChangeMode),
          const SizedBox(width: 6),
          if (onShowBookmarks != null)
            // Normal mode: bookmarks instead of the scrub lock (there is no
            // pace cursor to protect).
            _ChipIconButton(
              icon: context.icons.bookmark,
              active: false,
              tooltip: 'Bookmarks',
              ka: ka,
              onTap: () {
                Haptics.tap();
                onShowBookmarks!();
              },
            )
          else
            _ChipIconButton(
              icon: positionLocked
                  ? context.icons.lock
                  : context.icons.lockOpen,
              active: positionLocked,
              tooltip: positionLocked ? 'Scrubbing locked' : 'Lock scrubbing',
              ka: ka,
              onTap: () {
                Haptics.tick();
                onToggleLock();
              },
            ),
          const SizedBox(width: 8),
          ValueListenableBuilder<int>(
            valueListenable: controller.currentIndex,
            builder: (context, index, child) => SizedBox(
              width: 38,
              child: Text(
                '${(controller.progress * 100).toStringAsFixed(0)}%',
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
        ],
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
                color: active ? ka.accent.withValues(alpha: 0.4) : ka.hairline,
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
    );
  }
}

/// The reading-mode selector: a labelled pill that opens a refined menu.
class _ModeMenu extends StatelessWidget {
  const _ModeMenu({
    required this.value,
    required this.ka,
    required this.onChanged,
  });

  final ReaderMode value;
  final KaTheme ka;
  final ValueChanged<ReaderMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = _kModeLabels[value]!;
    final icon = _modeIcon(context, value);
    return PopupMenuButton<ReaderMode>(
      tooltip: 'Reading mode',
      initialValue: value,
      onSelected: (mode) {
        Haptics.tick();
        onChanged(mode);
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
      constraints: const BoxConstraints(minWidth: 184),
      itemBuilder: (context) => [
        for (final mode in ReaderMode.values)
          PopupMenuItem(
            value: mode,
            height: 46,
            child: _ModeMenuRow(
              mode: mode,
              selected: mode == value,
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
            Text(
              label,
              style: ka.ui(size: 12.5, weight: FontWeight.w600),
            ),
            const SizedBox(width: 3),
            Icon(
              context.icons.chevronDown,
              size: 17,
              color: ka.inkFaint,
            ),
          ],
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
    final label = _kModeLabels[mode]!;
    final icon = _modeIcon(context, mode);
    final color = selected ? ka.accent : ka.ink;
    return Row(
      children: [
        Icon(icon, size: 18, color: selected ? ka.accent : ka.inkMuted),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: ka.ui(
              size: 14,
              weight: selected ? FontWeight.w600 : FontWeight.w500,
            ).copyWith(color: color),
          ),
        ),
        if (selected)
          Icon(context.icons.check, size: 17, color: ka.accent),
      ],
    );
  }
}

/// Bottom controls: progress scrubber, WPM gauge + step, play/pause. Listens
/// to the controller for playback state and to currentIndex for live values.
class ReaderControls extends StatefulWidget {
  const ReaderControls({super.key, required this.controller, this.onScrubJump});

  final RsvpController controller;

  /// Fired when a scrubber drag moved the cursor, with the pre-drag index,
  /// so the reader can offer an undo.
  final void Function(int previousIndex)? onScrubJump;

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
                      onChangeStart: (_) => _scrubStart = controller.index,
                      onChanged: (v) => controller.seekTo(
                        ((controller.length - 1) * v).round(),
                      ),
                      onChangeEnd: (_) {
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
            builder: (context, _) => _PlayButton(
              isPlaying: controller.isPlaying,
              accent: ka.accent,
              onTap: () {
                Haptics.press();
                controller.toggle();
              },
            ),
          ),
        ],
      ),
    );
  }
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
