import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';

/// The app's loader: three dots reading left-to-right, the accent pivot
/// breathing through them like a word being flashed. Replaces the stock
/// circular spinner everywhere.
class KaLoader extends StatefulWidget {
  const KaLoader({super.key, this.size = 8});

  final double size;

  @override
  State<KaLoader> createState() => _KaLoaderState();
}

class _KaLoaderState extends State<KaLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ka = KaTheme.of(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) SizedBox(width: widget.size * 0.9),
              _dot(ka, _pulse(t, i / 3)),
            ],
          ],
        );
      },
    );
  }

  /// 0..1 emphasis for a dot whose turn starts at [phase].
  double _pulse(double t, double phase) {
    var local = (t - phase) % 1.0;
    if (local < 0) local += 1.0;
    // Sharp rise, gentle decay — reads as a sweep, not a blink.
    if (local < 0.18) return local / 0.18;
    if (local < 0.6) return 1 - (local - 0.18) / 0.42;
    return 0;
  }

  Widget _dot(KaTheme ka, double emphasis) {
    return Transform.scale(
      scale: 0.75 + emphasis * 0.45,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.lerp(ka.inkFaint, ka.accent, emphasis),
        ),
      ),
    );
  }
}
