import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/features/social/profile_setup_screen.dart';
import 'package:kachaow_reader/features/social/social_api.dart';
import 'package:kachaow_reader/features/social/social_auth.dart';
import 'package:kachaow_reader/features/social/social_models.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends SocialAuthController {
  @override
  SocialAuthState build() =>
      const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me');
}

class _FakeApi extends SocialApi {
  _FakeApi(super.auth);

  final checked = <String>[];
  Map<String, Object?>? saved;

  @override
  Future<List<String>> suggestUsernames(String displayName) async => [
    'elif.reads',
    'elif_reads',
  ];

  @override
  Future<UsernameAvailability> checkUsername(
    String username, {
    String? deviceId,
  }) async {
    checked.add(username);
    return UsernameAvailability(
      username == 'taken' ? UsernameStatus.taken : UsernameStatus.available,
    );
  }

  @override
  Future<void> completeSetup({
    required String displayName,
    required String username,
    required bool shareActivity,
  }) async {
    saved = {
      'displayName': displayName,
      'username': username,
      'shareActivity': shareActivity,
    };
  }
}

void main() {
  testWidgets(
    'setup: suggestion prefilled, sharing shown on, age gate required',
    (tester) async {
      tester.view.physicalSize = const Size(430, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      late _FakeApi api;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPrefsProvider.overrideWithValue(prefs),
            socialAuthProvider.overrideWith(_FakeAuth.new),
            socialApiProvider.overrideWith((ref) {
              return api = _FakeApi(ref.read(socialAuthProvider.notifier));
            }),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildThemeData(KaTheme.atelier),
            home: const ProfileSetupScreen(
              profile: SocialProfile(userId: 'me', suggestedName: 'Elif'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();

      // Name prefilled from the provider, the best handle filled in and
      // checked after the debounce.
      expect(find.text('Elif'), findsOneWidget);
      expect(find.text('elif.reads'), findsOneWidget);
      expect(find.text('@elif_reads'), findsOneWidget);
      expect(api.checked, contains('elif.reads'));
      expect(find.text('Available'), findsOneWidget);

      // "Share my activity" is a visible choice, already on.
      expect(find.text('Share my activity'), findsOneWidget);
      expect(
        find.text(
          "Friends can see the book you're reading now. Only friends you accept.",
        ),
        findsOneWidget,
      );
      final switches = tester.widgetList<KaSwitch>(find.byType(KaSwitch));
      expect(switches.first.value, isTrue);
      expect(switches.last.value, isFalse); // 16+ not confirmed yet

      // Done is disabled until the age is confirmed.
      KaButton done() =>
          tester.widget<KaButton>(find.widgetWithText(KaButton, 'Done'));
      expect(done().onPressed, isNull);
      await tester.tap(find.text("I'm 16 or older"));
      await tester.pump();
      expect(done().onPressed, isNotNull);

      // Turning sharing off is respected.
      await tester.tap(find.text('Share my activity'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pump();
      expect(api.saved, {
        'displayName': 'Elif',
        'username': 'elif.reads',
        'shareActivity': false,
      });
      await tester.pump(const Duration(seconds: 1));
    },
  );

  testWidgets('a taken name blocks saving', (tester) async {
    tester.view.physicalSize = const Size(430, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          socialAuthProvider.overrideWith(_FakeAuth.new),
          socialApiProvider.overrideWith(
            (ref) => _FakeApi(ref.read(socialAuthProvider.notifier)),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.obsidian),
          home: const ProfileSetupScreen(
            profile: SocialProfile(
              userId: 'me',
              suggestedName: 'Pat',
              ageConfirmed: true,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(TextField).last, 'taken');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Already taken'), findsOneWidget);
    expect(
      tester.widget<KaButton>(find.widgetWithText(KaButton, 'Done')).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField).last, 'a..b');
    await tester.pump();
    expect(find.text('Use one dot at a time.'), findsOneWidget);
  });
}
