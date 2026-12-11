import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/pro/pro.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/neural_voices.dart';
import '../reader/speech_engine.dart';
import '../reader/tts_service.dart';
import '../settings/voice_settings_screen.dart';
import '../settings/voice_tiers/studio_quality.dart';
import '../settings/voice_tiers/voice_tier_kit.dart';
import 'engines/advanced_voices.dart';
import 'engines/elevenlabs/cloud_voice_notices.dart';
import 'engines/elevenlabs/elevenlabs_auth.dart';
import 'engines/elevenlabs/elevenlabs_models.dart';
import 'engines/elevenlabs/elevenlabs_providers.dart';
import 'engines/elevenlabs/studio_voice_labels.dart';
import 'engines/voice_tier.dart';
import 'listen_speed_control.dart';
import 'listening_speed.dart';
import 'speech_rate.dart';

/// Opens Listen's voice sheet: the voice reading now (with a preview),
/// the listening speed, Studio quality and allowance (Pro), a quick switch
/// between the voices that are ready to read, and the way to all voices.
///
/// [onWillPreview] runs before any preview plays (the reader pauses the
/// narration so two voices never talk at once).
Future<void> showListenVoiceSheet(
  BuildContext context, {
  VoidCallback? onWillPreview,
}) {
  return showKaSheet<void>(
    context,
    builder: (_) => ListenVoiceSheet(onWillPreview: onWillPreview),
  );
}

class ListenVoiceSheet extends ConsumerStatefulWidget {
  const ListenVoiceSheet({super.key, this.onWillPreview});

  final VoidCallback? onWillPreview;

  @override
  ConsumerState<ListenVoiceSheet> createState() => _ListenVoiceSheetState();
}

class _ListenVoiceSheetState extends ConsumerState<ListenVoiceSheet> {
  late final TtsService _tts;
  late final VoiceSamplePlayer _samples;
  StreamSubscription<int?>? _ttsFinish;
  String? _ttsPreviewKey;
  Future<List<TtsVoice>>? _systemVoices;
  final Map<String, Uint8List> _studioClips = {};

  @override
  void initState() {
    super.initState();
    _tts = ref.read(ttsServiceProvider);
    _samples = VoiceSamplePlayer(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _samples.onWillPlay = () {
      widget.onWillPreview?.call();
      unawaited(_tts.stop());
    };
    _ttsFinish = _tts.onFinish.listen((_) {
      final key = _ttsPreviewKey;
      if (key != null) _samples.externalEnded(key);
    });
    _systemVoices = _tts.getVoices(
      language: ref.read(settingsProvider).localeCode,
    );
    // The allowance, fresh each time the sheet opens (Pro only).
    unawaited(
      Future<void>.microtask(() {
        if (mounted) return refreshElevenLabsQuota(ref);
      }),
    );
  }

  @override
  void dispose() {
    if (_ttsPreviewKey != null) unawaited(_tts.stop());
    _ttsFinish?.cancel();
    _samples.dispose();
    super.dispose();
  }

  // ---- Choosing ------------------------------------------------------------

  void _select(String encoded) {
    if (ref.read(settingsProvider).narrationVoice == encoded) return;
    Haptics.tap();
    unawaited(_samples.stop());
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(narrationVoice: encoded));
  }

  Future<void> _selectStudio(ElevenLabsVoice voice) async {
    if (!await ProPaywall.ensure(context, ref, ProFeature.elevenLabsVoices) ||
        !mounted) {
      return;
    }
    await ref
        .read(elevenLabsPrefsProvider)
        .rememberVoiceName(voice.id, studioVoiceDisplayName(voice.name));
    ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
    if (!mounted) return;
    _select('${VoicePrefix.elevenLabs}${voice.id}');
  }

  // ---- Previews ------------------------------------------------------------

