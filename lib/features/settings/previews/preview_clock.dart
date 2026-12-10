import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// One shared clock drives every settings preview, so a page full of
/// previews costs a single ticker, and they all move in step.
///
/// The clock runs in cycles: an [activeSeconds] stretch of motion, then a
/// short [restSeconds] breath with no frames at all (a timer, not a ticker,
/// waits it out). The breath is what a looping GIF does between plays, and
/// it means a screen full of previews still goes fully idle for a moment —
/// so the clock never keeps the device (or a test's `pumpAndSettle`) busy
/// forever.
///
/// The clock only runs while at least one visible preview listens to it.
class PreviewClock {
  PreviewClock._();

  static final PreviewClock instance = PreviewClock._();

  /// Seconds of motion per cycle.
  static const double activeSeconds = 6.0;

  /// Seconds of stillness between cycles.
  static const double restSeconds = 1.0;

  final Set<VoidCallback> _listeners = {};
  Ticker? _ticker;
  Timer? _rest;

  double _t = 0;
  int _cycle = 0;

  /// Seconds into the current cycle's motion (0 … [activeSeconds]).
  double get t => _t;

  /// How many cycles have completed since the clock last started.
  int get cycle => _cycle;

  /// Total motion time: [cycle] full cycles plus [t]. Continuous streams
  /// (a scrolling column, flashing words) read this so they carry on where
  /// they paused instead of jumping back.
  double get playhead => _cycle * activeSeconds + _t;

  /// Whether the clock is in its breath between cycles.
  bool get resting => _rest != null;

  void addListener(VoidCallback listener) {
    _listeners.add(listener);
    if (_listeners.length == 1) _start();
  }

  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
    if (_listeners.isEmpty) _stop();
  }

  void _start() {
    _t = 0;
    _cycle = 0;
    _ticker ??= Ticker(_onTick, debugLabel: 'PreviewClock');
    _ticker!.start();
  }

  void _stop() {
    _rest?.cancel();
    _rest = null;
    _ticker?.dispose();
    _ticker = null;
  }

  void _onTick(Duration elapsed) {
    final s = elapsed.inMicroseconds / 1e6;
    if (s >= activeSeconds) {
      _t = activeSeconds;
      _ticker?.stop();
      _notify();
      _rest = Timer(
        Duration(milliseconds: (restSeconds * 1000).round()),
        () {
          _rest = null;
          if (_listeners.isEmpty) return;
          _cycle++;
          _t = 0;
          _ticker?.start();
          _notify();
        },
      );
      return;
    }
    _t = s;
    _notify();
  }

  void _notify() {
    for (final l in List.of(_listeners)) {
      l();
    }
  }
}

/// A preview's own view of the clock: it only moves while the preview is
/// on screen, its route is in front, animations are allowed and its host
/// lets it play. Otherwise it holds [stillAt] — a representative frame.
class PreviewTime extends ChangeNotifier {
  PreviewTime({this.stillAt = 2.0});

  /// The frame shown when motion is off (the host may move it, e.g. when
  /// a new speed re-times the words).
  double stillAt;

  double _t = 0;
  int _cycle = 0;
  bool _still = false;

  /// Seconds into this cycle's motion.
  double get t => _still ? stillAt : _t;

  /// Completed cycles.
  int get cycle => _still ? 0 : _cycle;

  /// Continuous motion time across cycles.
  double get playhead => _still ? stillAt : _cycle * PreviewClock.activeSeconds + _t;

  /// True when the preview is showing its still frame.
  bool get still => _still;

  void _set(double t, int cycle) {
    if (t == _t && cycle == _cycle && !_still) return;
    _t = t;
    _cycle = cycle;
    _still = false;
    notifyListeners();
  }

  void _repaint() => notifyListeners();

  /// Drives the time by hand (the interactive demos run their own clock).
  void seek(double t, [int cycle = 0]) => _set(t, cycle);
}

