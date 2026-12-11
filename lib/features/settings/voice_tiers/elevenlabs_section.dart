import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../pro/pro_badge.dart';
import '../../pro/pro_glyphs.dart';
import '../../../core/haptics.dart';
import '../../../core/pro/pro.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_dialog.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../l10n/app_localizations.dart';
import '../../audio/engines/elevenlabs/elevenlabs_auth.dart';
import '../../audio/engines/elevenlabs/elevenlabs_client.dart';
import '../../audio/engines/elevenlabs/elevenlabs_key_store.dart';
import '../../audio/engines/elevenlabs/elevenlabs_models.dart';
import '../../audio/engines/elevenlabs/elevenlabs_providers.dart';
import '../../audio/engines/voice_tier.dart';
import 'voice_tier_kit.dart';

/// User-facing copy for an ElevenLabs problem.
String elevenLabsErrorText(AppLocalizations l10n, ElevenLabsErrorKind kind) =>
    switch (kind) {
      ElevenLabsErrorKind.noKey => l10n.vo4ErrNoKey,
      ElevenLabsErrorKind.invalidKey => l10n.vo4ErrInvalidKey,
      ElevenLabsErrorKind.missingPermission => l10n.vo4ErrPermission,
      ElevenLabsErrorKind.quotaExceeded => l10n.vo4ErrQuota,
      ElevenLabsErrorKind.rateLimited => l10n.vo4ErrRateLimited,
      ElevenLabsErrorKind.voiceNotFound => l10n.vo4ErrVoiceMissing,
      ElevenLabsErrorKind.offline => l10n.vo4ErrOffline,
      ElevenLabsErrorKind.server ||
      ElevenLabsErrorKind.unknown => l10n.vo4ErrServer,
    };

