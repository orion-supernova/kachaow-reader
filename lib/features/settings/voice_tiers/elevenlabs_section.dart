import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/pro/pro.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/engines/elevenlabs/cloud_voice_notices.dart';
import '../../audio/engines/elevenlabs/elevenlabs_auth.dart';
import '../../audio/engines/elevenlabs/elevenlabs_models.dart';
import '../../audio/engines/elevenlabs/elevenlabs_providers.dart';
import '../../audio/engines/voice_tier.dart';
import 'studio_devices_screen.dart';
import 'voice_tier_kit.dart';

/// The cloud tier (Pro): ElevenLabs voices that Ka-Chaow provides through
/// its own proxy — no account or key of the user's. Everyone sees the
/// voices and can play their free preview clips; choosing one goes through
/// the paywall. Pro users see their monthly allowance (as listening time
/// per quality tier, from the server's numbers), the tier and their devices.
class ElevenLabsSection extends ConsumerStatefulWidget {
  const ElevenLabsSection({
    super.key,
    required this.samples,
    required this.selected,
    required this.onSelect,
  });

  final VoiceSamplePlayer samples;
  final String selected;

  /// Selects an encoded voice (`eleven:VOICE_ID`).
  final ValueChanged<String> onSelect;

  @override
  ConsumerState<ElevenLabsSection> createState() => _ElevenLabsSectionState();
}

class _ElevenLabsSectionState extends ConsumerState<ElevenLabsSection> {
  /// Preview clips fetched this session, by voice id (free, but don't
  /// re-download on every tap).
  final Map<String, Uint8List> _previewBytes = {};
  Future<int>? _cacheSize;

  @override
  void initState() {
    super.initState();
    // The allowance, fresh each time the screen opens (Pro only).
    unawaited(
      Future<void>.microtask(() {
        if (mounted) return refreshElevenLabsQuota(ref);
      }),
    );
  }

  Future<bool> _ensurePro() =>
      ProPaywall.ensure(context, ref, ProFeature.elevenLabsVoices);

  Future<void> _choose(ElevenLabsVoice voice) async {
    if (!await _ensurePro() || !mounted) return;
    await ref
        .read(elevenLabsPrefsProvider)
        .rememberVoiceName(voice.id, voice.name);
    ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
    widget.onSelect('${VoicePrefix.elevenLabs}${voice.id}');
    unawaited(_sample(voice, toggle: false));
    unawaited(refreshElevenLabsQuota(ref));
  }

