import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/app_settings.dart';
import '../../core/theme/ka_pigments.dart';
import '../../core/theme/ka_tokens.dart';

/// The reader's own light: an in-app dimmer and a warm (amber) wash, laid
/// over the reading surface like a screen filter. Neither touches the
/// device brightness, and neither takes a touch.

/// When "warm after sunset" turns the warm light on and off, local time.
const int kWarmOnMinute = 19 * 60;
const int kWarmOffMinute = 7 * 60;

/// How long the warm light takes to fade in (and out again).
const int kWarmFadeMinutes = 10;

/// How much of the warm light the clock allows at [now]: 0 by day, 1 by
/// night (19:00–07:00), ramping over ten minutes at either end so it never
/// snaps on mid-page.
double nightWarmFactor(DateTime now) {
  final m = now.hour * 60 + now.minute + now.second / 60;
  if (m >= kWarmOnMinute) {
    return ((m - kWarmOnMinute) / kWarmFadeMinutes).clamp(0.0, 1.0);
  }
  if (m < kWarmOffMinute) return 1;
  if (m < kWarmOffMinute + kWarmFadeMinutes) {
    return 1 - (m - kWarmOffMinute) / kWarmFadeMinutes;
  }
  return 0;
}

/// The warm light actually shown at [now].
double effectiveWarmth(AppSettings s, DateTime now) =>
    s.autoWarm ? s.warmLight * nightWarmFactor(now) : s.warmLight;

/// The amber the warm light tints toward (a low-colour-temperature white).
const Color kWarmAmber = KaPigments.warmAmber;

/// How far toward [kWarmAmber] the warm light goes at full strength. At
/// 0.62 (before) full warmth cut blue to 57% and green to 78%, which
/// muddied colours and softened text; at 0.42 full warmth keeps blue at
/// 71% and green at 85% — clearly warm, never brown.
const double kWarmMaxMix = 0.42;

/// The multiply colour for a warm light of [warmth] (0–1): white (no
/// change) at 0, a gentle amber at 1. Multiplying keeps dark ink dark, so
/// text stays as legible as before — paper and light ink just warm up.
Color warmMultiplyColor(double warmth) =>
    Color.lerp(KaPigments.white, kWarmAmber, kWarmMaxMix * warmth.clamp(0, 1))!;

/// Lays the dimmer and warm light over everything beneath it, without ever
/// intercepting a touch. With "warm after sunset" on, it re-reads the
/// clock every half minute so the fade happens while you read.
class ReaderLightOverlay extends StatefulWidget {
  const ReaderLightOverlay({super.key, required this.settings, this.clock});

  final AppSettings settings;

  /// The time source (tests pin it).
  final DateTime Function()? clock;

  @override
  State<ReaderLightOverlay> createState() => _ReaderLightOverlayState();
}

class _ReaderLightOverlayState extends State<ReaderLightOverlay> {
  Timer? _tick;

  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _syncTimer();
  }

  @override
  void didUpdateWidget(ReaderLightOverlay old) {
    super.didUpdateWidget(old);
    if (old.settings.autoWarm != widget.settings.autoWarm ||
        old.settings.warmLight != widget.settings.warmLight) {
      _syncTimer();
    }
  }

  void _syncTimer() {
    _tick?.cancel();
    _tick = null;
    final s = widget.settings;
    if (s.autoWarm && s.warmLight > 0) {
      _tick = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final warmth = effectiveWarmth(s, _now());
    final dim = s.readerDim.clamp(0.0, kMaxReaderDim);
    // A change of light eases over a beat instead of snapping, like a
    // lamp on a dimmer (and snaps when the system asks for less motion).
    final duration = MediaQuery.maybeDisableAnimationsOf(context) ?? false
        ? Duration.zero
        : KaMotion.settle;
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: dim),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, dim, _) => TweenAnimationBuilder<double>(
          tween: Tween<double>(end: warmth),
          duration: duration,
          curve: Curves.easeOutCubic,
          builder: (context, warmth, _) => CustomPaint(
            size: Size.infinite,
            painter: ReaderLightPainter(warmth: warmth, dim: dim),
          ),
        ),
      ),
    );
  }
}

/// Paints the warm wash (multiplied, so ink stays ink) and then the dimmer.
class ReaderLightPainter extends CustomPainter {
  const ReaderLightPainter({required this.warmth, required this.dim});

  /// 0–1.
  final double warmth;

  /// 0–[kMaxReaderDim]: how much darker the page gets.
  final double dim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (warmth > 0.001) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = warmMultiplyColor(warmth)
          ..blendMode = BlendMode.multiply,
      );
    }
    if (dim > 0.001) {
      canvas.drawRect(
        rect,
        Paint()..color = KaPigments.black.withValues(alpha: dim),
      );
    }
  }

  @override
  bool shouldRepaint(ReaderLightPainter old) =>
      old.warmth != warmth || old.dim != dim;
}
