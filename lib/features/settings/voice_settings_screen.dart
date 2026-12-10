import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/widgets/ka_back_button.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/neural_voices.dart';
import '../reader/tts_service.dart';

/// True when a voice's locale (e.g. 'en-US') belongs to the app's language
/// code (e.g. 'en').
bool _matchesAppLocale(String voiceLocale, String appLocale) =>
    voiceLocale.toLowerCase().split(RegExp('[-_]')).first ==
    appLocale.toLowerCase();

NeuralVoice? _neuralVoiceById(String id) {
  for (final v in kNeuralVoiceCatalog) {
    if (v.id == id) return v;
  }
  return null;
}

/// Plays the bundled neural-voice sample clips (see `assets/voice_samples/`).
///
/// A neural voice can't be auditioned by synthesizing — that needs the very
/// model the user hasn't downloaded yet — so each catalog voice ships a short
/// clip rendered from its own model. One clip plays at a time.
///
/// Every [play]/[stop]/[dispose] bumps a generation counter, and [play]
/// re-checks it after each await: two quick taps used to let both loads
/// finish and both clips play (the first one's source leaking), and a load
/// finishing after the screen closed would start audio nobody could stop.
class _SamplePlayer {
  AudioSource? _source;
  Timer? _endTimer;
  String? _playingId;
  int _generation = 0;
  bool _disposed = false;

  /// The voice whose sample is playing, or null.
  String? get playingId => _playingId;

  /// Starts [voiceId]'s clip, replacing anything already playing. [onChanged]
  /// fires when playback starts and again when it ends, so the caller can
  /// repaint the play/stop button.
  Future<void> play(String voiceId, VoidCallback onChanged) async {
    await stop();
    if (_disposed) return;
    final generation = _generation;
    // Superseded by a newer play/stop, or the screen went away.
    bool stale() => _disposed || generation != _generation;
    try {
      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) await soloud.init();
      if (stale()) return;
      final source = await soloud.loadAsset(
        'assets/voice_samples/$voiceId.wav',
      );
      if (stale()) {
        // Loaded for a request nobody wants any more: free it, don't play.
        if (soloud.isInitialized) await soloud.disposeSource(source);
        return;
      }
      _source = source;
      _playingId = voiceId;
      soloud.play(source);
      onChanged();
      _endTimer = Timer(soloud.getLength(source), () {
        if (stale()) return;
        _playingId = null;
        unawaited(_release());
        onChanged();
      });
    } catch (_) {
      // A missing or unreadable clip must not take the screen down; the row
      // simply falls back to its idle state.
      if (stale()) return;
      _playingId = null;
      await _release();
      if (!stale()) onChanged();
    }
  }

  Future<void> stop() async {
    _generation++;
    _endTimer?.cancel();
    _endTimer = null;
    _playingId = null;
    await _release();
  }

  Future<void> _release() async {
    final source = _source;
    _source = null;
    if (source != null && SoLoud.instance.isInitialized) {
      await SoLoud.instance.disposeSource(source);
    }
  }

  void dispose() {
    _disposed = true;
    _generation++;
    _endTimer?.cancel();
    _playingId = null;
    unawaited(_release());
  }
}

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
      _voicesFuture =
          ref.read(ttsServiceProvider).getVoices(language: localeCode);
    }
    return _voicesFuture!;
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius:
            const BorderRadius.vertical(top: Radius.circular(14)),
        onTap: () {
          Haptics.tap();
          Navigator.of(context).push(
            KaPageRoute(builder: (_) => const VoiceSettingsScreen()),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.narrationVoice,
                      style: ka.ui(size: 14, weight: FontWeight.w500),
                    ),
                    const SizedBox(height: 2),
                    _currentVoiceLabel(ka, l10n, s.narrationVoice, s.localeCode),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(context.icons.chevronRight, size: 20, color: ka.inkFaint),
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
    final style = ka.ui(size: 11.5).copyWith(color: ka.inkMuted);

    if (narrationVoice.startsWith('neural:')) {
      final id = narrationVoice.substring('neural:'.length);
      return Text(
        _neuralVoiceById(id)?.name ?? id,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }
    if (narrationVoice.startsWith('system:')) {
      final id = narrationVoice.substring('system:'.length);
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
          return Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
        },
      );
    }
    return Text(l10n.voiceAuto, style: style);
  }
}

/// The narration-voice manager: pick the automatic voice, download and pick
/// an on-device neural voice, or pick (and preview) an installed system
/// voice.
class VoiceSettingsScreen extends ConsumerStatefulWidget {
  const VoiceSettingsScreen({super.key});

  @override
  ConsumerState<VoiceSettingsScreen> createState() =>
      _VoiceSettingsScreenState();
}

class _VoiceSettingsScreenState extends ConsumerState<VoiceSettingsScreen> {
  late final TtsService _tts;
  final _samples = _SamplePlayer();
  Future<List<TtsVoice>>? _voicesFuture;
  String? _voicesLocale;

