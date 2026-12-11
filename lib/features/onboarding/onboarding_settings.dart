import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/theme/ka_toast.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../pro/pro_glyphs.dart';
import 'goal_reminders.dart';
import 'onboarding_flow.dart';
import 'onboarding_kit.dart';
import 'onboarding_state.dart';
import 'steps_personal.dart' show kReminderTimes;

/// Settings rows owned by onboarding: replay the tour, redo the
/// personalisation, and (unless [includeReminder] is off, when the reminder
/// lives in its own section as [GoalReminderRow]) the daily reminder.
class TourSettingsGroup extends ConsumerWidget {
  const TourSettingsGroup({
    super.key,
    this.header,
    this.includeReminder = true,
  });

  final String? header;
  final bool includeReminder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final reminderShown =
        includeReminder &&
        ref.watch(goalReminderSchedulerProvider).isSupported;
    return KaGroup(
      header: header,
      dividerIndent: 60,
      children: [
        KaListRow(
          key: const ValueKey('settings-replay-tour'),
          leading: KaIconBadge(
            icon: KaGlyphs.sparkleFill,
            color: const Color(0xFFE0703F),
          ),
          title: l10n.ob4ReplayTour,
          subtitle: l10n.ob4ReplayTourLine,
          onTap: () => openOnboardingReplay(context, OnboardingMode.tour),
        ),
        KaListRow(
          key: const ValueKey('settings-redo-personal'),
          leading: KaIconBadge(
            icon: KaGlyphs.paletteFill,
            color: const Color(0xFF3B9878),
          ),
          title: l10n.ob4RedoPersonal,
          subtitle: l10n.ob4RedoPersonalLine,
          onTap: () =>
              openOnboardingReplay(context, OnboardingMode.personalise),
        ),
        if (reminderShown) const GoalReminderRow(),
      ],
    );
  }
}

/// The daily reminder row: its time (or Off); a tap opens the reminder
/// sheet. Only add it where `goalReminderSchedulerProvider` is supported.
class GoalReminderRow extends ConsumerWidget {
  const GoalReminderRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final reminder = ref.watch(reminderProvider);
    final ml = MaterialLocalizations.of(context);
    final time = ml.formatTimeOfDay(
      TimeOfDay(hour: reminder.hour, minute: reminder.minute),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return KaListRow(
      key: const ValueKey('settings-reminder'),
      leading: KaIconBadge(
        icon: KaGlyphs.bellFill,
        color: const Color(0xFFD2577E),
      ),
      title: l10n.ob4ReminderRow,
      value: reminder.enabled ? time : l10n.ob4Off,
      onTap: () => showKaSheet<void>(
        context,
        builder: (_) => const _ReminderSheet(),
      ),
    );
  }
}

class _ReminderSheet extends ConsumerStatefulWidget {
  const _ReminderSheet();

  @override
  ConsumerState<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends ConsumerState<_ReminderSheet> {
  bool _busy = false;

  Future<void> _set(bool on, (int, int) t) async {
    setState(() => _busy = true);
    final l10n = AppLocalizations.of(context)!;
    final n = ref.read(reminderProvider.notifier);
    if (on) {
      final ok = await n.enable(t.$1, t.$2);
      if (!ok && mounted) {
        KaToast.show(
          context,
          message: l10n.ob4ReminderDenied,
          icon: context.icons.info,
        );
      }
    } else {
      await n.disable();
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final r = ref.watch(reminderProvider);
    final ml = MaterialLocalizations.of(context);
    final use24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final current = (r.hour, r.minute);
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.ob4ReminderRow,
              onClose: () => Navigator.of(context).maybePop(),
              closeTooltip: l10n.ob4Close,
            ),
            KaGroup(
              margin: EdgeInsets.zero,
              children: [
                KaListRow(
                  title: l10n.ob4ReminderRow,
                  subtitle: l10n.ob4ReminderSheetLine,
                  trailing: KaSwitch(
                    value: r.enabled,
                    semanticLabel: l10n.ob4ReminderRow,
                    onChanged: _busy ? null : (v) => _set(v, current),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in kReminderTimes)
                  ObChip(
                    label: ml.formatTimeOfDay(
                      TimeOfDay(hour: t.$1, minute: t.$2),
                      alwaysUse24HourFormat: use24,
                    ),
                    selected: r.enabled && current == t,
                    onTap: () => unawaited(_set(true, t)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              l10n.ob4ReminderSheetFoot,
              style: ka.ui(size: 12.5, color: ka.inkFaint),
            ),
          ],
        ),
      ),
    );
  }
}
