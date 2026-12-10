import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:intl/intl.dart';

import '../../../core/haptics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/ka_theme.dart';
import '../../../core/ui/ka_ui.dart';
import '../../../ingestion/enrichment/orp_calculator.dart';
import '../../../l10n/app_localizations.dart';
import '../../../models/app_settings.dart';
import '../../reader/orp_word_painter.dart';
import '../../reader/paged/page_turn.dart';
import '../../reader/reader_chrome.dart' show ReaderSurface;
import 'mode_previews.dart';
import 'pacing_previews.dart';
import 'page_turn_previews.dart';
import 'preview_clock.dart';
import 'preview_paint.dart';

/// Short, hands-on demos behind the previews' "Try it": swipe a page, play
/// and speed up a word stream, drag the focus point, compare pacing. Each
/// opens in a small sheet with a one-line explanation and, where it fits,
/// a button that keeps what you tried.

/// Opens a demo sheet: a title, one line saying what to do, the demo, and
/// an optional action.
Future<void> showPreviewDemo(
  BuildContext context, {
  required String title,
  required String hint,
  required WidgetBuilder demo,
}) {
  return showKaSheet<void>(
    context,
    builder: (context) {
      final ka = KaTheme.of(context);
      final l10n = AppLocalizations.of(context)!;
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KaSheetHeader(
                title: title,
                onClose: () => Navigator.of(context).maybePop(),
                closeTooltip: l10n.rs2Close,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: Text(
                  hint,
                  style: ka
                      .ui(size: 14, color: ka.inkMuted)
                      .copyWith(height: 1.35),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: demo(context),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The demo's stage: a rounded card on the stage colour.
class _Stage extends StatelessWidget {
  const _Stage({required this.child, this.height = 240});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: height,
        child: ColoredBox(color: previewStageColor(ka), child: child),
      ),
    );
  }
}

String pageTurnLabel(AppLocalizations l10n, PageTurnStyle s) => switch (s) {
  PageTurnStyle.curl => l10n.uiPageTurnCurl,
  PageTurnStyle.slide => l10n.uiPageTurnSlide,
  PageTurnStyle.fade => l10n.uiPageTurnFade,
  PageTurnStyle.scroll => l10n.uiPageTurnScroll,
};

// ---------------------------------------------------------------------------
// Page turns: swipe a page
// ---------------------------------------------------------------------------

/// Swipe a mini page to turn it with the chosen style — the real curl
/// follows the finger — and keep the style you like.
Future<void> showPageTurnDemo(
  BuildContext context, {
  required AppSettings settings,
  required PageTurnStyle initial,
  required ValueChanged<PageTurnStyle> onUse,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showPreviewDemo(
    context,
    title: l10n.pv3DemoTurnTitle,
    hint: l10n.pv3DemoTurnHint,
    demo: (_) => PageTurnDemo(
      settings: settings,
      initial: initial,
      onUse: (s) {
        onUse(s);
        Navigator.of(context).maybePop();
      },
    ),
  );
}

class PageTurnDemo extends StatefulWidget {
  const PageTurnDemo({
    super.key,
    required this.settings,
    required this.initial,
    required this.onUse,
  });

  final AppSettings settings;
  final PageTurnStyle initial;
  final ValueChanged<PageTurnStyle> onUse;

  @override
  State<PageTurnDemo> createState() => _PageTurnDemoState();
}

class _PageTurnDemoState extends State<PageTurnDemo>
    with SingleTickerProviderStateMixin {
  late PageTurnStyle _style = widget.initial;
  late final AnimationController _settle = AnimationController(vsync: this)
    ..addListener(_onSettle);
  final ValueNotifier<int> _repaint = ValueNotifier(0);

  int _page = 0;
  double _progress = 0; // 0 flat … 1 turned
  double _scroll = 0;
  Offset? _finger; // curl: page-space finger
  Offset _grab = Offset.zero;
  Size _pageSize = Size.zero;
  double _settleFrom = 0;
  double _settleTo = 0;
  Offset? _fingerFrom;
  bool _dragging = false;

  @override
  void dispose() {
    _settle.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _bump() => _repaint.value++;

  void _onSettle() {
    final k = Curves.easeOutCubic.transform(_settle.value);
    if (_style == PageTurnStyle.scroll) {
      _scroll = _settleFrom + (_settleTo - _settleFrom) * k;
    } else {
      _progress = _settleFrom + (_settleTo - _settleFrom) * k;
      if (_style == PageTurnStyle.curl && _fingerFrom != null) {
        final end = _settleTo >= 1
            ? fullyTurnedFinger(_grab, _pageSize)
            : _grab;
        _finger = Offset.lerp(_fingerFrom, end, k);
      }
      if (_settle.isCompleted && _settleTo >= 1) {
        _page++;
        _progress = 0;
        _finger = null;
      } else if (_settle.isCompleted) {
        _finger = null;
      }
    }
    _bump();
  }

  Rect _pageRect(Size stage) => PageTurnStage.pageRectIn(stage, 18);

  void _start(DragStartDetails d, Size stage) {
    _settle.stop();
    _dragging = true;
    final r = _pageRect(stage);
    _pageSize = r.size;
    final local = d.localPosition - r.topLeft;
    _grab = grabPointFor(local, r.size);
    _finger = _grab;
  }

  void _update(DragUpdateDetails d, Size stage) {
    if (!_dragging) return;
    final r = _pageRect(stage);
    if (_style == PageTurnStyle.scroll) {
      _scroll = math.max(0, _scroll - d.delta.dy);
    } else {
      _finger = (_finger ?? _grab) + d.delta;
      final dx = (_grab.dx - _finger!.dx).clamp(0.0, r.width * 1.6);
      _progress = (dx / (r.width * 1.25)).clamp(0.0, 1.0);
    }
    _bump();
  }

  void _end(DragEndDetails d, Size stage) {
    if (!_dragging) return;
    _dragging = false;
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (_style == PageTurnStyle.scroll) {
      final v = -d.velocity.pixelsPerSecond.dy;
      _settleFrom = _scroll;
      _settleTo = math.max(0, _scroll + v * 0.25);
    } else {
      final fling = d.velocity.pixelsPerSecond.dx < -300;
      _settleFrom = _progress;
      _settleTo = (_progress > 0.35 || fling) ? 1 : 0;
      _fingerFrom = _finger;
      if (_settleTo >= 1) Haptics.tick();
    }
    _settle.duration = Duration(milliseconds: reduce ? 1 : 360);
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final look = PreviewLook(widget.settings);
    final ka = KaTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaSegmented<PageTurnStyle>(
          value: _style,
          options: [
            for (final s in PageTurnStyle.values) (s, pageTurnLabel(l10n, s)),
          ],
          onChanged: (s) => setState(() {
            _style = s;
            _progress = 0;
            _finger = null;
            _settle.stop();
          }),
        ),
        const SizedBox(height: 12),
        _Stage(
          height: 300,
          child: LayoutBuilder(
            builder: (context, c) {
              final stage = Size(c.maxWidth, c.maxHeight);
              return Semantics(
                label: l10n.pv3DemoTurnHint,
                child: GestureDetector(
                  key: const ValueKey('pv3-turn-stage'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => _start(d, stage),
                  onPanUpdate: (d) => _update(d, stage),
                  onPanEnd: (d) => _end(d, stage),
                  onTap: () {
                    // A tap turns the page, as in the reader.
                    if (_style == PageTurnStyle.scroll) return;
                    final r = _pageRect(stage);
                    _pageSize = r.size;
                    _grab = Offset(r.width, r.height);
                    _fingerFrom = _grab;
                    _settleFrom = 0;
                    _settleTo = 1;
                    _settle.duration = const Duration(milliseconds: 600);
                    _settle.forward(from: 0);
                  },
                  child: PageTurnStage(
                    key: ValueKey(_style),
                    style: _style,
                    look: look,
                    repaint: _repaint,
                    pagePadding: 18,
                    frame: (size) {
                      final f = _finger;
                      return TurnFrame(
                        front: _page,
                        progress: _progress,
                        curl: f == null
                            ? null
                            : curlFor(grab: _grab, finger: f, size: size),
                        scroll: _scroll,
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _style == PageTurnStyle.scroll
                ? l10n.pv3DemoScrollTip
                : l10n.pv3DemoSwipeTip,
            style: ka.ui(size: 12.5, color: ka.inkFaint),
          ),
        ),
        const SizedBox(height: 14),
        KaButton(
          label: l10n.pv3UseThis(pageTurnLabel(l10n, _style)),
          expand: true,
          onPressed: () => widget.onUse(_style),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Speed: play, pause, drag the speed
// ---------------------------------------------------------------------------

/// A word stream to play, pause and speed up; keeps the speed you pick.
Future<void> showSpeedDemo(
  BuildContext context, {
  required AppSettings settings,
  required ValueChanged<int> onUse,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showPreviewDemo(
    context,
    title: l10n.pv3DemoSpeedTitle,
    hint: l10n.pv3DemoSpeedHint,
    demo: (_) => SpeedDemo(
      settings: settings,
      onUse: (w) {
        onUse(w);
        Navigator.of(context).maybePop();
      },
    ),
  );
}

class SpeedDemo extends StatefulWidget {
  const SpeedDemo({super.key, required this.settings, required this.onUse});

  final AppSettings settings;
  final ValueChanged<int> onUse;

  @override
  State<SpeedDemo> createState() => _SpeedDemoState();
}

class _SpeedDemoState extends State<SpeedDemo>
    with SingleTickerProviderStateMixin {
  late double _wpm = widget.settings.targetWpm.toDouble();
  late final _PlayClock _clock = _PlayClock(this, onStop: _onStop);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !MediaQuery.disableAnimationsOf(context)) {
        setState(_clock.play);
      }
    });
  }

  void _onStop() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final s = widget.settings.copyWith(targetWpm: _wpm.round());
    final look = PreviewLook(s);
    final schedule = StreamSchedule(
      PreviewText.tokens(l10n.pv3RsvpSample),
      settings: s,
      wpm: _wpm,
    );
    _clock.length = schedule.total / 1000;
    _clock.speedScale = 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(_clock.toggle),
          child: _Stage(
            height: 200,
            child: ColoredBox(
              color: look.paper,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RsvpWord(
                    time: _clock.time,
                    schedule: schedule,
                    settings: s,
                    look: look,
                    maxSize: 40,
                    axisFraction: 0.42,
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 12,
                    child: Center(
                      child: _PlayBadge(
                        playing: _clock.playing,
                        look: look,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text(l10n.pv3Speed, style: ka.ui(size: 14, weight: FontWeight.w600)),
            const Spacer(),
            Text(
              '${_wpm.round()} ${l10n.wpm}',
              style: ka
                  .ui(size: 14, weight: FontWeight.w700, color: ka.accent)
                  .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ],
        ),
        KaSlider(
          value: _wpm,
          min: 100,
          max: 1000,
          divisions: 36,
          semanticLabel: l10n.pv3Speed,
          semanticValue: '${_wpm.round()} ${l10n.wpm}',
          onChanged: (v) => setState(() => _wpm = (v / 25).round() * 25.0),
        ),
        const SizedBox(height: 14),
        KaButton(
          label: l10n.pv3UseSpeed(_wpm.round()),
          expand: true,
          onPressed: () => widget.onUse(_wpm.round()),
        ),
      ],
    );
  }
}

/// A play/pause badge on a demo's paper.
class _PlayBadge extends StatelessWidget {
  const _PlayBadge({required this.playing, required this.look});

  final bool playing;
  final PreviewLook look;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: look.ink.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            playing ? context.icons.pause : context.icons.play,
            size: 12,
            color: look.ink.withValues(alpha: 0.7),
          ),
          const SizedBox(width: 5),
          Text(
            playing ? l10n.pv3TapToPause : l10n.pv3TapToPlay,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: look.ink.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// A demo's own play clock: drives a [PreviewTime] while playing, through
/// [length] seconds (twice round), then stops by itself.
class _PlayClock {
  _PlayClock(TickerProvider vsync, {required this.onStop}) {
    _ticker = vsync.createTicker(_tick);
  }

  final VoidCallback onStop;
  final PreviewTime time = PreviewTime(stillAt: 0.5);
  late final Ticker _ticker;
  double length = 4;
  double speedScale = 1;
  double _at = 0;
  Duration _last = Duration.zero;

  /// Set when a run reaches its end; the next play starts over.
  bool _finished = false;
  bool get playing => _ticker.isActive;

  void play() {
    if (playing) return;
    if (_finished || _at >= length * 2) {
      _at = 0;
      _finished = false;
      time.seek(_at);
    }
    _last = Duration.zero;
    _ticker.start();
  }

  void pause() {
    if (!playing) return;
    _ticker.stop();
  }

  void toggle() => playing ? pause() : play();

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _at += dt * speedScale;
    if (_at >= length * 2) {
      _at = length * 2 - 0.001;
      _finished = true;
      _ticker.stop();
      onStop();
    }
    time.seek(_at);
  }

  void dispose() {
    _ticker.dispose();
    time.dispose();
  }
}

// ---------------------------------------------------------------------------
// Focus point: drag the red letter
// ---------------------------------------------------------------------------

/// A big word with its pivot letter; drag sideways to move the focus
/// point and watch the anchor shift. Changes apply as you drag.
Future<void> showFocusPointDemo(
  BuildContext context, {
  required AppSettings settings,
  required ValueChanged<double> onChanged,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showPreviewDemo(
    context,
    title: l10n.pv3DemoFocusTitle,
    hint: l10n.pv3DemoFocusHint,
    demo: (_) => FocusPointDemo(settings: settings, onChanged: onChanged),
  );
}

class FocusPointDemo extends StatefulWidget {
  const FocusPointDemo({
    super.key,
    required this.settings,
    required this.onChanged,
  });

  final AppSettings settings;
  final ValueChanged<double> onChanged;

  @override
  State<FocusPointDemo> createState() => _FocusPointDemoState();
}

class _FocusPointDemoState extends State<FocusPointDemo> {
  late double _pct = widget.settings.orpOffsetPct;
  int _word = 0;

  static const _min = 0.2, _max = 0.5;

  /// The unsnapped position under the finger.
  double _raw = 0;

  void _nudge(double delta) {
    _raw = (_raw + delta).clamp(_min, _max);
    // Snap to the slider's steps (0.05).
    final snapped = ((_raw - _min) / 0.05).round() * 0.05 + _min;
    if ((snapped - _pct).abs() > 1e-6) {
      Haptics.tick();
      setState(() => _pct = snapped);
      widget.onChanged(snapped);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final ka = KaTheme.of(context);
    final words = PreviewText.tokens(l10n.pv3FocusWords);
    final token = words[_word % words.length];
    final s = widget.settings.copyWith(
      orpEnabled: true,
      orpOffsetPct: _pct,
      crosshairs: true,
      readingFontSize: 42,
    );
    final look = PreviewLook(s);
    final fmt = NumberFormat.percentPattern(
      Localizations.localeOf(context).toString(),
    );
    final pct = fmt.format(_pct);
    final pivot = orpIndexFor(token.text, offsetPct: _pct);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Stage(
          height: 200,
          child: LayoutBuilder(
            builder: (context, c) => Semantics(
              slider: true,
              label: l10n.pivotPosition,
              value: pct,
              increasedValue: fmt.format(math.min(_max, _pct + 0.05)),
              decreasedValue: fmt.format(math.max(_min, _pct - 0.05)),
              onIncrease: () {
                _raw = _pct;
                _nudge(0.05);
              },
              onDecrease: () {
                _raw = _pct;
                _nudge(-0.05);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _raw = _pct,
                onHorizontalDragUpdate: (d) =>
                    _nudge(d.delta.dx / (c.maxWidth * 0.8) * (_max - _min)),
                onTap: () => setState(() => _word++),
                child: ColoredBox(
                  color: look.paper,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(
                        painter: OrpWordPainter(
                          token: token,
                          settings: s,
                          ka: look.page,
                          axisFraction: 0.5,
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 14,
                        child: Center(
                          child: Text(
                            l10n.pv3FocusReadout(
                              pct,
                              token.text.substring(pivot, pivot + 1),
                            ),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: look.ink.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            l10n.pv3DemoFocusTip,
            style: ka.ui(size: 12.5, color: ka.inkFaint),
          ),
        ),
        const SizedBox(height: 14),
        KaButton(
          label: l10n.pv3Done,
          expand: true,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Reading modes: a bigger, pausable look
// ---------------------------------------------------------------------------

/// A bigger look at a reading mode, tap to pause, with a button to switch
/// to it.
Future<void> showModeDemo(
  BuildContext context, {
  required AppSettings settings,
  required ReaderSurface surface,
  required String title,
  required String hint,
  required ValueChanged<ReaderSurface> onUse,
}) {
  return showPreviewDemo(
    context,
    title: title,
    hint: hint,
    demo: (_) => ModeDemo(
      settings: settings,
      surface: surface,
      onUse: (s) {
        onUse(s);
        Navigator.of(context).maybePop();
      },
    ),
  );
}

class ModeDemo extends StatefulWidget {
  const ModeDemo({
    super.key,
    required this.settings,
    required this.surface,
    required this.onUse,
  });

  final AppSettings settings;
  final ReaderSurface surface;
  final ValueChanged<ReaderSurface> onUse;

  @override
  State<ModeDemo> createState() => _ModeDemoState();
}

class _ModeDemoState extends State<ModeDemo> {
  bool _playing = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final look = PreviewLook(widget.settings);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: () => setState(() => _playing = !_playing),
          child: _Stage(
            height: 240,
            child: Stack(
              fit: StackFit.expand,
              children: [
                TickerMode(
                  enabled: _playing,
                  child: ModePreview(
                    surface: widget.surface,
                    settings: widget.settings,
                  ),
                ),
                Positioned(
                  right: 10,
                  top: 10,
                  child: _PlayBadge(playing: _playing, look: look),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        KaButton(
          label: l10n.pv3UseMode,
          expand: true,
          onPressed: () => widget.onUse(widget.surface),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Pacing: with and without the pauses
// ---------------------------------------------------------------------------

/// The same sentence with the pacing pauses and at an even beat, to
/// compare.
Future<void> showPacingDemo(
  BuildContext context, {
  required AppSettings settings,
}) {
  final l10n = AppLocalizations.of(context)!;
  return showPreviewDemo(
    context,
    title: l10n.pv3DemoPacingTitle,
    hint: l10n.pv3DemoPacingHint,
    demo: (_) => PacingDemo(settings: settings),
  );
}

class PacingDemo extends StatefulWidget {
  const PacingDemo({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<PacingDemo> createState() => _PacingDemoState();
}

class _PacingDemoState extends State<PacingDemo> {
  bool _paced = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KaSegmented<bool>(
          value: _paced,
          options: [(true, l10n.pv3WithPauses), (false, l10n.pv3EvenBeat)],
          onChanged: (v) => setState(() => _paced = v),
        ),
        const SizedBox(height: 12),
        _Stage(
          height: 210,
          child: PacingTapePreview(
            key: ValueKey(_paced),
            settings: widget.settings,
            pacing: _paced,
          ),
        ),
        const SizedBox(height: 14),
        KaButton(
          label: l10n.pv3Done,
          expand: true,
          style: KaButtonStyle.tonal,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ],
    );
  }
}

/// Clock length helper for tests: a full preview cycle with its breath.
const double previewCycleSeconds =
    PreviewClock.activeSeconds + PreviewClock.restSeconds;
