import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Sign-in buttons that follow each provider's own design rules, not the
/// app's button style (App Review guideline 4.8 / Apple HIG "Sign in with
/// Apple", and Google's "Sign in with Google" branding guidelines).
///
/// Apple: Apple's own button (black on light themes, white on dark).
/// Google: white with a #747775 border on light themes, #131314 with a
/// #8E918F border on dark, the four-colour "G", Roboto Medium 14/20,
/// 12 px before the logo and 10 px between logo and text.

const double kBrandButtonHeight = 50;
const double kBrandButtonRadius = 12;

class AppleSignInButton extends StatelessWidget {
  const AppleSignInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return _Busy(
      busy: busy,
      dark: !dark,
      child: SignInWithAppleButton(
        text: label,
        height: kBrandButtonHeight,
        borderRadius: const BorderRadius.all(
          Radius.circular(kBrandButtonRadius),
        ),
        style: dark
            ? SignInWithAppleButtonStyle.white
            : SignInWithAppleButtonStyle.black,
        onPressed: onPressed ?? () {},
      ),
    );
  }
}

class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fill = dark ? const Color(0xFF131314) : Colors.white;
    final stroke = dark ? const Color(0xFF8E918F) : const Color(0xFF747775);
    final ink = dark ? const Color(0xFFE3E3E3) : const Color(0xFF1F1F1F);
    return _Busy(
      busy: busy,
      dark: dark,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: fill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kBrandButtonRadius),
            side: BorderSide(color: stroke),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kBrandButtonHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CustomPaint(painter: GoogleGPainter()),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: 'Roboto',
                          fontFamilyFallback: const [
                            '.SF Pro Text',
                            'Helvetica Neue',
                          ],
                          fontWeight: FontWeight.w500,
                          fontSize: 16,
                          height: 1.25,
                          color: ink,
                          decoration: TextDecoration.none,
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
    );
  }
}

/// Keeps the provider's button untouched while a sign-in runs: it stays in
/// place, ignores taps and shows a small spinner over it.
class _Busy extends StatelessWidget {
  const _Busy({required this.busy, required this.dark, required this.child});

  final bool busy;
  final bool dark;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!busy) return child;
    return Stack(
      alignment: Alignment.centerRight,
      children: [
        IgnorePointer(child: child),
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator.adaptive(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation(
                dark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Google's four-colour "G", drawn from the official 48×48 mark.
class GoogleGPainter extends CustomPainter {
  const GoogleGPainter();

  @visibleForTesting
  static List<(int, String)> get pathsForTest => _paths;

  static const _paths = <(int, String)>[
    (
      0xFFEA4335,
      'M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z',
    ),
    (
      0xFF4285F4,
      'M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z',
    ),
    (
      0xFFFBBC05,
      'M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z',
    ),
    (
      0xFF34A853,
      'M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z',
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    for (final (color, d) in _paths) {
      canvas.drawPath(svgPath(d), Paint()..color = Color(color));
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A minimal SVG path parser (M L H V C S Z, absolute and relative), enough
/// for the Google mark.
Path svgPath(String d) {
  final tokens = RegExp(
    r'[MmLlHhVvCcSsZz]|-?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?',
  ).allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var cmd = 'M';
  double x = 0, y = 0, sx = 0, sy = 0;
  double? cx2, cy2; // last cubic control point, for S
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        x = (rel ? x : 0) + n();
        y = (rel ? y : 0) + n();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        cmd = rel ? 'l' : 'L';
        cx2 = null;
      case 'L':
        x = (rel ? x : 0) + n();
        y = (rel ? y : 0) + n();
        path.lineTo(x, y);
        cx2 = null;
      case 'H':
        x = (rel ? x : 0) + n();
        path.lineTo(x, y);
        cx2 = null;
      case 'V':
        y = (rel ? y : 0) + n();
        path.lineTo(x, y);
        cx2 = null;
      case 'C':
        final bx = rel ? x : 0.0, by = rel ? y : 0.0;
        final x1 = bx + n(), y1 = by + n();
        final x2 = bx + n(), y2 = by + n();
        x = bx + n();
        y = by + n();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx2 = x2;
        cy2 = y2;
      case 'S':
        final bx = rel ? x : 0.0, by = rel ? y : 0.0;
        final x1 = cx2 == null ? x : 2 * x - cx2;
        final y1 = cy2 == null ? y : 2 * y - cy2;
        final x2 = bx + n(), y2 = by + n();
        x = bx + n();
        y = by + n();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx2 = x2;
        cy2 = y2;
      case 'Z':
        path.close();
        x = sx;
        y = sy;
        cx2 = null;
    }
  }
  return path;
}