  Future<void> _sample(ElevenLabsVoice voice, {bool toggle = true}) async {
    final key = '${VoicePrefix.elevenLabs}${voice.id}';
    if (toggle &&
        (widget.samples.isPlaying(key) || widget.samples.isLoading(key))) {
      await widget.samples.stop();
      return;
    }
    Haptics.tap();
    final l10n = AppLocalizations.of(context)!;
    final client = ref.read(elevenLabsClientProvider);
    final engine = ref.read(elevenLabsSpeechEngineProvider);
    final isPro = canUseProFeature(ref, ProFeature.elevenLabsVoices);
    await widget.samples.playBytes(key, () async {
      final cached = _previewBytes[voice.id];
      if (cached != null) return cached;
      Uint8List? bytes;
      final url = voice.previewUrl;
      if (url != null) {
        // ElevenLabs' public preview clip: free, no key involved.
        bytes = await client.fetchPreview(url);
      } else if (isPro) {
        // No public preview: synthesize the short preview line through
        // the proxy (counts against the allowance).
        bytes = await engine.previewSynthesizedBytes(
          voiceId: voice.id,
          text: l10n.voicePreviewText,
        );
      }
      if (bytes != null) _previewBytes[voice.id] = bytes;
      return bytes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isPro = ref.watch(proStatusProvider);
    final gated = tierRequiresPro(VoiceTier.elevenLabs);
    final header = TierHeader(
      title: l10n.vo4TierCloud,
      description: l10n.vo4TierCloudDesc,
      pro: gated,
      feature: ProFeature.elevenLabsVoices,
    );
    // Kill switch: switched off in this build, or the service can't be
    // reached / isn't serving voices. Show a calm note instead of errors.
    if (!TtsProxyConfig.enabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, _pausedGroup(l10n, canRetry: false)],
      );
    }
    final voicesAsync = ref.watch(elevenLabsVoicesProvider);
    final paused =
        voicesAsync.hasError ||
        (voicesAsync.hasValue && (voicesAsync.value ?? const []).isEmpty);
    if (paused) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, _pausedGroup(l10n, canRetry: true)],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        if (isPro || !gated) ...[
          _accountGroup(l10n),
          const SizedBox(height: 12),
        ],
        KaGroup(
          margin: EdgeInsets.zero,
          children: _voiceRows(l10n, voicesAsync),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            l10n.vo4CloudPrivacy,
            key: const ValueKey('studio-voices-privacy'),
            style: KaTheme.of(
              context,
            ).ui(size: 12.5, color: KaTheme.of(context).inkMuted),
          ),
        ),
        if (isPro || !gated) _cacheGroup(l10n),
      ],
    );
  }

  /// "Taking a short break": the service is off or out of reach. Calm, no
  /// warning colours; other voices on the page keep working.
  Widget _pausedGroup(AppLocalizations l10n, {required bool canRetry}) {
    final ka = KaTheme.of(context);
    return KaGroup(
      key: const ValueKey('studio-voices-paused'),
      margin: EdgeInsets.zero,
      children: [
        VoiceInfoRow(
          icon: context.icons.sleep,
          tone: ka.inkMuted,
          title: l10n.vo4CloudPausedTitle,
          body: l10n.vo4CloudPausedBody,
          action: canRetry
              ? KaButton(
                  label: l10n.vo4CloudRetry,
                  style: KaButtonStyle.tonal,
                  onPressed: () => ref.invalidate(elevenLabsVoicesProvider),
                )
              : null,
        ),
      ],
    );
  }

  /// Allowance, quality tier, devices and the last problem (Pro).
  Widget _accountGroup(AppLocalizations l10n) {
    final ka = KaTheme.of(context);
    final prefs = ref.watch(elevenLabsPrefsProvider);
    return KaGroup(
      margin: EdgeInsets.zero,
      children: [
        ValueListenableBuilder<TtsQuota?>(
          valueListenable: ref.watch(elevenLabsQuotaProvider),
          builder: (context, quota, _) => KaListRow(
            key: const ValueKey('studio-allowance'),
            title: l10n.vo4CloudAllowance,
            subtitle: quota == null
                ? l10n.vo4CloudAllowanceUnknown
                : studioAllowanceText(context, l10n, quota),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.vo4CloudTier,
                style: ka.ui(
                  size: 13,
                  weight: FontWeight.w600,
                  color: ka.inkMuted,
                ),
              ),
              const SizedBox(height: 8),
              _TierPicker(
                value: prefs.tier,
                onChanged: (t) async {
                  Haptics.tap();
                  await prefs.setTier(t);
                  ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 8),
              Text(
                l10n.vo4CloudTierNote,
                style: ka.ui(size: 12.5, color: ka.inkMuted),
              ),
            ],
          ),
        ),
        KaListRow(
          key: const ValueKey('studio-devices'),
          title: l10n.vo4CloudDevices,
          onTap: () => unawaited(openStudioDevices(context)),
        ),
        ValueListenableBuilder<ElevenLabsException?>(
          valueListenable: ref.watch(elevenLabsHealthProvider),
          builder: (context, problem, _) => problem == null
              ? const SizedBox.shrink()
              : VoiceInfoRow(
                  icon: context.icons.warning,
                  tone: ka.accent,
                  title: l10n.vo4FallbackNote,
                  body: elevenLabsErrorText(context, l10n, problem),
                  action: switch (problem.kind) {
                    ElevenLabsErrorKind.notPro => KaButton(
                      label: l10n.vo4CloudGetPro,
                      style: KaButtonStyle.tonal,
                      onPressed: () => unawaited(
                        ProPaywall.presenter(
                          context,
                          ProFeature.elevenLabsVoices,
                        ),
                      ),
                    ),
                    ElevenLabsErrorKind.deviceLimit ||
                    ElevenLabsErrorKind.deviceRemoved => KaButton(
                      label: l10n.vo4CloudDevices,
                      style: KaButtonStyle.tonal,
                      onPressed: () => unawaited(openStudioDevices(context)),
                    ),
                    _ => null,
                  },
                ),
        ),
      ],
    );
  }

  List<Widget> _voiceRows(
    AppLocalizations l10n,
    AsyncValue<List<ElevenLabsVoice>> voicesAsync,
  ) {
    final ka = KaTheme.of(context);
    return voicesAsync.when(
      loading: () => [
        SizedBox(
          height: 64,
          child: Center(
            child: Text(
              l10n.vo4CloudVoicesLoading,
              style: ka.ui(size: 13.5, color: ka.inkMuted),
            ),
          ),
        ),
      ],
      // Normally handled by the calm "short break" card in [build].
      error: (_, _) => [
        VoiceInfoRow(
          icon: context.icons.sleep,
          tone: ka.inkMuted,
          title: l10n.vo4CloudPausedTitle,
          body: l10n.vo4CloudPausedBody,
        ),
      ],
      data: (voices) => voices.isEmpty
          ? [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  l10n.vo4CloudNoVoices,
                  style: ka.ui(size: 13.5, color: ka.inkMuted),
                ),
              ),
            ]
          : [for (final v in voices) _voiceRow(v)],
    );
  }

  Widget _cacheGroup(AppLocalizations l10n) {
    final cache = ref.watch(elevenLabsCacheProvider);
    _cacheSize ??= cache.sizeBytes();
    return FutureBuilder<int>(
      future: _cacheSize,
      builder: (context, snap) {
        final bytes = snap.data ?? 0;
        if (bytes < 1024 * 1024) return const SizedBox.shrink();
        return KaGroup(
          margin: const EdgeInsets.only(top: 12),
          children: [
            KaListRow(
              title: l10n.vo4CloudClearCache,
              subtitle: l10n.vo4CloudCacheSize(
                (bytes / (1024 * 1024)).toStringAsFixed(0),
              ),
              onTap: () async {
                Haptics.tick();
                await cache.clear();
                if (mounted) setState(() => _cacheSize = cache.sizeBytes());
              },
            ),
          ],
        );
      },
    );
  }

  Widget _voiceRow(ElevenLabsVoice v) {
    final key = '${VoicePrefix.elevenLabs}${v.id}';
    return VoiceRow(
      name: v.name,
      subtitle: v.subtitle.isEmpty ? null : v.subtitle,
      selected: widget.selected == key,
      onTap: () => unawaited(_choose(v)),
      sampleState: widget.samples.isPlaying(key)
          ? true
          : widget.samples.isLoading(key)
          ? false
          : null,
      onSample: () => unawaited(_sample(v)),
    );
  }
}

class _TierPicker extends StatelessWidget {
  const _TierPicker({required this.value, required this.onChanged});

  final StudioVoiceTier value;
  final ValueChanged<StudioVoiceTier> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaSegmented<StudioVoiceTier>(
      value: value,
      options: [
        (StudioVoiceTier.standard, l10n.vo4CloudTierStandard),
        (StudioVoiceTier.premium, l10n.vo4CloudTierPremium),
      ],
      onChanged: onChanged,
    );
  }
}