/// The ElevenLabs tier (Pro): connect a key, see usage, pick a model and a
/// voice from the user's own library, with previews.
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

  Future<bool> _ensurePro() =>
      ProPaywall.ensure(context, ref, ProFeature.elevenLabsVoices);

  Future<void> _connect() async {
    if (!await _ensurePro() || !mounted) return;
    final saved = await showElevenLabsKeySheet(context);
    if (saved == true && mounted) {
      ref.invalidate(elevenLabsVoicesProvider);
      ref.invalidate(elevenLabsSubscriptionProvider);
      ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
    }
  }

  Future<void> _disconnect() async {
    final l10n = AppLocalizations.of(context)!;
    final ok = await showKaDialog(
      context,
      title: l10n.vo4CloudRemoveKeyTitle,
      message: l10n.vo4CloudRemoveKeyMessage,
      confirmLabel: l10n.vo4CloudRemoveKey,
      destructive: true,
    );
    if (!ok || !mounted) return;
    Haptics.tick();
    await ref.read(elevenLabsKeyStoreProvider).clear();
    if (!mounted) return;
    if (VoiceSelection.parse(widget.selected).tier == VoiceTier.elevenLabs) {
      widget.onSelect('auto');
    }
    ref.invalidate(elevenLabsVoicesProvider);
    ref.invalidate(elevenLabsSubscriptionProvider);
  }

  Future<void> _choose(ElevenLabsVoice voice) async {
    if (!await _ensurePro() || !mounted) return;
    await ref
        .read(elevenLabsPrefsProvider)
        .rememberVoiceName(voice.id, voice.name);
    ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
    widget.onSelect('${VoicePrefix.elevenLabs}${voice.id}');
    unawaited(_sample(voice, toggle: false));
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
    await widget.samples.playBytes(key, () async {
      final cached = _previewBytes[voice.id];
      if (cached != null) return cached;
      Uint8List? bytes;
      final url = voice.previewUrl;
      if (url != null) {
        bytes = await client.fetchPreview(url);
      } else {
        // Cloned/custom voices may have no public preview: synthesize the
        // short preview line (a few credits).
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
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final keys = ref.watch(elevenLabsKeyStoreProvider);
    final pro = tierRequiresPro(VoiceTier.elevenLabs);

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TierHeader(
          title: l10n.vo4TierCloud,
          description: l10n.vo4TierCloudDesc,
          pro: pro,
          feature: ProFeature.elevenLabsVoices,
        ),
        const StudioVoicesTeaser(),
        const SizedBox(height: 10),
      ],
    );

    if (!keys.isLoaded) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const KaGroup(
            margin: EdgeInsets.zero,
            children: [
              SizedBox(height: 64, child: Center(child: KaLoader(size: 6))),
            ],
          ),
        ],
      );
    }

    if (!keys.hasKey) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          KaGroup(
            margin: EdgeInsets.zero,
            children: [
              VoiceInfoRow(
                icon: context.icons.globe,
                title: l10n.vo4CloudAddKey,
                body: l10n.vo4CloudAddKeyDesc,
                action: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: KaButton(
                    label: l10n.vo4CloudKeySave,
                    style: KaButtonStyle.ink,
                    onPressed: () => unawaited(_connect()),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    }

    final health = ref.watch(elevenLabsHealthProvider);
    final usage = ref.watch(elevenLabsSubscriptionProvider).value;
    final voicesAsync = ref.watch(elevenLabsVoicesProvider);
    final prefs = ref.watch(elevenLabsPrefsProvider);
    final cache = ref.watch(elevenLabsCacheProvider);
    _cacheSize ??= cache.sizeBytes();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        KaGroup(
          margin: EdgeInsets.zero,
          children: [
            KaListRow(
              title: l10n.vo4CloudKeyRow,
              subtitle: usage == null
                  ? keys.maskedKey
                  : '${keys.maskedKey} · ${_usageText(l10n, usage)}',
              trailing: KaButton(
                label: l10n.vo4CloudRemoveKey,
                style: KaButtonStyle.plain,
                destructive: true,
                onPressed: () => unawaited(_disconnect()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.vo4CloudModel,
                    style: ka.ui(
                      size: 13,
                      weight: FontWeight.w600,
                      color: ka.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _ModelPicker(
                    value: prefs.modelId,
                    onChanged: (m) async {
                      Haptics.tap();
                      await prefs.setModelId(m);
                      ref.read(elevenLabsSpeechEngineProvider).resetCircuit();
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            ),
            ValueListenableBuilder<ElevenLabsException?>(
              valueListenable: health,
              builder: (context, problem, _) => problem == null
                  ? const SizedBox.shrink()
                  : VoiceInfoRow(
                      icon: context.icons.warning,
                      tone: ka.accent,
                      title: l10n.vo4FallbackNote,
                      body: elevenLabsErrorText(l10n, problem.kind),
                    ),
            ),
          ],
        ),
        KaGroup(
          margin: const EdgeInsets.only(top: 12),
          children: voicesAsync.when(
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
            error: (e, _) => [
              VoiceInfoRow(
                icon: context.icons.warning,
                tone: ka.accent,
                title: l10n.vo4TierCloud,
                body: e is ElevenLabsException
                    ? elevenLabsErrorText(l10n, e.kind)
                    : l10n.vo4ErrServer,
                action: KaButton(
                  label: l10n.vo4CloudRetry,
                  style: KaButtonStyle.tonal,
                  onPressed: () => ref.invalidate(elevenLabsVoicesProvider),
                ),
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
          ),
        ),
        FutureBuilder<int>(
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
        ),
      ],
    );
  }

  String _usageText(AppLocalizations l10n, ElevenLabsSubscription s) {
    final f = NumberFormat.decimalPattern(
      Localizations.localeOf(context).toLanguageTag(),
    );
    return l10n.vo4CloudUsage(
      f.format(s.remaining),
      f.format(s.characterLimit),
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

class _ModelPicker extends StatelessWidget {
  const _ModelPicker({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return KaSegmented<String>(
      value: value,
      options: [
        (ElevenLabsModels.multilingualV2, l10n.vo4CloudModelQuality),
        (ElevenLabsModels.flashV25, l10n.vo4CloudModelFast),
      ],
      onChanged: onChanged,
    );
  }
}

/// The "paste your key" sheet. Verifies the key against ElevenLabs before
/// saving it to the keychain; returns true when a key was saved.
Future<bool?> showElevenLabsKeySheet(BuildContext context) =>
    showKaSheet<bool>(context, builder: (_) => const _KeySheet());

class _KeySheet extends ConsumerStatefulWidget {
  const _KeySheet();

  @override
  ConsumerState<_KeySheet> createState() => _KeySheetState();
}

class _KeySheetState extends ConsumerState<_KeySheet> {
  final _controller = TextEditingController();
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || !mounted) return;
    _controller.text = ElevenLabsKeyStore.normalizeKey(text);
    setState(() => _error = null);
  }

  Future<void> _save() async {
    final l10n = AppLocalizations.of(context)!;
    final key = ElevenLabsKeyStore.normalizeKey(_controller.text);
    if (key.isEmpty) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    // Verify with a throwaway in-memory store so a bad key never touches
    // the keychain.
    final probe = ElevenLabsClient(
      auth: _StaticKeyAuth(key),
      httpClient: ref.read(elevenLabsHttpProvider),
    );
    try {
      await probe.verify();
      await ref.read(elevenLabsKeyStoreProvider).save(key);
      Haptics.tick();
      if (mounted) Navigator.of(context).pop(true);
    } on ElevenLabsException catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = elevenLabsErrorText(l10n, e.kind);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final insets = MediaQuery.viewInsetsOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: insets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KaSheetHeader(
              title: l10n.vo4CloudKeyTitle,
              onClose: () => Navigator.of(context).pop(),
              closeTooltip: l10n.cancel,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _controller,
                    autofocus: true,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    enabled: !_checking,
                    style: ka.ui(size: 16),
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    onSubmitted: (_) => unawaited(_save()),
                    decoration: InputDecoration(
                      hintText: l10n.vo4CloudKeyHint,
                      hintStyle: ka.ui(size: 16, color: ka.inkFaint),
                      filled: true,
                      fillColor: ka.fill,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: ka.accent.withValues(alpha: 0.7),
                          width: 1.4,
                        ),
                      ),
                      suffixIcon: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: KaButton(
                          label: l10n.vo4CloudKeyPaste,
                          style: KaButtonStyle.plain,
                          onPressed: _checking
                              ? null
                              : () => unawaited(_paste()),
                        ),
                      ),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: ka
                          .ui(size: 13, color: ka.accent)
                          .copyWith(height: 1.35),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    l10n.vo4CloudKeyHelp,
                    style: ka
                        .ui(size: 12.5, color: ka.inkMuted)
                        .copyWith(height: 1.45),
                  ),
                  const SizedBox(height: 18),
                  KaButton(
                    label: _checking
                        ? l10n.vo4CloudKeyChecking
                        : l10n.vo4CloudKeySave,
                    expand: true,
                    large: true,
                    onPressed: _checking ? null : () => unawaited(_save()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StaticKeyAuth extends ByoKeyAuth {
  _StaticKeyAuth(String key)
    : super(
        ElevenLabsKeyStore(
          MemorySecretStore()..values[ElevenLabsKeyStore.storageKey] = key,
        ),
      );
}

/// Our own Studio Voices (no key needed) are on the way: a small
/// "coming soon" card above the bring-your-own-key setup.
class StudioVoicesTeaser extends StatelessWidget {
  const StudioVoicesTeaser({super.key});

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return KaGroup(
      key: const ValueKey('studio-voices-soon'),
      margin: EdgeInsets.zero,
      children: [
        VoiceInfoRow(
          icon: KaGlyphs.sparkleFill,
          tone: ka.accent,
          title: l10n.vo4StudioSoonTitle,
          body: l10n.vo4StudioSoonBody,
          action: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: ka.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  l10n.vo4StudioSoonBadge,
                  style: ka.ui(
                    size: 12,
                    weight: FontWeight.w700,
                    color: ka.accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const ProBadge(),
            ],
          ),
        ),
      ],
    );
  }
}
