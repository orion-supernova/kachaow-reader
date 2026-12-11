import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_page.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../audio/engines/advanced_voices.dart';
import '../audio/engines/elevenlabs/elevenlabs_providers.dart';
import '../audio/engines/elevenlabs/studio_voice_labels.dart';
import '../audio/engines/voice_tier.dart';
import '../reader/neural_voices.dart';
import '../audio/model_downloads/model_download_error_text.dart';
import '../reader/tts_service.dart';
import 'voice_tiers/advanced_section.dart';
import 'voice_tiers/elevenlabs_section.dart';
import 'voice_tiers/system_section.dart';
import 'voice_tiers/voice_tier_kit.dart';

/// True when a voice's locale (e.g. 'en-US') belongs to the app's language
/// code (e.g. 'en').
bool _matchesAppLocale(String voiceLocale, String appLocale) =>
    voiceLocale.toLowerCase().split(RegExp('[-_]')).first ==
    appLocale.toLowerCase();

/// A readable fallback when a stored system-voice id no longer resolves to
/// an installed voice (e.g. 'com.apple.ttsbundle.Samantha-compact').
String _fallbackSystemVoiceName(String id) {
  final tail = id.split('.').last;
  return tail.isEmpty ? id : tail;
}

/// Entry point for the voice manager: a row in the Sound settings card that
/// shows the current narration voice and pushes [VoiceSettingsScreen].
class NarrationVoiceTile extends ConsumerStatefulWidget {
  const NarrationVoiceTile({super.key});

  @override
  ConsumerState<NarrationVoiceTile> createState() => _NarrationVoiceTileState();
}

class _NarrationVoiceTileState extends ConsumerState<NarrationVoiceTile> {
  Future<List<TtsVoice>>? _voicesFuture;
  String? _voicesLocale;

  Future<List<TtsVoice>> _systemVoices(String localeCode) {
    if (_voicesFuture == null || _voicesLocale != localeCode) {
      _voicesLocale = localeCode;
      _voicesFuture = ref
          .read(ttsServiceProvider)
          .getVoices(language: localeCode);
    }
    return _voicesFuture!;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);

