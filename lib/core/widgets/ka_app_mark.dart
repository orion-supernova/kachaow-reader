import 'package:flutter/material.dart';

import '../theme/ka_theme.dart';

/// The app's mark, drawn rather than bundled: a Fraunces "K" on a deep
/// rounded tile, split by the accent focus ticks of the reading pivot —
/// the same composition as the launcher icon.
class KaAppMark extends StatelessWidget {
  const KaAppMark({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    final s = size;
    final tick = Container(
      width: s * 0.05,
      height: s * 0.11,
      decoration: BoxDecoration(
        color: const Color(0xFFE23F3F),
        borderRadius: BorderRadius.circular(s),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: s,
        height: s,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(s * 0.26),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF1E1E25), Color(0xFF0E0E12)],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
            width: 0.8,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: s * 0.24,
              offset: Offset(0, s * 0.03),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(top: s * 0.15, left: s * 0.475, child: tick),
            Positioned(bottom: s * 0.15, left: s * 0.475, child: tick),
            Padding(
              padding: EdgeInsets.only(top: s * 0.02),
              child: Text(
                'K',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: kDisplayFamily,
                  fontSize: s * 0.52,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFFF0ECE4),
                  height: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
