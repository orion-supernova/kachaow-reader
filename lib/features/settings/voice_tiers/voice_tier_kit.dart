import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../core/widgets/ka_loader.dart';
import '../../../core/widgets/ka_shell_glyphs.dart';
import '../../../l10n/app_localizations.dart';
import '../../../core/pro/pro.dart';
import '../../pro/pro_badge.dart';
import '../../stats/stats_painters.dart';

/// Plays one voice sample at a time: a bundled clip, downloaded bytes (an
/// ElevenLabs preview), or an external player (the device TTS) reported
/// through [markExternal]. Each sample is keyed by the voice's selection
/// string so every row can show its own play/stop state.
///
/// Every play/stop/dispose bumps a generation counter and [play] re-checks
/// it after each await: two quick taps must not leave two clips playing,
/// and a load finishing after the screen closed must not start audio.
class VoiceSamplePlayer {
  VoiceSamplePlayer({required this.onChanged});

  /// Repaint hook: playback started or ended.
  final VoidCallback onChanged;

  AudioSource? _source;
  Timer? _endTimer;
  String? _playingKey;
  String? _loadingKey;
  int _generation = 0;
  bool _disposed = false;

  /// Called before any sample starts (stop the device-voice preview).
  VoidCallback? onWillPlay;

  String? get playingKey => _playingKey;
  String? get loadingKey => _loadingKey;

  bool isPlaying(String key) => _playingKey == key;
  bool isLoading(String key) => _loadingKey == key;

  Future<void> playAsset(String key, String asset) =>
      _play(key, (s) => s.loadAsset(asset));

  /// [load] fetches the bytes (may hit the network); MP3/WAV both work.
  Future<void> playBytes(String key, Future<Uint8List?> Function() load) =>
      _play(key, (s) async {
        final bytes = await load();
        if (bytes == null || bytes.isEmpty) {
          throw StateError('no sample');
        }
        return s.loadMem('voice_sample_$key', bytes);
      });

  /// A sample played by someone else (the device TTS): shows [key] as
  /// playing until [stop] or [externalEnded].
  Future<void> markExternal(String key) async {
    await stop();
    _playingKey = key;
    onChanged();
  }

  void externalEnded(String key) {
    if (_playingKey != key || _source != null) return;
    _playingKey = null;
    onChanged();
  }

  Future<void> _play(
    String key,
    Future<AudioSource> Function(SoLoud soloud) load,
  ) async {
    await stop();
    if (_disposed) return;
    onWillPlay?.call();
    final generation = _generation;
    bool stale() => _disposed || generation != _generation;
    _loadingKey = key;
    onChanged();
    try {
      final soloud = SoLoud.instance;
      if (!soloud.isInitialized) await soloud.init();
      if (stale()) return;
      final source = await load(soloud);
      if (stale()) {
        if (soloud.isInitialized) await soloud.disposeSource(source);
        return;
      }
      _source = source;
      _loadingKey = null;
      _playingKey = key;
      soloud.play(source);
      onChanged();
      _endTimer = Timer(soloud.getLength(source), () {
        if (stale()) return;
        _playingKey = null;
        unawaited(_release());
        onChanged();
      });
    } catch (_) {
      // A missing clip or a failed fetch must not take the screen down;
      // the row falls back to its idle state.
      if (stale()) return;
      _loadingKey = null;
      _playingKey = null;
      await _release();
      if (!stale()) onChanged();
    }
  }

  Future<void> stop() async {
    _generation++;
    _endTimer?.cancel();
    _endTimer = null;
    final changed = _playingKey != null || _loadingKey != null;
    _playingKey = null;
    _loadingKey = null;
    await _release();
    if (changed && !_disposed) onChanged();
  }

  Future<void> _release() async {
    final source = _source;
    _source = null;
    if (source != null && SoLoud.instance.isInitialized) {
      try {
        await SoLoud.instance.disposeSource(source);
      } catch (_) {}
    }
  }

  void dispose() {
    _disposed = true;
    _generation++;
    _endTimer?.cancel();
    _playingKey = null;
    _loadingKey = null;
    unawaited(_release());
  }
}

/// Small uppercase pill: tier badges (FREE / PRO) and voice qualities.
class VoicePill extends StatelessWidget {
  const VoicePill({super.key, required this.label, this.emphasis = false});

  final String label;

  /// Accent-tinted (PRO) instead of neutral.
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final fg = emphasis ? ka.accent : ka.inkMuted;
    final bg = emphasis ? ka.accent.withValues(alpha: 0.13) : ka.fill;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(KaTheme.radiusPill),
      ),
      child: Text(
        label,
        style: ka
            .ui(size: 9.5, weight: FontWeight.w700, color: fg)
            .copyWith(letterSpacing: 0.8, height: 1.2),
      ),
    );
  }
}

