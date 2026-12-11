import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/voice_tiers/voice_tier_kit.dart' show VoiceInfoRow;
import '../engines/advanced_voices.dart';
import '../engines/sherpa_tts_isolate.dart';
import 'voice_speed_check.dart';

/// Starts a speed check of [model] on this device, timing [voiceId] when
/// it belongs to the model (the voice the reader picked), else the model's
/// first voice. A no-op unless the model is on disk.
void startVoiceSpeedCheck(
  WidgetRef ref,
  AdvancedModel model, {
  required String localeCode,
  String? voiceId,
}) {
  final voices = ref.read(advancedVoiceStoreProvider);
  final picked = advancedVoiceById(voiceId ?? '');
  final voice = picked != null && picked.modelId == model.id
      ? picked
      : kAdvancedVoices.firstWhere((v) => v.modelId == model.id);
  final spec = voices.specFor(voice.id);
  if (spec == null) return;
  unawaited(
    ref
        .read(voiceSpeedCheckProvider)
        .check(voice, spec, localeCode: localeCode),
  );
}

/// Whether [VoiceSpeedCheckRow] has anything to say for [model], so the
/// card doesn't get an empty row (and a stray divider).
bool voiceSpeedRowVisible(
  AdvancedVoiceStore store,
  VoiceSpeedCheckStore checks,
  AdvancedModel model,
) =>
    store.statusOf(model.id) == AdvancedModelStatus.ready ||
    checks.isRunning(model.id) ||
    checks.hasFailed(model.id) ||
    checks.resultForModel(model.id) != null ||
    model.family == SherpaFamily.kokoro;

/// The device-speed line under an Advanced model: how well it runs here
/// (great / fine / too slow, with a gentle recommendation), a check in
/// progress, or an offer to check. Renders nothing when there is nothing
/// useful to say.
class VoiceSpeedCheckRow extends ConsumerWidget {
  const VoiceSpeedCheckRow({
    super.key,
    required this.model,
    required this.localeCode,
    this.selectedVoiceId,
  });

  final AdvancedModel model;
  final String localeCode;

  /// The Advanced voice id currently chosen (no prefix), if any.
  final String? selectedVoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final checks = ref.watch(voiceSpeedCheckProvider);
    final store = ref.watch(advancedVoiceStoreProvider);
    final ready = store.statusOf(model.id) == AdvancedModelStatus.ready;
    final result = checks.resultForModel(model.id);

    void run() {
      Haptics.tap();
      startVoiceSpeedCheck(
        ref,
        model,
        localeCode: localeCode,
        voiceId: selectedVoiceId,
      );
    }

    Widget? action(String label) => ready
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: KaButton(
              label: label,
              icon: context.icons.catSpeed,
              style: KaButtonStyle.tonal,
              onPressed: run,
            ),
          )
        : null;

    if (checks.isRunning(model.id)) {
      return VoiceInfoRow(
        icon: context.icons.catSpeed,
        tone: ka.inkMuted,
        title: l10n.vinfraSpeedChecking,
        body: l10n.vinfraSpeedCheckingBody(model.name),
        action: const Align(
          alignment: AlignmentDirectional.centerStart,
          child: KaLoader(size: 4),
        ),
      );
    }

    if (result != null) {
      switch (result.verdict) {
        case VoiceSpeedVerdict.great:
          return VoiceInfoRow(
            icon: context.icons.check,
            tone: ka.accent,
            title: l10n.vinfraSpeedGreat,
            body: l10n.vinfraSpeedGreatBody,
            action: action(l10n.vinfraSpeedCheckAgain),
          );
        case VoiceSpeedVerdict.ok:
          return VoiceInfoRow(
            icon: context.icons.catSpeed,
            tone: ka.inkMuted,
            title: l10n.vinfraSpeedOk,
            body: l10n.vinfraSpeedOkBody,
            action: action(l10n.vinfraSpeedCheckAgain),
          );
        case VoiceSpeedVerdict.tooSlow:
          final other = _betterModel(checks);
          return VoiceInfoRow(
            icon: context.icons.warning,
            tone: ka.accent,
            title: l10n.vinfraSpeedTooSlow,
            body: other != null
                ? l10n.vinfraSpeedTooSlowTryModel(model.name, other.name)
                : l10n.vinfraSpeedTooSlowTryNeural(model.name),
            action: action(l10n.vinfraSpeedCheckAgain),
          );
      }
    }

    if (checks.hasFailed(model.id)) {
      return VoiceInfoRow(
        icon: context.icons.info,
        tone: ka.inkMuted,
        title: l10n.vinfraSpeedFailed,
        body: l10n.vinfraSpeedFailedBody,
        action: action(l10n.vinfraSpeedCheckAgain),
      );
    }

    if (ready) {
      return VoiceInfoRow(
        icon: context.icons.catSpeed,
        tone: ka.inkMuted,
        title: l10n.vinfraSpeedUnknown,
        body: l10n.vinfraSpeedUnknownBody(model.name),
        action: action(l10n.vinfraSpeedCheckAction),
      );
    }

    // Not downloaded and never measured: Kokoro is the one worth a word of
    // warning up front, since it's too slow on many phones.
    if (model.family == SherpaFamily.kokoro) {
      return VoiceInfoRow(
        icon: context.icons.info,
        tone: ka.inkMuted,
        title: l10n.vinfraKokoroHeadsUp,
        body: l10n.vinfraKokoroHeadsUpBody,
      );
    }
    return const SizedBox.shrink();
  }

  /// Another Advanced model already measured as running well here and
  /// speaking the reader's language, to suggest instead.
  AdvancedModel? _betterModel(VoiceSpeedCheckStore checks) {
    for (final m in kAdvancedModels) {
      if (m.id == model.id || !m.speaks(localeCode)) continue;
      final r = checks.resultForModel(m.id);
      if (r != null && r.verdict != VoiceSpeedVerdict.tooSlow) return m;
    }
    return null;
  }
}
