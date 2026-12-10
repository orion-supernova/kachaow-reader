import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../engine/rsvp_controller.dart';
import '../../l10n/app_localizations.dart';
import '../../models/app_settings.dart';

/// Tracks *reading* time (accumulated only while playing) and surfaces
/// wellbeing nudges: the 20-20-20 eye-rest rule and Pomodoro work/break
/// cycles. Renders a dismissible banner at the top of the reader.
class ReaderWellbeing extends StatefulWidget {
  const ReaderWellbeing({
    super.key,
    required this.controller,
    required this.settings,
  });

  final RsvpController controller;
  final AppSettings settings;

  @override
  State<ReaderWellbeing> createState() => _ReaderWellbeingState();
}

class _ReaderWellbeingState extends State<ReaderWellbeing> {
  static const _tick = Duration(seconds: 10);

  Timer? _timer;
  int _restSeconds = 0;
  int _pomodoroSeconds = 0;
  _Nudge? _nudge;

  @override
  void initState() {
    super.initState();
    _restart();
  }

  @override
  void didUpdateWidget(ReaderWellbeing old) {
    super.didUpdateWidget(old);
    // Restart only when the wellbeing knobs themselves change — the parent
    // rebuilds on every play/pause and settings tweak, and recreating the
    // periodic timer each time would discard the in-flight tick period, so
    // time would never accumulate.
    final s = widget.settings;
    final o = old.settings;
    if (s.restRemindersEnabled != o.restRemindersEnabled ||
        s.pomodoroEnabled != o.pomodoroEnabled ||
        s.pomodoroWorkMinutes != o.pomodoroWorkMinutes ||
        s.pomodoroBreakMinutes != o.pomodoroBreakMinutes) {
      _restart();
    }
  }

  void _restart() {
    _timer?.cancel();
    final s = widget.settings;
    if (!s.restRemindersEnabled && !s.pomodoroEnabled) {
      _timer = null;
      return;
    }
    _timer = Timer.periodic(_tick, (_) => _onTick());
  }

  void _onTick() {
    if (!widget.controller.isPlaying) return;
    final s = widget.settings;
    final l10n = AppLocalizations.of(context)!;
    _restSeconds += _tick.inSeconds;
    _pomodoroSeconds += _tick.inSeconds;

    if (s.restRemindersEnabled && _restSeconds >= 20 * 60) {
      _restSeconds = 0;
      _show(
        _Nudge(
          title: l10n.restYourEyes,
          message: l10n.restYourEyesBody,
          pausePlayback: false,
        ),
      );
    }
    if (s.pomodoroEnabled && _pomodoroSeconds >= s.pomodoroWorkMinutes * 60) {
      _pomodoroSeconds = 0;
      _show(
        _Nudge(
          title: l10n.takeABreak,
          message: l10n.takeABreakBody(
            s.pomodoroWorkMinutes,
            s.pomodoroBreakMinutes,
          ),
          pausePlayback: true,
        ),
      );
    }
  }

  void _show(_Nudge nudge) {
    if (nudge.pausePlayback) widget.controller.pause();
    setState(() => _nudge = nudge);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nudge = _nudge;
    if (nudge == null) return const SizedBox.shrink();
    final ka = KaTheme.of(context);
    return Positioned(
      top: 12,
      left: 16,
      right: 16,
      child: SafeArea(
        bottom: false,
        child: KaGlass(
          borderRadius: BorderRadius.circular(20),
          opacity: 0.94,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: ka.accent.withValues(alpha: 0.13),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    context.icons.wellbeing,
                    size: 19,
                    color: ka.accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nudge.title,
                        style: ka.ui(size: 14, weight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nudge.message,
                        style: ka
                            .ui(size: 12)
                            .copyWith(color: ka.inkMuted, height: 1.35),
                      ),
                    ],
                  ),
                ),
                KaIconButton(
                  icon: context.icons.close,
                  tooltip: AppLocalizations.of(context)!.rc2Dismiss,
                  size: 30,
                  iconSize: 14,
                  color: ka.inkMuted,
                  onPressed: () => setState(() => _nudge = null),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Nudge {
  const _Nudge({
    required this.title,
    required this.message,
    required this.pausePlayback,
  });

  final String title;
  final String message;
  final bool pausePlayback;
}