  /// A device voice says the preview line at the listening speed.
  Future<void> _previewSystem(String key, String? voiceId) async {
    if (_samples.isPlaying(key)) {
      await _samples.stop();
      await _tts.stop();
      return;
    }
    Haptics.tap();
    final l10n = AppLocalizations.of(context)!;
    final locale = ref.read(settingsProvider).localeCode;
    final engine = ref.read(systemSpeechEngineProvider);
    final speed = ref
        .read(listeningSpeedsProvider.notifier)
        .speedFor(systemListenVoice(key, defaultTargetPlatform));
    await _tts.stop();
    _ttsPreviewKey = key;
    // An external sample skips onWillPlay: pause the narration here.
    widget.onWillPreview?.call();
    await _samples.markExternal(key);
    if (!mounted) return;
    await _tts.speak(
      text: l10n.voicePreviewText,
      language: locale,
      voiceId: voiceId,
      rate: engine.nativeRateFor(speechRateForWpm(speed * engine.naturalWpm)),
    );
  }

  void _previewAsset(String key, String asset) {
    if (_samples.isPlaying(key)) {
      unawaited(_samples.stop());
      return;
    }
    Haptics.tap();
    unawaited(_samples.playAsset(key, asset));
  }

  Future<void> _previewStudio(ElevenLabsVoice voice) async {
    final key = '${VoicePrefix.elevenLabs}${voice.id}';
    if (_samples.isPlaying(key) || _samples.isLoading(key)) {
      await _samples.stop();
      return;
    }
    Haptics.tap();
    final l10n = AppLocalizations.of(context)!;
    final client = ref.read(elevenLabsClientProvider);
    final engine = ref.read(elevenLabsSpeechEngineProvider);
    final isPro = canUseProFeature(ref, ProFeature.elevenLabsVoices);
    await _samples.playBytes(key, () async {
      final cached = _studioClips[voice.id];
      if (cached != null) return cached;
      Uint8List? bytes;
      final url = voice.previewUrl;
      if (url != null) {
        bytes = await client.fetchPreview(url);
      } else if (isPro) {
        bytes = await engine.previewSynthesizedBytes(
          voiceId: voice.id,
          text: l10n.voicePreviewText,
        );
      }
      if (bytes != null) _studioClips[voice.id] = bytes;
      return bytes;
    });
  }

  bool? _sampleState(String key) => _samples.isPlaying(key)
      ? true
      : _samples.isLoading(key)
      ? false
      : null;

