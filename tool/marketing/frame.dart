// The marketing frame: a headline + subline over a soft brand background,
// with the captured app screen inside a clean device bezel.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/models/app_settings.dart';

import 'marketing_kit.dart';

const kAccent = Color(0xFFC93030);
const kAccentBright = Color(0xFFE5484D);

class Palette {
  const Palette({
    required this.dark,
    required this.top,
    required this.bottom,
    required this.ink,
    required this.muted,
    required this.glow,
  });
  final bool dark;
  final Color top;
  final Color bottom;
  final Color ink;
  final Color muted;
  final Color glow;

  static const obsidian = Palette(
    dark: true,
    top: Color(0xFF1A1A21),
    bottom: Color(0xFF0B0B0E),
    ink: Color(0xFFF2EEE6),
    muted: Color(0xFFA8A399),
    glow: Color(0x40C93030),
  );
  static const atelier = Palette(
    dark: false,
    top: Color(0xFFFBF7EF),
    bottom: Color(0xFFEDE4D3),
    ink: Color(0xFF1F1B16),
    muted: Color(0xFF5F584E),
    glow: Color(0x26C93030),
  );
  static Palette of(KaThemeId id) =>
      id == KaThemeId.atelier ? atelier : obsidian;
}

/// Headline with the brand's red full stop (as in the app's "Your reading.").
Widget headlineText(
  String text,
  TextStyle style, {
  TextAlign align = TextAlign.center,
}) {
  final endsWithDot = text.endsWith('.');
  return Text.rich(
    TextSpan(
      children: [
        TextSpan(text: endsWithDot ? text.substring(0, text.length - 1) : text),
        if (endsWithDot)
          const TextSpan(
            text: '.',
            style: TextStyle(color: kAccentBright),
          ),
      ],
    ),
    textAlign: align,
    style: style,
  );
}

class MarketingFrame extends StatelessWidget {
  const MarketingFrame({
    super.key,
    required this.device,
    required this.screen,
    required this.palette,
    required this.screenDark,
    required this.headline,
    required this.subline,
    this.locale = 'en',
  });

  final String locale;
  final Device device;
  final ui.Image screen;
  final Palette palette;
  final bool screenDark;
  final String headline;
  final String subline;

