import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/pro/pro.dart';
import '../../../../core/theme/ka_toast.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../settings/voice_tiers/studio_devices_screen.dart';
import 'elevenlabs_models.dart';
import 'elevenlabs_providers.dart';

/// A date like "Jan 1, 2027" / "1 Oca 2027" for the allowance reset.
String cloudResetDate(BuildContext context, DateTime at) => DateFormat.yMMMd(
  Localizations.localeOf(context).toLanguageTag(),
).format(at.toLocal());

/// Listening time like "1 h 40 min" / "1 sa 40 dk" / "50 min".
String studioDuration(AppLocalizations l10n, int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return h == 0 ? l10n.vo4DurationM(m) : l10n.vo4DurationHm(h, m);
}

/// The allowance as the server reports it, in listening time per tier:
/// "1 h 40 min Standard or 50 min Premium left this month · Renews Jan 1".
String studioAllowanceText(
  BuildContext context,
  AppLocalizations l10n,
  TtsQuota q,
) {
  final left = q.exhausted
      ? l10n.vo4CloudAllowanceUsedUp
      : l10n.vo4CloudAllowanceMinutes(
          studioDuration(l10n, q.minutesLeft(StudioVoiceTier.standard)),
          studioDuration(l10n, q.minutesLeft(StudioVoiceTier.premium)),
        );
  final reset = q.resetsAt;
  return reset == null
      ? left
      : '$left · ${l10n.vo4CloudAllowanceRenews(cloudResetDate(context, reset))}';
}

/// User-facing copy for a cloud-voice problem. Every message says what
/// narration does meanwhile (the device voice takes over).
String elevenLabsErrorText(
  BuildContext context,
  AppLocalizations l10n,
  ElevenLabsException e,
) => switch (e.kind) {
  ElevenLabsErrorKind.notPro => l10n.vo4ErrNotPro,
  ElevenLabsErrorKind.quotaExceeded =>
    e.resetsAt == null
        ? l10n.vo4ErrQuota
        : l10n.vo4ErrQuotaReset(cloudResetDate(context, e.resetsAt!)),
  ElevenLabsErrorKind.rateLimited => l10n.vo4ErrRateLimited,
  ElevenLabsErrorKind.voiceNotFound => l10n.vo4ErrVoiceMissing,
  ElevenLabsErrorKind.unavailable => l10n.vo4ErrUnavailable,
  ElevenLabsErrorKind.offline => l10n.vo4ErrOffline,
  ElevenLabsErrorKind.deviceLimit => l10n.vo4ErrDeviceLimit(e.maxDevices ?? 5),
  ElevenLabsErrorKind.deviceRemoved =>
    e.retryAt == null
        ? l10n.vo4ErrDeviceRemovedSoon
        : l10n.vo4ErrDeviceRemoved(cloudResetDate(context, e.retryAt!)),
  ElevenLabsErrorKind.server ||
  ElevenLabsErrorKind.unknown => l10n.vo4ErrServer,
};

/// Tells a listener, once per reading session, when cloud narration had to
/// hand over to the device voice for a reason that will last (allowance
/// used up, not Pro, unavailable). Transient hiccups stay silent: narration
/// already carried on and cloud audio comes back by itself.
///
/// Returns a function that detaches the listener.
VoidCallback attachCloudVoiceNotices({
  required WidgetRef ref,
  required BuildContext Function() context,
}) {
  final health = ref.read(elevenLabsHealthProvider);
  final shown = <ElevenLabsErrorKind>{};
  void onChange() {
    final e = health.value;
    if (e == null) return;
    final lasting =
        e.kind == ElevenLabsErrorKind.quotaExceeded ||
        e.kind == ElevenLabsErrorKind.notPro ||
        e.kind == ElevenLabsErrorKind.unavailable ||
        e.kind == ElevenLabsErrorKind.deviceLimit ||
        e.kind == ElevenLabsErrorKind.deviceRemoved;
    if (!lasting || !shown.add(e.kind)) return;
    final ctx = context();
    if (!ctx.mounted) return;
    final l10n = AppLocalizations.of(ctx);
    if (l10n == null) return;
    final devices =
        e.kind == ElevenLabsErrorKind.deviceLimit ||
        e.kind == ElevenLabsErrorKind.deviceRemoved;
    KaToast.show(
      ctx,
      message: elevenLabsErrorText(ctx, l10n, e),
      duration: const Duration(seconds: 6),
      actionLabel: e.kind == ElevenLabsErrorKind.notPro
          ? l10n.vo4CloudGetPro
          : devices
          ? l10n.vo4CloudDevices
          : null,
      onAction: e.kind == ElevenLabsErrorKind.notPro
          ? () {
              final c = context();
              if (c.mounted) {
                unawaited(ProPaywall.presenter(c, ProFeature.elevenLabsVoices));
              }
            }
          : devices
          ? () {
              final c = context();
              if (c.mounted) unawaited(openStudioDevices(c));
            }
          : null,
    );
  }

  health.addListener(onChange);
  return () => health.removeListener(onChange);
}