  @override
  void initState() {
    super.initState();
    _tts = ref.read(ttsServiceProvider);
  }

  @override
  void dispose() {
    // Cut any preview short when the screen goes away.
    unawaited(_tts.stop());
    _samples.dispose();
    super.dispose();
  }

  /// Auditions a neural voice from its bundled clip — available whether or
  /// not the voice is downloaded, which is the point: hear it before paying
  /// for the download.
  void _toggleSample(NeuralVoice voice) {
    Haptics.tap();
    unawaited(_tts.stop()); // never talk over a device-voice preview
    if (_samples.playingId == voice.id) {
      unawaited(_samples.stop().then((_) {
        if (mounted) setState(() {});
      }));
      return;
    }
    unawaited(_samples.play(voice.id, () {
      if (mounted) setState(() {});
    }));
  }

  Future<List<TtsVoice>> _systemVoices(String localeCode) {
    if (_voicesFuture == null || _voicesLocale != localeCode) {
      _voicesLocale = localeCode;
      _voicesFuture = _tts.getVoices(language: localeCode);
    }
    return _voicesFuture!;
  }

  void _select(String narrationVoice) {
    Haptics.tap();
    ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(narrationVoice: narrationVoice));
  }

  void _selectSystemVoice(TtsVoice voice, String localeCode, String preview) {
    _select('system:${voice.id}');
    unawaited(_preview(voice.id, localeCode, preview));
  }

  Future<void> _preview(String voiceId, String localeCode, String text) async {
    await _tts.stop();
    await _samples.stop(); // never talk over a neural sample
    if (!mounted) return;
    setState(() {});
    await _tts.speak(
      text: text,
      language: localeCode,
      voiceId: voiceId,
      rate: 0.5,
    );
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
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final s = ref.watch(settingsProvider);
    final store = ref.watch(neuralVoiceStoreProvider);
    final selected = s.narrationVoice;
    final locale = s.localeCode;

    // App-language voices first; the rest keep their catalog order below.
    final neural = [
      ...kNeuralVoiceCatalog
          .where((v) => _matchesAppLocale(v.localeCode, locale)),
      ...kNeuralVoiceCatalog
          .where((v) => !_matchesAppLocale(v.localeCode, locale)),
    ];

    return Scaffold(
      appBar: AppBar(
        leading: const KaBackButton(),
        title: Text(l10n.narrationVoice),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 48),
        children: [
          const SizedBox(height: 4),
          _card(ka, [_autoRow(ka, l10n, selected)]),
          _sectionHeader(ka, l10n.neuralVoicesHeader),
          _card(ka, [
            for (final voice in neural)
              _neuralRow(ka, l10n, store, voice, selected),
          ]),
          _sectionHeader(ka, l10n.deviceVoicesHeader),
          _deviceVoicesCard(ka, l10n, selected, locale),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              l10n.moreVoicesHint,
              style: ka
                  .ui(size: 12)
                  .copyWith(color: ka.inkMuted, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(KaTheme ka, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 4, 8),
      child: Text(
        text, // pre-uppercased in the ARBs
        style: ka
            .ui(size: 11, weight: FontWeight.w600)
            .copyWith(color: ka.inkFaint, letterSpacing: 2.4),
      ),
    );
  }

  /// Bordered card, rows separated by hairlines; the clip + inner Material
  /// keep tap highlights rounded at the corners.
  Widget _card(KaTheme ka, List<Widget> rows) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ka.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: ka.surface,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Divider(height: 1, color: ka.hairline),
                ),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _autoRow(KaTheme ka, AppLocalizations l10n, String selected) {
    final isSelected = selected == 'auto';
    return InkWell(
      onTap: () => _select('auto'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.voiceAuto,
                    style: ka.ui(size: 14, weight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.voiceAutoDesc,
                    style: ka.ui(size: 11.5).copyWith(color: ka.inkMuted),
                  ),
                ],
              ),
            ),
            if (isSelected) ...[
              const SizedBox(width: 8),
              Icon(context.icons.check, size: 20, color: ka.accent),
            ],
          ],
        ),
      ),
    );
  }

  Widget _neuralRow(
    KaTheme ka,
    AppLocalizations l10n,
    NeuralVoiceStore store,
    NeuralVoice voice,
    String selected,
  ) {
    final status = store.statusOf(voice.id);
    final isSelected = selected == 'neural:${voice.id}';

    final VoidCallback? onTap = switch (status) {
      NeuralVoiceStatus.ready => () => _select('neural:${voice.id}'),
      NeuralVoiceStatus.notDownloaded ||
      NeuralVoiceStatus.failed =>
        () {
          Haptics.tap();
          unawaited(store.download(voice.id));
        },
      NeuralVoiceStatus.downloading => null,
    };

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      text: voice.name,
                      style: ka.ui(size: 14, weight: FontWeight.w500),
                      children: [
                        TextSpan(
                          text: ' · ${voice.sizeMb} MB',
                          style: ka.mono(size: 11.5),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (status == NeuralVoiceStatus.failed) ...[
                    const SizedBox(height: 2),
                    Text(
                      // The real cause, not just "it failed" — this download
                      // once failed identically every time with nothing to
                      // go on but a debugPrint stripped from release builds.
                      store.errorOf(voice.id) ?? l10n.voiceDownloadFailed,
                      style: ka.ui(size: 11.5).copyWith(color: ka.accent),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: Icon(
                _samples.playingId == voice.id
                    ? context.icons.stop
                    : context.icons.play,
                size: 20,
                color: _samples.playingId == voice.id ? ka.accent : ka.inkMuted,
              ),
              tooltip: _samples.playingId == voice.id
                  ? l10n.uiVoiceStopSample
                  : l10n.voicePlaySample,
              onPressed: () => _toggleSample(voice),
            ),
            ..._neuralTrailing(ka, store, voice, status, isSelected),
          ],
        ),
      ),
    );
  }

  List<Widget> _neuralTrailing(
    KaTheme ka,
    NeuralVoiceStore store,
    NeuralVoice voice,
    NeuralVoiceStatus status,
    bool isSelected,
  ) {
    switch (status) {
      case NeuralVoiceStatus.notDownloaded:
        return [
          IconButton(
            tooltip: AppLocalizations.of(context)!.uiVoiceDownload,
            icon: Icon(context.icons.download, size: 20, color: ka.inkMuted),
            onPressed: () {
              Haptics.tap();
              unawaited(store.download(voice.id));
            },
          ),
        ];
      case NeuralVoiceStatus.downloading:
        // Null progress means indeterminate — either the server sent no
        // Content-Length, or the bytes are down and we're unpacking.
        final progress = store.progressOf(voice.id);
        return [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              value: progress,
              strokeWidth: 2,
              color: ka.accent,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            progress == null ? '···' : '${(progress * 100).round()}%',
            style: ka.mono(size: 11.5),
          ),
          const SizedBox(width: 4),
        ];
      case NeuralVoiceStatus.failed:
        return [
          IconButton(
            tooltip: AppLocalizations.of(context)!.uiVoiceRetry,
            icon: Icon(context.icons.retry, size: 20, color: ka.inkMuted),
            onPressed: () {
              Haptics.tap();
              unawaited(store.download(voice.id));
            },
          ),
        ];
      case NeuralVoiceStatus.ready:
        return [
          if (isSelected)
            Icon(context.icons.check, size: 20, color: ka.accent),
          IconButton(
            tooltip: AppLocalizations.of(context)!.uiVoiceDelete,
            icon: Icon(context.icons.delete, size: 19, color: ka.inkFaint),
            onPressed: () => unawaited(_deleteNeuralVoice(voice)),
          ),
        ];
    }
  }

  Widget _deviceVoicesCard(
    KaTheme ka,
    AppLocalizations l10n,
    String selected,
    String locale,
  ) {
    return FutureBuilder<List<TtsVoice>>(
      future: _systemVoices(locale),
      builder: (context, snap) {
        if (!snap.hasData) {
          return _card(ka, [
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ]);
        }
        const rank = {'premium': 0, 'enhanced': 1, 'default': 2};
        final voices = [...snap.data!]..sort((a, b) {
            final byQuality =
                (rank[a.quality] ?? 3).compareTo(rank[b.quality] ?? 3);
            if (byQuality != 0) return byQuality;
            return a.name.compareTo(b.name);
          });
        if (voices.isEmpty) return const SizedBox.shrink();
        return _card(ka, [
          for (final voice in voices) _deviceRow(ka, l10n, voice, selected, locale),
        ]);
      },
    );
  }

  Widget _deviceRow(
    KaTheme ka,
    AppLocalizations l10n,
    TtsVoice voice,
    String selected,
    String locale,
  ) {
    final isSelected = selected == 'system:${voice.id}';
    final qualityLabel = switch (voice.quality) {
      'premium' => l10n.qualityPremium,
      'enhanced' => l10n.qualityEnhanced,
      _ => null,
    };

    return InkWell(
      onTap: () => _selectSystemVoice(voice, locale, l10n.voicePreviewText),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                voice.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ka.ui(size: 14, weight: FontWeight.w500),
              ),
            ),
            if (qualityLabel != null) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: ka.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  qualityLabel, // pre-uppercased in the ARBs
                  style: ka
                      .ui(size: 9, weight: FontWeight.w700)
                      .copyWith(color: ka.accent, letterSpacing: 1.2),
                ),
              ),
            ],
            if (isSelected) ...[
              const SizedBox(width: 8),
              Icon(context.icons.check, size: 20, color: ka.accent),
            ],
          ],
        ),
      ),
    );
  }
}
