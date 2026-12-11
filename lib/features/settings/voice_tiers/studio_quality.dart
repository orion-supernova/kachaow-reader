import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/engines/elevenlabs/cloud_voice_notices.dart';
import '../../audio/engines/elevenlabs/elevenlabs_models.dart';
import '../../audio/engines/elevenlabs/elevenlabs_providers.dart';
import 'voice_tier_kit.dart';

/// Localized name of a Studio quality tier.
String studioTierName(AppLocalizations l10n, StudioVoiceTier tier) =>
    switch (tier) {
      StudioVoiceTier.standard => l10n.vo4CloudTierStandard,
      StudioVoiceTier.premium => l10n.vo4CloudTierPremium,
    };

/// The sample key of [voiceId] read in [tier] (one per pair, so each
/// quality card shows its own play state).
String studioQualitySampleKey(String voiceId, StudioVoiceTier tier) =>
    'quality:${tier.id}:$voiceId';

/// Short clips of a voice in each quality, fetched once per app run (each
/// one is a real synthesis that counts against the allowance, if lightly).
final Map<String, Uint8List> _qualityClips = {};

/// Plays the preview line in [voiceId]'s voice at [tier] through [samples]
/// (tap again to stop).
Future<void> playStudioQualitySample(
  WidgetRef ref,
  VoiceSamplePlayer samples, {
  required String voiceId,
  required StudioVoiceTier tier,
  required String text,
}) async {
  final key = studioQualitySampleKey(voiceId, tier);
  if (samples.isPlaying(key) || samples.isLoading(key)) {
    await samples.stop();
    return;
  }
  Haptics.tap();
  final engine = ref.read(elevenLabsSpeechEngineProvider);
  await samples.playBytes(key, () async {
    final cached = _qualityClips[key];
    if (cached != null) return cached;
    final bytes = await engine.previewSynthesizedBytes(
      voiceId: voiceId,
      text: text,
      tier: tier,
    );
    if (bytes != null) _qualityClips[key] = bytes;
    return bytes;
  });
}

/// Studio quality as a setting of the narration, not a filter of voices:
/// two cards (Standard, Premium) that say what each sounds like and costs,
/// how long the allowance lasts in each, and play the selected voice in
/// that quality so the difference can be heard.
///
/// Used by the voice screen's Studio section and Listen's voice sheet.
class StudioQualityPicker extends ConsumerStatefulWidget {
  const StudioQualityPicker({
    super.key,
    required this.samples,
    this.voiceId,
    this.voiceName,
    this.onChanged,
    this.showIntro = true,
  });

  final VoiceSamplePlayer samples;

  /// The Studio Voice the previews use (null: none chosen yet).
  final String? voiceId;
  final String? voiceName;

  /// After the tier changed (the reader restarts the sentence with it).
  final ValueChanged<StudioVoiceTier>? onChanged;

  /// The one-line explanation above the cards.
  final bool showIntro;

  @override
  ConsumerState<StudioQualityPicker> createState() =>
      _StudioQualityPickerState();
}

class _StudioQualityPickerState extends ConsumerState<StudioQualityPicker> {
  Future<void> _pick(StudioVoiceTier tier) async {
    final prefs = ref.read(elevenLabsPrefsProvider);
    if (prefs.tier == tier) return;
    Haptics.tap();
    await prefs.setTier(tier);
    ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call(tier);
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final current = ref.watch(elevenLabsPrefsProvider).tier;
    return ValueListenableBuilder<TtsQuota?>(
      valueListenable: ref.watch(elevenLabsQuotaProvider),
      builder: (context, quota, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showIntro)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                l10n.studioQualityIntro,
                style: ka
                    .ui(size: 13, color: ka.inkMuted)
                    .copyWith(height: 1.35),
              ),
            ),
          for (final tier in StudioVoiceTier.values) ...[
            _QualityCard(
              key: ValueKey('studio-quality-${tier.id}'),
              tier: tier,
              selected: tier == current,
              body: switch (tier) {
                StudioVoiceTier.standard => l10n.studioQualityStandardBody,
                StudioVoiceTier.premium => l10n.studioQualityPremiumBody,
              },
              timeLeft: quota == null || quota.exhausted
                  ? null
                  : l10n.studioQualityTimeLeft(
                      studioDuration(l10n, quota.minutesLeft(tier)),
                    ),
              voiceName: widget.voiceName,
              sampleState: widget.voiceId == null
                  ? null
                  : _sampleState(studioQualitySampleKey(widget.voiceId!, tier)),
              onSample: widget.voiceId == null
                  ? null
                  : () => unawaited(
                      playStudioQualitySample(
                        ref,
                        widget.samples,
                        voiceId: widget.voiceId!,
                        tier: tier,
                        text: l10n.voicePreviewText,
                      ),
                    ),
              onTap: () => unawaited(_pick(tier)),
            ),
            if (tier != StudioVoiceTier.values.last) const SizedBox(height: 8),
          ],
          if (widget.voiceId == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                l10n.studioQualityPickVoice,
                style: ka.ui(size: 12.5, color: ka.inkMuted),
              ),
            ),
        ],
      ),
    );
  }

  /// null idle, true playing, false loading.
  bool? _sampleState(String key) => widget.samples.isPlaying(key)
      ? true
      : widget.samples.isLoading(key)
      ? false
      : null;
}

class _QualityCard extends StatelessWidget {
  const _QualityCard({
    super.key,
    required this.tier,
    required this.selected,
    required this.body,
    required this.timeLeft,
    required this.voiceName,
    required this.sampleState,
    required this.onSample,
    required this.onTap,
  });

  final StudioVoiceTier tier;
  final bool selected;
  final String body;
  final String? timeLeft;
  final String? voiceName;
  final bool? sampleState;
  final VoidCallback? onSample;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final name = studioTierName(l10n, tier);
    final playing = sampleState == true;
    final loading = sampleState == false;
    final card = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: selected
            ? ka.accent.withValues(
                alpha: ka.brightness == Brightness.dark ? 0.16 : 0.08,
              )
            : ka.surfaceRaised,
        borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
        border: Border.all(
          color: selected ? ka.accent : ka.hairline,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Row(
        children: [
          // A radio mark: one quality is always the one in use.
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: selected ? ka.accent : null,
              border: Border.all(
                color: selected ? ka.accent : ka.inkFaint,
                width: 1.5,
              ),
            ),
            child: selected
                ? Icon(context.icons.check, size: 14, color: ka.canvas)
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(name, style: ka.ui(size: 15.5, weight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: ka
                      .ui(size: 12.5, color: ka.inkMuted)
                      .copyWith(height: 1.3),
                ),
                if (timeLeft != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    timeLeft!,
                    style: ka
                        .ui(
                          size: 12,
                          weight: FontWeight.w600,
                          color: ka.inkMuted,
                        )
                        .copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ],
            ),
          ),
          if (onSample != null) ...[
            const SizedBox(width: 6),
            loading
                ? const SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(child: KaLoader(size: 4)),
                  )
                : KaIconButton(
                    icon: playing ? context.icons.stop : context.icons.play,
                    size: 36,
                    iconSize: 16,
                    selected: playing,
                    tooltip: playing
                        ? l10n.uiVoiceStopSample
                        : l10n.studioQualityHear(voiceName ?? '', name),
                    onPressed: onSample,
                  ),
          ],
        ],
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: KaPressable(
        pressedScale: 0.98,
        onTap: onTap,
        borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
        child: card,
      ),
    );
  }
}