    return KaPressable(
      pressedScale: 1,
      pressedOpacity: 0.55,
      onTap: () => Navigator.of(
        context,
      ).push(KaPageRoute(builder: (_) => const VoiceSettingsScreen())),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Row(
            children: [
              Text(
                l10n.narrationVoice,
                style: ka.ui(size: 15.5, weight: FontWeight.w500),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _currentVoiceLabel(
                    ka,
                    l10n,
                    s.narrationVoice,
                    s.localeCode,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                context.icons.chevronRight,
                size: 16,
                color: ka.inkFaint.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _currentVoiceLabel(
    KaTheme ka,
    AppLocalizations l10n,
    String narrationVoice,
    String localeCode,
  ) {
    final style = ka.ui(size: 15).copyWith(color: ka.inkMuted);
    Text label(String s) =>
        Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

    final sel = VoiceSelection.parse(narrationVoice);
    final id = sel.id;
    if (id == null) return label(l10n.voiceAuto);
    switch (sel.tier) {
      case VoiceTier.neural:
        return label(neuralVoiceById(id)?.name ?? id);
      case VoiceTier.advanced:
        return label(advancedVoiceById(id)?.name ?? id);
      case VoiceTier.elevenLabs:
        return label(
          studioVoiceDisplayName(
            ref.read(elevenLabsPrefsProvider).voiceName(id) ?? id,
          ),
        );
      case VoiceTier.system:
        return FutureBuilder<List<TtsVoice>>(
          future: _systemVoices(localeCode),
          builder: (context, snap) {
            var name = _fallbackSystemVoiceName(id);
            for (final v in snap.data ?? const <TtsVoice>[]) {
              if (v.id == id) {
                name = v.name;
                break;
              }
            }
            return label(name);
          },
        );
    }
  }
}

/// The narration-voice manager, organised by tier:
///
///  * Device voices (free): automatic, Personal Voice, installed voices by
///    quality, and how to download better ones;
///  * Neural voices (free): small downloadable Piper voices;
///  * Advanced voices (free): large on-device models (Supertonic, Kokoro);
///  * Studio Voices (Pro): ElevenLabs cloud voices through our proxy.
///
/// Every voice has a play-sample button; picking a Pro voice goes through
/// `ProPaywall.ensure`.
class VoiceSettingsScreen extends ConsumerStatefulWidget {
  const VoiceSettingsScreen({super.key});

  @override
  ConsumerState<VoiceSettingsScreen> createState() =>
      _VoiceSettingsScreenState();
}

class _VoiceSettingsScreenState extends ConsumerState<VoiceSettingsScreen> {
  late final TtsService _tts;
  late final VoiceSamplePlayer _samples;
  StreamSubscription<int?>? _ttsFinish;
  String? _ttsPreviewKey;

  @override
  void initState() {
    super.initState();
    _tts = ref.read(ttsServiceProvider);
    _samples = VoiceSamplePlayer(
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    // Never let a clip and a device-voice preview talk over each other.
    _samples.onWillPlay = () => unawaited(_tts.stop());
    _ttsFinish = _tts.onFinish.listen((_) {
      final key = _ttsPreviewKey;
      if (key != null) _samples.externalEnded(key);
    });
  }

  @override
  void dispose() {
    // Cut any preview short when the screen goes away.
    unawaited(_tts.stop());
    _ttsFinish?.cancel();
    _samples.dispose();
    super.dispose();
  }

  void _select(String narrationVoice) {
    Haptics.tap();
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(narrationVoice: narrationVoice));
  }

  /// Speaks the preview line with a device voice.
  Future<void> _previewSystem(String voiceId) async {
    final l10n = AppLocalizations.of(context)!;
    final locale = ref.read(settingsProvider).localeCode;
    await _tts.stop();
    final key = '${VoicePrefix.system}$voiceId';
    _ttsPreviewKey = key;
    await _samples.markExternal(key);
    if (!mounted) return;
    await _tts.speak(
      text: l10n.voicePreviewText,
      language: locale,
      voiceId: voiceId,
      rate: 0.5,
    );
  }

  /// Auditions a neural voice from its bundled clip — available whether or
  /// not the voice is downloaded, which is the point: hear it before paying
  /// for the download.
  void _toggleNeuralSample(NeuralVoice voice) {
    final key = '${VoicePrefix.neural}${voice.id}';
    if (_samples.isPlaying(key)) {
      unawaited(_samples.stop());
      return;
    }
    Haptics.tap();
    unawaited(_samples.playAsset(key, 'assets/voice_samples/${voice.id}.wav'));
  }

  Future<void> _deleteNeuralVoice(NeuralVoice voice) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showKaDialog(
      context,
      title: l10n.deleteVoiceTitle,
      message: l10n.deleteVoiceMessage,
      confirmLabel: l10n.delete,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    Haptics.tick();
    await ref.read(neuralVoiceStoreProvider).delete(voice.id);
    if (!mounted) return;
    // A deleted voice can't narrate; fall back to the automatic pick.
    if (ref.read(settingsProvider).narrationVoice == 'neural:${voice.id}') {
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(narrationVoice: 'auto'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    final store = ref.watch(neuralVoiceStoreProvider);
    final selected = s.narrationVoice;
    final locale = s.localeCode;

    // App-language voices first; the rest keep their catalog order below.
    final neural = [
      ...kNeuralVoiceCatalog.where(
        (v) => _matchesAppLocale(v.localeCode, locale),
      ),
      ...kNeuralVoiceCatalog.where(
        (v) => !_matchesAppLocale(v.localeCode, locale),
      ),
    ];

    return KaPage(
      title: l10n.narrationVoice,
      children: [
        SystemSection(
          samples: _samples,
          selected: selected,
          localeCode: locale,
          onSelect: _select,
          onPreview: _previewSystem,
        ),
        TierHeader(
          title: l10n.vo4TierNeural,
          description: l10n.vo4TierNeuralDesc,
          pro: false,
        ),
        KaGroup(
          margin: EdgeInsets.zero,
          children: [
            for (final voice in neural)
              _neuralRow(l10n, store, voice, selected),
          ],
        ),
        AdvancedSection(
          samples: _samples,
          selected: selected,
          localeCode: locale,
          onSelect: _select,
        ),
        ElevenLabsSection(
          samples: _samples,
          selected: selected,
          onSelect: _select,
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _neuralRow(
    AppLocalizations l10n,
    NeuralVoiceStore store,
    NeuralVoice voice,
    String selected,
  ) {
    final ka = KaTheme.of(context);
    final status = store.statusOf(voice.id);
    final key = '${VoicePrefix.neural}${voice.id}';

    final VoidCallback? onTap = switch (status) {
      NeuralVoiceStatus.ready => () => _select(key),
      NeuralVoiceStatus.notDownloaded || NeuralVoiceStatus.failed => () {
        Haptics.tap();
        unawaited(store.download(voice.id));
      },
      NeuralVoiceStatus.downloading => null,
    };

    final List<Widget> trailing = switch (status) {
      NeuralVoiceStatus.notDownloaded => [
        KaIconButton(
          tooltip: l10n.uiVoiceDownload,
          icon: context.icons.download,
          size: 34,
          iconSize: 16,
          onPressed: () {
            Haptics.tap();
            unawaited(store.download(voice.id));
          },
        ),
      ],
      // Null progress means indeterminate: either the server sent no
      // Content-Length, or the bytes are down and we're unpacking.
      NeuralVoiceStatus.downloading => [
        SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressRing(
                progress: store.progressOf(voice.id),
                color: ka.accent,
                showPercent: true,
              ),
            ),
          ),
        ),
      ],
      NeuralVoiceStatus.failed => [
        KaIconButton(
          tooltip: l10n.uiVoiceRetry,
          icon: context.icons.retry,
          size: 34,
          iconSize: 16,
          onPressed: () {
            Haptics.tap();
            unawaited(store.download(voice.id));
          },
        ),
      ],
      NeuralVoiceStatus.ready => [
        KaIconButton(
          tooltip: l10n.uiVoiceDelete,
          icon: context.icons.delete,
          filled: false,
          size: 34,
          iconSize: 17,
          color: ka.inkFaint,
          onPressed: () => unawaited(_deleteNeuralVoice(voice)),
        ),
      ],
    };

    return VoiceRow(
      name: voice.name,
      // The real cause, not just "it failed": this download once failed
      // identically every time with nothing to go on but a debugPrint
      // stripped from release builds.
      subtitle: status == NeuralVoiceStatus.failed
          ? modelDownloadErrorText(l10n, store.errorOf(voice.id))
          : l10n.vo4VoiceSize(
              voice.localeCode == 'tr' ? l10n.vo4LangTr : l10n.vo4LangEn,
              voice.sizeMb,
            ),
      subtitleIsError: status == NeuralVoiceStatus.failed,
      dimmed: status != NeuralVoiceStatus.ready,
      selected: selected == key,
      onTap: onTap,
      sampleState: _samples.isPlaying(key)
          ? true
          : _samples.isLoading(key)
          ? false
          : null,
      onSample: () => _toggleNeuralSample(voice),
      trailing: trailing,
    );
  }
}