/// Hosts one preview: subscribes it to the shared [PreviewClock] while it
/// is on screen and its route is current, and freezes it on a still frame
/// when the platform asks for reduced motion — or when its host says it
/// should rest ([playing] false), so a page of previews can let only the
/// one that matters move.
///
/// [builder] runs once per configuration, not per frame: paint from
/// [PreviewTime] (a [Listenable]) with `CustomPaint(repaint: time)` or an
/// [AnimatedBuilder] so only the drawing re-runs.
class PreviewLoop extends StatefulWidget {
  const PreviewLoop({
    super.key,
    required this.builder,
    this.stillAt = 2.0,
    this.playing = true,
  });

  final Widget Function(BuildContext context, PreviewTime time) builder;

  /// Seconds into the cycle to show when motion is off.
  final double stillAt;

  /// False holds the still frame ([stillAt]) — a resting picture that
  /// still says what the option does — until the host lets it play.
  final bool playing;

  @override
  State<PreviewLoop> createState() => _PreviewLoopState();
}

class _PreviewLoopState extends State<PreviewLoop> {
  late final PreviewTime _time = PreviewTime(stillAt: widget.stillAt);
  bool _listening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PreviewLoop old) {
    super.didUpdateWidget(old);
    if (old.stillAt != widget.stillAt) {
      _time.stillAt = widget.stillAt;
      if (_time._still) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _time._repaint();
        });
      }
    }
    if (old.playing != widget.playing) _sync();
  }

  void _sync() {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final ticking = TickerMode.of(context);
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    final resting = reduce || !widget.playing;
    final shouldListen = !resting && ticking && current;
    var changed = false;
    if (resting && !_time._still) {
      _time._still = true;
      changed = true;
    }
    if (shouldListen && !_listening) {
      PreviewClock.instance.addListener(_onClock);
      _listening = true;
      // Join the clock where it is, silently: we're mid-build.
      final c = PreviewClock.instance;
      _time
        .._t = c.t
        .._cycle = c.cycle
        .._still = false;
      changed = true;
    } else if (!shouldListen && _listening) {
      PreviewClock.instance.removeListener(_onClock);
      _listening = false;
    }
    if (changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _time._repaint();
      });
    }
  }

  void _onClock() {
    if (!mounted || !_onScreen()) return;
    final c = PreviewClock.instance;
    _time._set(c.t, c.cycle);
  }

  /// Cheap visibility test: does the preview's box overlap the window?
  bool _onScreen() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return true;
    final view = View.maybeOf(context);
    if (view == null) return true;
    final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    return rect.overlaps(screen);
  }

  @override
  void dispose() {
    if (_listening) PreviewClock.instance.removeListener(_onClock);
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: widget.builder(context, _time));
}

/// Lets a preview play for a while after [value] changes, then rest.
///
/// For previews of a setting the reader tunes (a speed, a word size): a
/// still frame says what it is; motion shows what the change did, then
/// settles — so the page is calm until the reader acts. [builder] gets
/// whether to play now. [onPlayingChanged] reports the switch, so a host
/// can pause other previews meanwhile (never two word-flashers at once).
class PlayAfterChange extends StatefulWidget {
  const PlayAfterChange({
    super.key,
    required this.value,
    required this.builder,
    this.hold = const Duration(seconds: 4),
    this.onPlayingChanged,
  });

  final Object? value;
  final Widget Function(BuildContext context, bool playing) builder;

  /// How long motion lasts after the last change.
  final Duration hold;
  final ValueChanged<bool>? onPlayingChanged;

  @override
  State<PlayAfterChange> createState() => _PlayAfterChangeState();
}

class _PlayAfterChangeState extends State<PlayAfterChange> {
  Timer? _timer;

  bool get _playing => _timer?.isActive ?? false;

  @override
  void didUpdateWidget(PlayAfterChange old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      final was = _playing;
      _timer?.cancel();
      _timer = Timer(widget.hold, () {
        if (!mounted) return;
        setState(() {});
        widget.onPlayingChanged?.call(false);
      });
      if (!was) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onPlayingChanged?.call(true);
        });
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _playing);
}
