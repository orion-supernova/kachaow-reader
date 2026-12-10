import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../../core/haptics.dart';
import '../../core/nav/ka_route.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/ka_theme.dart';
import '../../core/ui/ka_ui.dart';
import '../../core/widgets/ka_dialog.dart';
import '../../core/widgets/ka_loader.dart';
import '../../core/widgets/ka_page.dart';
import '../../core/widgets/ka_shell_glyphs.dart';
import '../../l10n/app_localizations.dart';
import '../../providers.dart';
import '../reader/neural_voices.dart';
import '../reader/tts_service.dart';
import '../stats/stats_painters.dart';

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
      unawaited(
        _samples.stop().then((_) {
          if (mounted) setState(() {});
        }),
      );
      return;
    }
    unawaited(
      _samples.play(voice.id, () {
        if (mounted) setState(() {});
      }),
    );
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
        KaGroup(children: [_autoRow(ka, l10n, selected)]),
        KaGroup(
          header: l10n.neuralVoicesHeader,
          children: [
            for (final voice in neural)
              _neuralRow(ka, l10n, store, voice, selected),
          ],
        ),
        _deviceVoicesGroup(ka, l10n, selected, locale),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Text(
            l10n.moreVoicesHint,
            style: ka.ui(size: 12.5, color: ka.inkMuted).copyWith(height: 1.45),
          ),
        ),
      ],
    );
  }

  /// A trailing check for the selected voice.
  Widget _check(KaTheme ka) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(color: ka.accent, shape: BoxShape.circle),
    child: Icon(context.glyphs.check, size: 13, color: Colors.white),
  );

  /// A tappable row of the voice lists.
  Widget _row({required VoidCallback? onTap, required Widget child}) {
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: child,
      ),
    );
    if (onTap == null) return row;
    return KaPressable(
      pressedScale: 1,
      pressedOpacity: 0.55,
      onTap: onTap,
      child: row,
    );
  }

  Widget _autoRow(KaTheme ka, AppLocalizations l10n, String selected) {
    final isSelected = selected == 'auto';
    return _row(
      onTap: () => _select('auto'),
      child: Row(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.voiceAuto,
                    style: ka.ui(size: 15.5, weight: FontWeight.w500),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    l10n.voiceAutoDesc,
                    style: ka
                        .ui(size: 12.5, color: ka.inkMuted)
                        .copyWith(height: 1.3),
                  ),
                ],
              ),
            ),
          ),
          if (isSelected) ...[
            const SizedBox(width: 8),
            _check(ka),
            const SizedBox(width: 8),
          ],
        ],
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
    final playing = _samples.playingId == voice.id;

    final VoidCallback? onTap = switch (status) {
      NeuralVoiceStatus.ready => () => _select('neural:${voice.id}'),
      NeuralVoiceStatus.notDownloaded || NeuralVoiceStatus.failed => () {
        Haptics.tap();
        unawaited(store.download(voice.id));
      },
      NeuralVoiceStatus.downloading => null,
    };

    return _row(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  voice.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ka.ui(size: 15.5, weight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  // The real cause, not just "it failed": this download once
                  // failed identically every time with nothing to go on but
                  // a debugPrint stripped from release builds.
                  status == NeuralVoiceStatus.failed
                      ? store.errorOf(voice.id) ?? l10n.voiceDownloadFailed
                      : '${voice.sizeMb} MB',
                  style: ka
                      .ui(
                        size: 12.5,
                        color: status == NeuralVoiceStatus.failed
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
          const SizedBox(width: 6),
          KaIconButton(
            icon: playing ? context.icons.stop : context.icons.play,
            size: 34,
            iconSize: 16,
            selected: playing,
            tooltip: playing ? l10n.uiVoiceStopSample : l10n.voicePlaySample,
            onPressed: () => _toggleSample(voice),
          ),
          ..._neuralTrailing(ka, store, voice, status, isSelected),
        ],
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
    final l10n = AppLocalizations.of(context)!;
    switch (status) {
      case NeuralVoiceStatus.notDownloaded:
        return [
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
        ];
      case NeuralVoiceStatus.downloading:
        // Null progress means indeterminate: either the server sent no
        // Content-Length, or the bytes are down and we're unpacking.
        final progress = store.progressOf(voice.id);
        return [
          SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: progress == null
                  ? const KaLoader(size: 4)
                  : SizedBox(
                      width: 26,
                      height: 26,
                      child: CustomPaint(
                        painter: GoalRingPainter(
                          progress: progress,
                          track: ka.fill,
                          accent: ka.accent,
                          strokeWidth: 3,
                        ),
                        child: Center(
                          child: Text(
                            '${(progress * 100).round()}',
                            style: ka
                                .ui(
                                  size: 8.5,
                                  weight: FontWeight.w700,
                                  color: ka.inkMuted,
                                )
                                .copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ];
      case NeuralVoiceStatus.failed:
        return [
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
        ];
      case NeuralVoiceStatus.ready:
        return [
          KaIconButton(
            tooltip: l10n.uiVoiceDelete,
            icon: context.icons.delete,
            filled: false,
            size: 34,
            iconSize: 17,
            color: ka.inkFaint,
            onPressed: () => unawaited(_deleteNeuralVoice(voice)),
          ),
          if (isSelected) ...[_check(ka), const SizedBox(width: 8)],
        ];
    }
  }

  Widget _deviceVoicesGroup(
    KaTheme ka,
    AppLocalizations l10n,
    String selected,
    String locale,
  ) {
    return FutureBuilder<List<TtsVoice>>(
      future: _systemVoices(locale),
      builder: (context, snap) {
        if (!snap.hasData) {
          return KaGroup(
            header: l10n.deviceVoicesHeader,
            children: const [
              SizedBox(height: 64, child: Center(child: KaLoader(size: 6))),
            ],
          );
        }
        const rank = {'premium': 0, 'enhanced': 1, 'default': 2};
        final voices = [...snap.data!]
          ..sort((a, b) {
            final byQuality = (rank[a.quality] ?? 3).compareTo(
              rank[b.quality] ?? 3,
            );
            if (byQuality != 0) return byQuality;
            return a.name.compareTo(b.name);
          });
        if (voices.isEmpty) return const SizedBox.shrink();
        return KaGroup(
          header: l10n.deviceVoicesHeader,
          children: [
            for (final voice in voices)
              _deviceRow(ka, l10n, voice, selected, locale),
          ],
        );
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

    return _row(
      onTap: () => _selectSystemVoice(voice, locale, l10n.voicePreviewText),
      child: Row(
        children: [
          Expanded(
            child: Text(
              voice.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ka.ui(size: 15.5, weight: FontWeight.w500),
            ),
          ),
          if (qualityLabel != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: ka.fill,
                borderRadius: BorderRadius.circular(KaTheme.radiusPill),
              ),
              child: Text(
                qualityLabel, // pre-uppercased in the ARBs
                style: ka
                    .ui(size: 9.5, weight: FontWeight.w700, color: ka.inkMuted)
                    .copyWith(letterSpacing: 0.8),
              ),
            ),
          ],
          if (isSelected) ...[const SizedBox(width: 10), _check(ka)],
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}
