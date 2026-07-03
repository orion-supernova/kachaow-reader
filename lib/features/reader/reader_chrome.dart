import 'package:flutter/material.dart';

import '../../core/theme/ka_theme.dart';
import '../../data/db/app_database.dart';
import '../../engine/rsvp_controller.dart';
import '../../models/app_settings.dart';
import 'wpm_gauge.dart';

/// Top bar: back button, title, mode switch, scrub lock, book view, progress.
/// Kept minimal so the reading surface stays the focus.
class ReaderTopBar extends StatelessWidget {
  const ReaderTopBar({
    super.key,
    required this.controller,
    required this.book,
    required this.positionLocked,
    required this.onToggleLock,
    required this.onOpenBook,
    required this.readingMode,
    required this.onChangeMode,
  });

  final RsvpController controller;
  final Book book;
  final bool positionLocked;
  final VoidCallback onToggleLock;
  final VoidCallback onOpenBook;
  final ReaderMode readingMode;
  final ValueChanged<ReaderMode> onChangeMode;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 2),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(Icons.arrow_back_rounded, color: ka.inkMuted),
            tooltip: 'Library',
          ),
          Expanded(
            child: Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka
                  .ui(size: 13.5, weight: FontWeight.w500)
                  .copyWith(color: ka.inkMuted),
            ),
          ),
          _ModeMenu(value: readingMode, ka: ka, onChanged: onChangeMode),
          IconButton(
            onPressed: onToggleLock,
            icon: Icon(
              positionLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
              color: positionLocked ? ka.accent : ka.inkMuted,
              size: 20,
            ),
            tooltip: positionLocked ? 'Scrubbing locked' : 'Lock scrubbing',
          ),
          IconButton(
            onPressed: onOpenBook,
            icon: Icon(Icons.menu_book_rounded, color: ka.inkMuted, size: 20),
            tooltip: 'Book view',
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 8),
            child: ValueListenableBuilder<int>(
              valueListenable: controller.currentIndex,
              builder: (context, index, child) => Text(
                '${(controller.progress * 100).toStringAsFixed(0)}%',
                style: ka.mono(size: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Popup that switches the reading mode (Word / Sentence / Book).
class _ModeMenu extends StatelessWidget {
  const _ModeMenu({
    required this.value,
    required this.ka,
    required this.onChanged,
  });

  final ReaderMode value;
  final KaTheme ka;
  final ValueChanged<ReaderMode> onChanged;

  static const _labels = {
    ReaderMode.flashWord: ('Word', Icons.crop_16_9_rounded),
    ReaderMode.flashSentence: ('Sentence', Icons.notes_rounded),
    ReaderMode.bookGuided: ('Book', Icons.menu_book_rounded),
  };

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<ReaderMode>(
      tooltip: 'Reading mode',
      initialValue: value,
      onSelected: onChanged,
      icon: Icon(_labels[value]!.$2, color: ka.inkMuted, size: 20),
      itemBuilder: (context) => [
        for (final mode in ReaderMode.values)
          PopupMenuItem(
            value: mode,
            child: Row(
              children: [
                Icon(
                  _labels[mode]!.$2,
                  size: 18,
                  color: mode == value ? ka.accent : ka.inkMuted,
                ),
                const SizedBox(width: 10),
                Text(_labels[mode]!.$1),
              ],
            ),
          ),
      ],
    );
  }
}

/// Bottom controls: WPM gauge + play/pause + step. Listens to the
/// controller for playback state and to currentIndex for the live WPM.
class ReaderControls extends StatelessWidget {
  const ReaderControls({super.key, required this.controller});

  final RsvpController controller;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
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
                      trackHeight: 2,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 14,
                      ),
                    ),
                    child: Slider(
                      value: controller.length < 2
                          ? 0
                          : index / (controller.length - 1),
                      onChanged: (v) => controller.seekTo(
                        ((controller.length - 1) * v).round(),
                      ),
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
                icon: Icons.remove_rounded,
                onTap: () => controller.adjustWpm(-controller.settings.wpmStep),
              ),
              WpmGauge(controller: controller),
              _StepButton(
                icon: Icons.add_rounded,
                onTap: () => controller.adjustWpm(controller.settings.wpmStep),
              ),
            ],
          ),
          const SizedBox(height: 16),
          AnimatedBuilder(
            animation: controller,
            builder: (context, _) => _PlayButton(
              isPlaying: controller.isPlaying,
              accent: ka.accent,
              onTap: controller.toggle,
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
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            key: ValueKey(isPlaying),
            color: Colors.white,
            size: 32,
          ),
        ),
      ),
    );
  }
}
