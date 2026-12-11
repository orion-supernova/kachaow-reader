import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/social/account_screen.dart';
import 'package:kachaow_reader/features/social/invite_share.dart';
import 'package:kachaow_reader/features/social/social_auth.dart';
import 'package:kachaow_reader/features/social/social_models.dart';
import 'package:kachaow_reader/features/social/social_providers.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends SocialAuthController {
  @override
  SocialAuthState build() =>
      const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me');
}

void main() {
  testWidgets('Account offers the invite link and its QR code', (tester) async {
    tester.view.physicalSize = const Size(430, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          socialAuthProvider.overrideWith(_FakeAuth.new),
          socialProfileProvider.overrideWith(
            (ref) async => const SocialProfile(
              userId: 'me',
              displayName: 'Me',
              username: 'me.reads',
              setupComplete: true,
              ageConfirmed: true,
              inviteCode: 'abc234defg',
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: buildThemeData(KaTheme.atelier),
          home: const AccountScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(InviteLinkGroup), findsOneWidget);
    expect(find.text('Share invite link'), findsOneWidget);
    expect(find.text('Make a new invite link'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);

    await tester.tap(find.text('Show QR code'));
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Hide QR code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the invite sheet shows the QR code and a share button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showInviteSheet(context, 'abc234defg'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Invite friends'), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Share invite link'), findsOneWidget);
  });
}
