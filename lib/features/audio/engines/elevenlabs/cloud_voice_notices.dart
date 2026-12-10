import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/pro/pro.dart';
import '../../../../core/theme/ka_toast.dart';
import '../../../../l10n/app_localizations.dart';
import 'elevenlabs_models.dart';
import 'elevenlabs_providers.dart';

/// A date like "Jan 1, 2027" / "1 Oca 2027" for the allowance reset.
String cloudResetDate(BuildContext context, DateTime at) => DateFormat.yMMMd(
  Localizations.localeOf(context).toLanguageTag(),
).format(at.toLocal());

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
        e.kind == ElevenLabsErrorKind.unavailable;
    if (!lasting || !shown.add(e.kind)) return;
    final ctx = context();
    if (!ctx.mounted) return;
    final l10n = AppLocalizations.of(ctx);
    if (l10n == null) return;
    KaToast.show(
      ctx,
      message: elevenLabsErrorText(ctx, l10n, e),
      duration: const Duration(seconds: 6),
      actionLabel: e.kind == ElevenLabsErrorKind.notPro
          ? l10n.vo4CloudGetPro
          : null,
      onAction: e.kind == ElevenLabsErrorKind.notPro
          ? () {
              final c = context();
              if (c.mounted) {
                unawaited(ProPaywall.presenter(c, ProFeature.elevenLabsVoices));
              }
            }
          : null,
    );
  }

  health.addListener(onChange);
  return () => health.removeListener(onChange);
}