  @override
  Widget build(BuildContext context) {
    final w = device.canvas.width;
    final h = device.canvas.height;
    final (
      headSize,
      subSize,
      top,
      gap,
      bottom,
      subWidth,
    ) = switch (device.kind) {
      DeviceKind.iphone => (37.0, 16.5, 0.068 * h, 26.0, 0.032 * h, 0.84 * w),
      DeviceKind.ipad => (54.0, 23.0, 0.055 * h, 40.0, 0.035 * h, 0.66 * w),
      DeviceKind.android => (29.0, 13.5, 0.06 * h, 18.0, 0.03 * h, 0.86 * w),
    };
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: w,
        height: h,
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [palette.top, palette.bottom],
                  ),
                ),
              ),
            ),
            // A soft accent glow behind the device.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, 0.35),
                    radius: 0.75,
                    colors: [palette.glow, palette.glow.withAlpha(0)],
                  ),
                ),
              ),
            ),
            Column(
              children: [
                // Fixed caption block (one-line headline, up to two lines
                // of subline) so the device sits at the same place in
                // every frame.
                SizedBox(
                  height:
                      top +
                      headSize * 1.2 +
                      headSize * 0.32 +
                      subSize * 1.36 * 2 +
                      gap,
                  child: Column(
                    children: [
                      SizedBox(height: top),
                      SizedBox(
                        width: w * 0.9,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: headlineText(
                            headline,
                            TextStyle(
                              fontFamily: kDisplayFamily,
                              fontSize: headSize,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                              letterSpacing: -0.4,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(height: headSize * 0.32),
                      SizedBox(
                        width: subWidth,
                        child: Text(
                          subline,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(
                            fontFamily: kUiFamily,
                            fontSize: subSize,
                            height: 1.36,
                            fontWeight: FontWeight.w500,
                            color: palette.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final aspect = device.screen.width / device.screen.height;
                      var fw = box.maxWidth * 0.9;
                      var fh = fw / aspect;
                      if (fh > box.maxHeight) {
                        fh = box.maxHeight;
                        fw = fh * aspect;
                      }
                      return Center(
                        child: DeviceBezel(
                          device: device,
                          width: fw,
                          screen: screen,
                          screenDark: screenDark,
                          frameOnDark: palette.dark,
                          locale: locale,
                        ),
                      );
                    },
                  ),
                ),
                SizedBox(height: bottom),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// A clean device: dark bezel, rounded screen, status bar, camera cut-out.
/// [width] is the outer width; the screen keeps the device's aspect ratio.
class DeviceBezel extends StatelessWidget {
  const DeviceBezel({
    super.key,
    required this.device,
    required this.width,
    required this.screen,
    required this.screenDark,
    required this.frameOnDark,
    this.locale = 'en',
  });

  final String locale;

  final Device device;
  final double width;
  final ui.Image screen;
  final bool screenDark;
  final bool frameOnDark;

  @override
  Widget build(BuildContext context) {
    final bezelFrac = switch (device.kind) {
      DeviceKind.iphone => 0.026,
      DeviceKind.ipad => 0.022,
      DeviceKind.android => 0.026,
    };
    final b = width * bezelFrac;
    final sw = width - 2 * b;
    final k = sw / device.screen.width; // screen pt → frame units
    final sh = device.screen.height * k;
    final screenRadius = switch (device.kind) {
      DeviceKind.iphone => 62.0 * k,
      DeviceKind.ipad => 18.0 * k,
      DeviceKind.android => 40.0 * k,
    };
    return Container(
      width: width,
      height: sh + 2 * b,
      padding: EdgeInsets.all(b),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0E11),
        borderRadius: BorderRadius.circular(screenRadius + b),
        border: Border.all(
          color: frameOnDark
              ? const Color(0xFF4A4A56)
              : const Color(0xFF2A2A30),
          width: math.max(0.6, b * 0.12),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: frameOnDark ? 0.55 : 0.22),
            blurRadius: width * 0.09,
            offset: Offset(0, width * 0.035),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(screenRadius),
        child: SizedBox(
          width: sw,
          height: sh,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RawImage(
                image: screen,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: device.safe.top * k,
                child: CustomPaint(
                  painter: StatusBarPainter(
                    kind: device.kind,
                    k: k,
                    color: screenDark ? Colors.white : Colors.black,
                    locale: locale,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatusBarPainter extends CustomPainter {
  StatusBarPainter({
    required this.kind,
    required this.k,
    required this.color,
    this.cutout = true,
    this.locale = 'en',
  });
  final bool cutout;
  final String locale;
  final DeviceKind kind;
  final double k;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    // Camera cut-out.
    if (cutout) {
      switch (kind) {
        case DeviceKind.iphone:
          final r = RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(w / 2, (11 + 18.5) * k),
              width: 126 * k,
              height: 37 * k,
            ),
            Radius.circular(18.5 * k),
          );
          canvas.drawRRect(r, Paint()..color = Colors.black);
        case DeviceKind.android:
          canvas.drawCircle(
            Offset(w / 2, 16 * k),
            6.5 * k,
            Paint()..color = Colors.black,
          );
        case DeviceKind.ipad:
          break;
      }
    }
    final (fontSize, cy, leftX, rightX) = switch (kind) {
      DeviceKind.iphone => (17.0, 29.5, 52.0, 52.0),
      DeviceKind.ipad => (13.0, 12.0, 22.0, 22.0),
      DeviceKind.android => (13.0, 16.0, 22.0, 20.0),
    };
    final tp = TextPainter(
      text: TextSpan(
        text: kind == DeviceKind.ipad
            ? (locale == 'tr' ? '9:41  11 Ara Cum' : '9:41  Fri Dec 11')
            : '9:41',
        style: TextStyle(
          fontFamily: kUiFamily,
          fontSize: fontSize * k,
          fontWeight: FontWeight.w600,
          color: color,
          letterSpacing: -0.2 * k,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final tx = kind == DeviceKind.iphone
        ? leftX * k - tp.width / 2 + 10 * k
        : leftX * k;
    tp.paint(canvas, Offset(tx, cy * k - tp.height / 2));

    final p = Paint()..color = color;
    final s = kind == DeviceKind.iphone ? 1.0 : 0.82;
    // Battery (right-most).
    final bw = 25 * k * s, bh = 12 * k * s;
    final bx = w - rightX * k * (kind == DeviceKind.iphone ? 0.62 : 1) - bw;
    final by = cy * k - bh / 2;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(bx, by, bw, bh),
      Radius.circular(3.5 * k * s),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = color.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1 * k,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          bx + 2 * k * s,
          by + 2 * k * s,
          (bw - 4 * k * s) * 0.82,
          bh - 4 * k * s,
        ),
        Radius.circular(2 * k * s),
      ),
      p,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          bx + bw + 1.2 * k * s,
          cy * k - 2 * k * s,
          1.6 * k * s,
          4 * k * s,
        ),
        Radius.circular(1 * k),
      ),
      Paint()..color = color.withValues(alpha: 0.45),
    );
    // Wi-Fi.
    final wx = bx - 13 * k * s;
    final wy = cy * k + 5 * k * s;
    for (var i = 0; i < 3; i++) {
      final r = (4 + i * 4) * k * s;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(wx, wy), radius: r),
        -math.pi * 0.75,
        math.pi * 0.5,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * k * s
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(Offset(wx, wy - 0.5 * k), 1.6 * k * s, p);
    // Cellular bars.
    if (kind != DeviceKind.ipad) {
      var x = wx - 30 * k * s;
      for (var i = 0; i < 4; i++) {
        final bhh = (4 + i * 2.6) * k * s;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, cy * k + 5.5 * k * s - bhh, 3 * k * s, bhh),
            Radius.circular(1 * k),
          ),
          p,
        );
        x += 4.6 * k * s;
      }
    }
  }

  @override
  bool shouldRepaint(covariant StatusBarPainter old) => false;
}

/// Google Play feature graphic (1024×500): icon, name and tagline on the
/// left; the Ka-Chaow focus word with its red pivot and ticks on the right.
class FeatureGraphic extends StatelessWidget {
  const FeatureGraphic({
    super.key,
    required this.icon,
    required this.tagline,
    required this.word,
    required this.pivot,
  });
  final ui.Image icon;
  final String tagline;
  final String word;
  final int pivot;

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFFF2EEE6);
    final wordStyle = const TextStyle(
      fontFamily: kSerifFamily,
      fontSize: 92,
      fontWeight: FontWeight.w500,
      color: ink,
      height: 1,
      decoration: TextDecoration.none,
    );
    // Centre the pivot letter on the tick axis.
    final pre = TextPainter(
      text: TextSpan(text: word.substring(0, pivot), style: wordStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    final piv = TextPainter(
      text: TextSpan(text: word[pivot], style: wordStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    const axisX = 770.0;
    final wordLeft = axisX - pre.width - piv.width / 2;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        width: 1024,
        height: 500,
        child: Stack(
          children: [
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1C1C23), Color(0xFF0B0B0E)],
                  ),
                ),
              ),
            ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.5, 0.1),
                    radius: 0.8,
                    colors: [Color(0x38C93030), Color(0x00C93030)],
                  ),
                ),
              ),
            ),
            // Focus frame: hairlines + red ticks.
            for (final y in [170.0, 330.0])
              Positioned(
                left: 560,
                width: 420,
                top: y,
                height: 1.5,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0x00F2EEE6),
                        Color(0x40F2EEE6),
                        Color(0x00F2EEE6),
                      ],
                    ),
                  ),
                ),
              ),
            for (final y in [150.0, 334.0])
              Positioned(
                left: axisX - 2.5,
                top: y,
                width: 5,
                height: 16,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: kAccentBright,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            Positioned(
              left: wordLeft,
              top: 250 - 50,
              child: Text.rich(
                TextSpan(
                  style: wordStyle,
                  children: [
                    TextSpan(text: word.substring(0, pivot)),
                    TextSpan(
                      text: word[pivot],
                      style: const TextStyle(color: kAccentBright),
                    ),
                    TextSpan(text: word.substring(pivot + 1)),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 72,
              top: 0,
              bottom: 0,
              width: 460,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(26),
                    child: SizedBox(
                      width: 112,
                      height: 112,
                      child: RawImage(
                        image: icon,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                  ),
                  const SizedBox(height: 30),
                  const Text(
                    'Ka-Chaow Reader',
                    style: TextStyle(
                      fontFamily: kDisplayFamily,
                      fontSize: 52,
                      fontWeight: FontWeight.w600,
                      color: ink,
                      height: 1.05,
                      letterSpacing: -0.6,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    tagline,
                    style: const TextStyle(
                      fontFamily: kUiFamily,
                      fontSize: 23,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFB4AEA3),
                      height: 1.3,
                      decoration: TextDecoration.none,
                    ),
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
