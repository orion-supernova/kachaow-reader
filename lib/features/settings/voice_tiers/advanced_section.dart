import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_dialog.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/device_check/voice_speed_check.dart';
import '../../audio/device_check/voice_speed_check_row.dart';
import '../../audio/engines/advanced_voices.dart';
import '../../audio/engines/sherpa_tts_isolate.dart';
import '../../audio/engines/voice_tier.dart';
import '../../audio/model_downloads/model_download_error_text.dart';
import 'voice_tier_kit.dart';

/// The Advanced tier (free): large on-device models, one card per model
/// with its download state, then the voices inside it.
class AdvancedSection extends ConsumerStatefulWidget {
  const AdvancedSection({
    super.key,
    required this.samples,
    required this.selected,
    required this.localeCode,
    required this.onSelect,
  });

  final VoiceSamplePlayer samples;
  final String selected;
  final String localeCode;
  final ValueChanged<String> onSelect;

  @override
  ConsumerState<AdvancedSection> createState() => _AdvancedSectionState();
}

class _AdvancedSectionState extends ConsumerState<AdvancedSection> {
  /// A voice tapped before its model was downloaded: selected as soon as
  /// the model is ready.
  String? _pendingVoice;
  AdvancedVoiceStore? _store;

  @override
  void initState() {
    super.initState();
    _store = ref.read(advancedVoiceStoreProvider);
    for (final model in kAdvancedModels) {
      _lastStatus[model.id] = _store!.statusOf(model.id);
    }
    _store!.addListener(_onStoreChanged);
  }

  @override
  void dispose() {
    _store?.removeListener(_onStoreChanged);
    super.dispose();
  }

  /// Last seen status per model, to notice a download finishing.
  final Map<String, AdvancedModelStatus> _lastStatus = {};

  void _onStoreChanged() {
    if (!mounted) return;
    _checkFreshDownloads();
    final pending = _pendingVoice;
    if (pending == null) return;
    final voice = advancedVoiceById(pending);
    if (voice == null) return;
    final status = _store!.statusOf(voice.modelId);
    if (status == AdvancedModelStatus.ready) {
      _pendingVoice = null;
      widget.onSelect('${VoicePrefix.advanced}$pending');
    } else if (status == AdvancedModelStatus.failed ||
        status == AdvancedModelStatus.notDownloaded) {
      _pendingVoice = null;
    }
  }

  /// A model that just finished downloading gets timed right away, so the
  /// reader learns how well it runs here before picking it for a book.
  void _checkFreshDownloads() {
    for (final model in kAdvancedModels) {
      final now = _store!.statusOf(model.id);
      final before = _lastStatus[model.id];
      _lastStatus[model.id] = now;
      if (now == AdvancedModelStatus.ready &&
          before != null &&
          before != AdvancedModelStatus.ready) {
        final pending = advancedVoiceById(_pendingVoice ?? '');
        final sel = VoiceSelection.parse(widget.selected);
        startVoiceSpeedCheck(
          ref,
          model,
          localeCode: widget.localeCode,
          voiceId: pending?.modelId == model.id
              ? pending!.id
              : sel.tier == VoiceTier.advanced
              ? sel.id
              : null,
        );
      }
    }
  }

  Future<void> _download(AdvancedModel model) async {
    Haptics.tap();
    unawaited(ref.read(advancedVoiceStoreProvider).download(model.id));
  }

  Future<void> _choose(AdvancedVoice voice) async {
    final store = ref.read(advancedVoiceStoreProvider);
    final status = store.statusOf(voice.modelId);
    if (status == AdvancedModelStatus.ready) {
      widget.onSelect('${VoicePrefix.advanced}${voice.id}');
      return;
    }
    // Not on disk yet: fetch it and select once it lands.
    Haptics.tap();
    _pendingVoice = voice.id;
    if (status != AdvancedModelStatus.downloading &&
        status != AdvancedModelStatus.extracting) {
      unawaited(store.download(voice.modelId));
    }
  }