/// A tier's heading above its card(s): name, a FREE pill or the shared
/// [ProBadge] (locked for free users, unlocked for Pro), and a one-line
/// description of what the tier is.
class TierHeader extends StatelessWidget {
  const TierHeader({
    super.key,
    required this.title,
    required this.description,
    required this.pro,
    this.feature,
    this.top = 30,
  });

  final String title;
  final String description;
  final bool pro;

  /// The Pro feature behind the tier: a locked badge opens its paywall.
  final ProFeature? feature;
  final double top;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, top, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  title,
                  style: ka.ui(size: 17, weight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 8),
              if (pro)
                ProBadge(feature: feature)
              else
                VoicePill(label: l10n.vo4BadgeFree),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            description,
            style: ka.ui(size: 12.5, color: ka.inkMuted).copyWith(height: 1.35),
          ),
        ],
      ),
    );
  }
}

/// The selected-voice check.
class VoiceCheck extends StatelessWidget {
  const VoiceCheck({super.key});

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(color: ka.accent, shape: BoxShape.circle),
      child: Icon(context.glyphs.check, size: 13, color: Colors.white),
    );
  }
}

/// One voice in a tier list: name (+ pill), subtitle, a play-sample button,
/// optional extra trailing widgets and the selected check.
class VoiceRow extends StatelessWidget {
  const VoiceRow({
    super.key,
    required this.name,
    this.subtitle,
    this.subtitleIsError = false,
    this.pill,
    this.selected = false,
    this.dimmed = false,
    required this.onTap,
    this.sampleState,
    this.onSample,
    this.trailing = const [],
  });

  final String name;
  final String? subtitle;
  final bool subtitleIsError;
  final String? pill;
  final bool selected;

  /// Not usable yet (model not downloaded): text in a quieter ink.
  final bool dimmed;
  final VoidCallback? onTap;

  /// null = idle, true = playing, false = loading.
  final bool? sampleState;
  final VoidCallback? onSample;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final sub = subtitle;
    final playing = sampleState == true;
    final loading = sampleState == false;
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ka.ui(
                            size: 15.5,
                            weight: FontWeight.w500,
                            color: dimmed ? ka.inkMuted : ka.ink,
                          ),
                        ),
                      ),
                      if (pill != null) ...[
                        const SizedBox(width: 8),
                        VoicePill(label: pill!),
                      ],
                    ],
                  ),
                  if (sub != null && sub.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: ka
                          .ui(
                            size: 12.5,
                            color: subtitleIsError ? ka.accent : ka.inkMuted,
                          )
                          .copyWith(
                            height: 1.3,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            if (onSample != null)
              loading
                  ? const SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(child: KaLoader(size: 4)),
                    )
                  : KaIconButton(
                      icon: playing ? context.icons.stop : context.icons.play,
                      size: 34,
                      iconSize: 16,
                      selected: playing,
                      tooltip: playing
                          ? l10n.uiVoiceStopSample
                          : l10n.voicePlaySample,
                      onPressed: onSample,
                    ),
            ...trailing,
            if (selected) ...[
              const SizedBox(width: 4),
              const VoiceCheck(),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: onTap != null,
      child: onTap == null
          ? row
          : KaPressable(
              pressedScale: 1,
              pressedOpacity: 0.55,
              onTap: onTap,
              child: row,
            ),
    );
  }
}

/// A thin progress ring with an optional percentage; indeterminate (a
/// slowly turning arc) when [progress] is null.
class CircularProgressRing extends StatefulWidget {
  const CircularProgressRing({
    super.key,
    required this.progress,
    required this.color,
    this.showPercent = false,
  });

  final double? progress;
  final Color color;
  final bool showPercent;

  @override
  State<CircularProgressRing> createState() => _CircularProgressRingState();
}

class _CircularProgressRingState extends State<CircularProgressRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CircularProgressRing old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.progress == null && !still) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    final p = widget.progress;
    final ring = CustomPaint(
      painter: GoalRingPainter(
        progress: p ?? 0.28,
        track: ka.fill,
        accent: widget.color,
        strokeWidth: 2.6,
      ),
      child: widget.showPercent && p != null
          ? Center(
              child: Text(
                '${(p * 100).floor()}',
                style: ka
                    .ui(size: 8.5, weight: FontWeight.w700, color: ka.inkMuted)
                    .copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
            )
          : null,
    );
    if (p != null) return ring;
    return RotationTransition(turns: _spin, child: ring);
  }
}

/// An info row with an icon, a title, a description and an optional action
/// (guidance like "download better voices in Settings").
class VoiceInfoRow extends StatelessWidget {
  const VoiceInfoRow({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.tone,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  /// Tints the icon (e.g. accent for a problem).
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: (tone ?? ka.inkMuted).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: tone ?? ka.inkMuted),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: ka.ui(size: 15, weight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: ka
                      .ui(size: 12.5, color: ka.inkMuted)
                      .copyWith(height: 1.4),
                ),
                if (action != null) ...[const SizedBox(height: 10), action!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
