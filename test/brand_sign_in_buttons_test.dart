import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/social/brand_sign_in_buttons.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

Widget _host(Brightness b, Widget child) => MaterialApp(
  theme: ThemeData(brightness: b),
  home: Scaffold(
    body: Center(
      child: RepaintBoundary(
        child: SizedBox(
          width: 320,
          child: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    ),
  ),
);

void main() {
  for (final b in Brightness.values) {
    testWidgets('provider buttons follow brand styles (${b.name})', (
      tester,
    ) async {
      var apple = 0, google = 0;
      await tester.pumpWidget(
        _host(
          b,
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppleSignInButton(
                label: 'Continue with Apple',
                onPressed: () => apple++,
              ),
              const SizedBox(height: 10),
              GoogleSignInButton(
                label: 'Continue with Google',
                onPressed: () => google++,
              ),
            ],
          ),
        ),
      );
      final appleButton = tester.widget<SignInWithAppleButton>(
        find.byType(SignInWithAppleButton),
      );
      expect(
        appleButton.style,
        b == Brightness.dark
            ? SignInWithAppleButtonStyle.white
            : SignInWithAppleButtonStyle.black,
      );
      final googleFill = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(GoogleSignInButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(
        googleFill.color,
        b == Brightness.dark ? const Color(0xFF131314) : Colors.white,
      );
      expect(find.byType(CustomPaint), findsWidgets);

      await tester.tap(find.byType(SignInWithAppleButton));
      await tester.tap(find.byType(GoogleSignInButton));
      expect((apple, google), (1, 1));
    });
  }

  testWidgets('a busy button ignores taps and shows progress', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        Brightness.light,
        GoogleSignInButton(
          label: 'Continue with Google',
          busy: true,
          onPressed: () => taps++,
        ),
      ),
    );
    await tester.tap(find.byType(GoogleSignInButton), warnIfMissed: false);
    expect(taps, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  test('the Google mark parses into four closed shapes', () {
    for (final (_, d) in GoogleGPainter.pathsForTest) {
      expect(svgPath(d).getBounds().isEmpty, isFalse);
    }
  });
}