  Future<void> _delete(AdvancedModel model) async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showKaDialog(
      context,
      title: l10n.vo4DeleteModelTitle,
      message: l10n.vo4DeleteModelMessage,
      confirmLabel: l10n.delete,
      destructive: true,
    );
    if (!ok || !mounted) return;
    Haptics.tick();
    await ref.read(advancedVoiceStoreProvider).delete(model.id);
    final sel = VoiceSelection.parse(widget.selected);
    if (sel.tier == VoiceTier.advanced &&
        advancedVoiceById(sel.id ?? '')?.modelId == model.id) {
      widget.onSelect('auto');
    }
  }

  void _sample(AdvancedVoice voice) {
    final key = '${VoicePrefix.advanced}${voice.id}';
    if (widget.samples.isPlaying(key)) {
      unawaited(widget.samples.stop());
      return;
    }
    Haptics.tap();
    unawaited(
      widget.samples.playAsset(key, voice.sampleAsset(widget.localeCode)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final store = ref.watch(advancedVoiceStoreProvider);
    final checks = ref.watch(voiceSpeedCheckProvider);
    final sel = VoiceSelection.parse(widget.selected);
    final selectedAdvanced = sel.tier == VoiceTier.advanced ? sel.id : null;
    // Models that speak the app language first.
    final models = [
      ...kAdvancedModels.where((m) => m.speaks(widget.localeCode)),
      ...kAdvancedModels.where((m) => !m.speaks(widget.localeCode)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TierHeader(
          title: l10n.vo4TierAdvanced,
          description: l10n.vo4TierAdvancedDesc,
          pro: tierRequiresPro(VoiceTier.advanced),
        ),
        for (final (i, model) in models.indexed)
          KaGroup(
            margin: EdgeInsets.only(top: i == 0 ? 0 : 12),
            children: [
              _modelRow(context, l10n, store, model),
              if (voiceSpeedRowVisible(store, checks, model))
                VoiceSpeedCheckRow(
                  model: model,
                  localeCode: widget.localeCode,
                  selectedVoiceId: selectedAdvanced,
                ),
              for (final v in kAdvancedVoices.where(
                (v) => v.modelId == model.id,
              ))
                _voiceRow(l10n, store, v),
            ],
          ),
      ],
    );
  }

  Widget _modelRow(
    BuildContext context,
    AppLocalizations l10n,
    AdvancedVoiceStore store,
    AdvancedModel model,
  ) {
    final ka = KaTheme.of(context);
    final status = store.statusOf(model.id);
    final langs = model.family == SherpaFamily.supertonic
        ? l10n.vo4LangEnTr
        : l10n.vo4LangEn;
    final doneMb = (store.receivedBytesOf(model.id) / (1024 * 1024)).floor();
    final percent = (store.progressOf(model.id) * 100).floor();
    final subtitle = switch (status) {
      AdvancedModelStatus.downloading => l10n.vo4Downloading(
        doneMb,
        model.sizeMb,
      ),
      AdvancedModelStatus.paused => l10n.vo4Paused('$percent'),
      AdvancedModelStatus.extracting => l10n.vo4Unpacking,
      AdvancedModelStatus.failed => modelDownloadErrorText(
        l10n,
        store.errorOf(model.id),
      ),
      _ => l10n.vo4ModelLanguages(langs, model.sizeMb),
    };

    final Widget action = switch (status) {
      AdvancedModelStatus.notDownloaded => KaButton(
        label: l10n.vo4DownloadModel,
        icon: context.icons.download,
        style: KaButtonStyle.tonal,
        onPressed: () => unawaited(_download(model)),
      ),
      AdvancedModelStatus.paused || AdvancedModelStatus.failed => KaButton(
        label: store.receivedBytesOf(model.id) > 0
            ? l10n.vo4ResumeDownload
            : l10n.uiVoiceRetry,
        icon: context.icons.retry,
        style: KaButtonStyle.tonal,
        onPressed: () => unawaited(_download(model)),
      ),
      AdvancedModelStatus.downloading => KaPressable(
        onTap: () {
          Haptics.tap();
          store.pause(model.id);
        },
        tooltip: l10n.vo4PauseDownload,
        semanticLabel: l10n.vo4PauseDownload,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: SizedBox(
              width: 28,
              height: 28,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned.fill(
                    child: CircularProgressRing(
                      progress: store.progressOf(model.id),
                      color: ka.accent,
                    ),
                  ),
                  Icon(context.icons.pause, size: 12, color: ka.accent),
                ],
              ),
            ),
          ),
        ),
      ),
      AdvancedModelStatus.extracting => const SizedBox(
        width: 44,
        height: 44,
        child: Center(child: KaLoader(size: 4)),
      ),
      AdvancedModelStatus.ready => KaIconButton(
        tooltip: l10n.uiVoiceDelete,
        icon: context.icons.delete,
        filled: false,
        size: 34,
        iconSize: 17,
        color: ka.inkFaint,
        onPressed: () => unawaited(_delete(model)),
      ),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  model.name,
                  style: ka.ui(size: 16, weight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: ka
                      .ui(
                        size: 12.5,
                        color: status == AdvancedModelStatus.failed
                            ? ka.accent
                            : ka.inkMuted,
                      )
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          action,
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _voiceRow(
    AppLocalizations l10n,
    AdvancedVoiceStore store,
    AdvancedVoice v,
  ) {
    final key = '${VoicePrefix.advanced}${v.id}';
    final ready = store.statusOf(v.modelId) == AdvancedModelStatus.ready;
    final parts = [
      v.female ? l10n.vo4Female : l10n.vo4Male,
      if (v.accent == 'us') l10n.vo4AccentUs,
      if (v.accent == 'gb') l10n.vo4AccentGb,
    ];
    return VoiceRow(
      name: v.name,
      subtitle: parts.join(' · '),
      selected: widget.selected == key,
      dimmed: !ready,
      onTap: () => unawaited(_choose(v)),
      sampleState: widget.samples.isPlaying(key)
          ? true
          : widget.samples.isLoading(key)
          ? false
          : null,
      onSample: () => _sample(v),
    );
  }
}
