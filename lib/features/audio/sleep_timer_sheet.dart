import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/haptics.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../reader/sleep_timer.dart';

const _tabular = [FontFeature.tabularFigures()];

String _clock(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// The Listen-mode sleep timer: presets (minutes / end of chapter) plus a
/// live countdown with ±5 min fine-tune — the same state the Android media
/// notification edits, so a change made there shows up here at once and
/// vice versa.
Future<void> showListenSleepSheet(
  BuildContext context, {
  required SleepTimerController timer,
}) {
  return showKaSheet<void>(
    context,
    builder: (sheetContext) => ListenSleepSheet(timer: timer),
  );
}

class ListenSleepSheet extends StatelessWidget {
  const ListenSleepSheet({super.key, required this.timer});

  final SleepTimerController timer;

  /// Only Android's media notification edits the sleep timer; iOS's Now
  /// Playing card has no place for it.
  static bool get _hasLockScreenControls =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Widget build(BuildContext context) {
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
    final step = SleepTimerController.adjustStep.inMinutes;
    return SafeArea(
      top: false,
      child: ListenableBuilder(
        listenable: timer.changes,
        builder: (context, _) {
          final mode = timer.mode;
          final left = timer.remaining.value;
          final String headline = switch (mode) {
            SleepMode.off => l10n.au4SleepOff,
            SleepMode.countdown => l10n.au4SleepLeft(
              _clock(left ?? Duration.zero),
            ),
            SleepMode.endOfChapter => l10n.au4SleepAtChapterEnd,
          };
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KaSheetHeader(
                  title: l10n.sleepTimer,
                  onClose: () => Navigator.pop(context),
                  closeTooltip: l10n.au4Close,
                ),
                // The live state + fine-tune, like the lock-screen widget.
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  decoration: BoxDecoration(
                    color: ka.surfaceRaised,
                    borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        context.icons.sleep,
                        size: 22,
                        color: mode == SleepMode.off ? ka.inkMuted : ka.accent,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            headline,
                            style: ka
                                .ui(size: 17, weight: FontWeight.w600)
                                .copyWith(fontFeatures: _tabular),
                          ),
                        ),
                      ),
                      KaIconButton(
                        icon: context.icons.minus,
                        tooltip: l10n.au4SleepRemoveMinutes(step),
                        onPressed: mode == SleepMode.off
                            ? null
                            : () {
                                Haptics.tick();
                                timer.adjust(-SleepTimerController.adjustStep);
                              },
                      ),
                      const SizedBox(width: 8),
                      KaIconButton(
                        icon: context.icons.add,
                        tooltip: l10n.au4SleepAddMinutes(step),
                        onPressed: () {
                          Haptics.tick();
                          timer.adjust(SleepTimerController.adjustStep);
                        },
                      ),
                    ],
                  ),
                ),
                KaGroup(
                  margin: const EdgeInsets.only(top: 14),
                  dividerIndent: 52,
                  footer: _hasLockScreenControls
                      ? l10n.au4SleepLockScreenHint
                      : null,
                  children: [
                    for (final p in SleepPreset.values)
                      KaListRow(
                        title: presetLabel(p),
                        chevron: false,
                        leading: Icon(
                          p == SleepPreset.off
                              ? context.icons.close
                              : context.icons.sleep,
                          size: 20,
                          color: p == timer.preset.value
                              ? ka.accent
                              : ka.inkMuted,
                        ),
                        trailing: p == timer.preset.value
                            ? Icon(
                                context.icons.check,
                                size: 18,
                                color: ka.accent,
                              )
                            : null,
                        onTap: () {
                          Haptics.tick();
                          timer.start(p);
                          Navigator.pop(context);
                        },
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