  // ---- Build ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final selected = ref.watch(
      settingsProvider.select((s) => s.narrationVoice),
    );
    final locale = ref.watch(settingsProvider.select((s) => s.localeCode));
    final isPro = ref.watch(proStatusProvider);
    final studioOk =
        TtsProxyConfig.enabled &&
        (isPro || !tierRequiresPro(VoiceTier.elevenLabs));
    final sel = VoiceSelection.parse(selected);
    final studioSelected = sel.tier == VoiceTier.elevenLabs && sel.id != null;
    final studioVoices = TtsProxyConfig.enabled
        ? ref.watch(elevenLabsVoicesProvider)
        : const AsyncValue<List<ElevenLabsVoice>>.data([]);
    final voices = studioVoices.value ?? const <ElevenLabsVoice>[];

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.listenVoiceSheetTitle,
              onClose: () => Navigator.pop(context),
              closeTooltip: l10n.au4Close,
            ),
            KaGroup(
              margin: const EdgeInsets.only(top: 4),
              header: l10n.listenVoiceNow,
              children: [_currentVoiceRow(l10n, sel, locale, voices)],
            ),
            // Speed, in its own raised card like the transport's.
            Container(
              margin: const EdgeInsets.only(top: 18),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              decoration: BoxDecoration(
                color: ka.surfaceRaised,
                borderRadius: BorderRadius.circular(KaTheme.radiusGroup),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.listenSpeedTitle,
                    style: ka.ui(
                      size: 13,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const ListenSpeedControl(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                l10n.listenSpeedPerVoice,
                style: ka.ui(size: 12.5, color: ka.inkMuted),
              ),
            ),
            if (studioSelected && studioOk) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
                child: Text(
                  l10n.vo4CloudTier,
                  style: ka.ui(size: 15, weight: FontWeight.w600),
                ),
              ),
              StudioQualityPicker(
                samples: _samples,
                voiceId: sel.id,
                voiceName: _studioName(sel.id!, voices),
              ),
            ],
            if (isPro && TtsProxyConfig.enabled) _allowanceLine(l10n),
            KaGroup(
              margin: const EdgeInsets.only(top: 22),
              header: l10n.listenVoiceSwitch,
              children: _switchRows(l10n, selected, locale, voices, studioOk),
            ),
            KaGroup(
              margin: const EdgeInsets.only(top: 12),
              children: [
                KaListRow(
                  key: const ValueKey('listen-voice-all'),
                  title: l10n.listenVoiceAll,
                  subtitle: l10n.listenVoiceAllBody,
                  onTap: () {
                    unawaited(_samples.stop());
                    Navigator.of(context).push(
                      KaPageRoute(builder: (_) => const VoiceSettingsScreen()),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String? _studioName(String id, List<ElevenLabsVoice> voices) {
    for (final v in voices) {
      if (v.id == id) return studioVoiceDisplayName(v.name);
    }
    final remembered = ref.read(elevenLabsPrefsProvider).voiceName(id);
    return remembered == null ? null : studioVoiceDisplayName(remembered);
  }

  /// This month's Studio time left at the current quality.
  Widget _allowanceLine(AppLocalizations l10n) {
    final ka = KaTheme.of(context);
    return ValueListenableBuilder<TtsQuota?>(
      valueListenable: ref.watch(elevenLabsQuotaProvider),
      builder: (context, quota, _) {
        if (quota == null) return const SizedBox.shrink();
        final tier = ref.read(elevenLabsPrefsProvider).tier;
        final text = quota.exhausted
            ? l10n.vo4CloudAllowanceUsedUp
            : l10n.listenVoiceStudioLeft(
                studioDuration(l10n, quota.minutesLeft(tier)),
              );
        return Padding(
          key: const ValueKey('listen-voice-allowance'),
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Text(
            text,
            style: ka
                .ui(size: 12.5, weight: FontWeight.w600, color: ka.inkMuted)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        );
      },
    );
  }

  /// The voice reading now, what kind it is, and its preview.
  Widget _currentVoiceRow(
    AppLocalizations l10n,
    VoiceSelection sel,
    String locale,
    List<ElevenLabsVoice> voices,
  ) {
    final id = sel.id;
    final key = sel.encoded;
    if (id == null) {
      return VoiceRow(
        name: l10n.voiceAuto,
        subtitle: l10n.listenVoiceKindDevice,
        onTap: null,
        sampleState: _sampleState(key),
        onSample: () => unawaited(_previewSystem(key, null)),
      );
    }
    switch (sel.tier) {
      case VoiceTier.system:
        return FutureBuilder<List<TtsVoice>>(
          future: _systemVoices,
          builder: (context, snap) => VoiceRow(
            name: _systemName(id, snap.data),
            subtitle: l10n.listenVoiceKindDevice,
            onTap: null,
            sampleState: _sampleState(key),
            onSample: () => unawaited(_previewSystem(key, id)),
          ),
        );
      case VoiceTier.neural:
        return VoiceRow(
          name: neuralVoiceById(id)?.name ?? id,
          subtitle: l10n.listenVoiceKindOnDevice,
          onTap: null,
          sampleState: _sampleState(key),
          onSample: () => _previewAsset(key, 'assets/voice_samples/$id.wav'),
        );
      case VoiceTier.advanced:
        final voice = advancedVoiceById(id);
        return VoiceRow(
          name: voice?.name ?? id,
          subtitle: l10n.listenVoiceKindOnDevice,
          onTap: null,
          sampleState: _sampleState(key),
          onSample: voice == null
              ? null
              : () => _previewAsset(key, voice.sampleAsset(locale)),
        );
      case VoiceTier.elevenLabs:
        final tier = ref.watch(elevenLabsPrefsProvider).tier;
        final qualityKey = studioQualitySampleKey(id, tier);
        return VoiceRow(
          name: _studioName(id, voices) ?? id,
          subtitle: l10n.listenVoiceKindStudio(studioTierName(l10n, tier)),
          onTap: null,
          sampleState: _sampleState(qualityKey),
          // The voice as it reads now: in the quality in use.
          onSample: canUseProFeature(ref, ProFeature.elevenLabsVoices)
              ? () => unawaited(
                  playStudioQualitySample(
                    ref,
                    _samples,
                    voiceId: id,
                    tier: tier,
                    text: l10n.voicePreviewText,
                  ),
                )
              : null,
        );
    }
  }

  String _systemName(String id, List<TtsVoice>? voices) {
    for (final v in voices ?? const <TtsVoice>[]) {
      if (v.id == id) return v.name;
    }
    final tail = id.split('.').last;
    return tail.isEmpty ? id : tail;
  }

  /// Every voice that can read right now: automatic, the chosen device
  /// voice, downloaded on-device voices, and Studio Voices.
  List<Widget> _switchRows(
    AppLocalizations l10n,
    String selected,
    String locale,
    List<ElevenLabsVoice> voices,
    bool studioOk,
  ) {
    final neuralStore = ref.watch(neuralVoiceStoreProvider);
    final advancedStore = ref.watch(advancedVoiceStoreProvider);
    final sel = VoiceSelection.parse(selected);
    final rows = <Widget>[
      VoiceRow(
        key: const ValueKey('listen-voice-auto'),
        name: l10n.voiceAuto,
        subtitle: l10n.listenVoiceKindDevice,
        selected: selected == 'auto',
        onTap: () => _select('auto'),
      ),
    ];
    if (sel.tier == VoiceTier.system && sel.id != null) {
      rows.add(
        FutureBuilder<List<TtsVoice>>(
          future: _systemVoices,
          builder: (context, snap) => VoiceRow(
            name: _systemName(sel.id!, snap.data),
            subtitle: l10n.listenVoiceKindDevice,
            selected: true,
            onTap: () {},
          ),
        ),
      );
    }
    for (final v in kNeuralVoiceCatalog) {
      if (neuralStore.statusOf(v.id) != NeuralVoiceStatus.ready) continue;
      final key = '${VoicePrefix.neural}${v.id}';
      rows.add(
        VoiceRow(
          name: v.name,
          subtitle: l10n.listenVoiceKindOnDevice,
          selected: selected == key,
          onTap: () => _select(key),
          sampleState: _sampleState(key),
          onSample: () =>
              _previewAsset(key, 'assets/voice_samples/${v.id}.wav'),
        ),
      );
    }
    for (final v in kAdvancedVoices) {
      if (advancedStore.specFor(v.id) == null) continue;
      final key = '${VoicePrefix.advanced}${v.id}';
      rows.add(
        VoiceRow(
          name: v.name,
          subtitle: l10n.listenVoiceKindOnDevice,
          selected: selected == key,
          onTap: () => _select(key),
          sampleState: _sampleState(key),
          onSample: () => _previewAsset(key, v.sampleAsset(locale)),
        ),
      );
    }
    for (final v in voices) {
      final key = '${VoicePrefix.elevenLabs}${v.id}';
      rows.add(
        VoiceRow(
          key: ValueKey('listen-voice-$key'),
          name: studioVoiceDisplayName(v.name),
          subtitle: studioVoiceSubtitle(v, l10n),
          pill: studioOk ? null : 'Pro',
          selected: selected == key,
          onTap: () => unawaited(_selectStudio(v)),
          sampleState: _sampleState(key),
          onSample: () => unawaited(_previewStudio(v)),
        ),
      );
    }
    return rows;
  }
}
