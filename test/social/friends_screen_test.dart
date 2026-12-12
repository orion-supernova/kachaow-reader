import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/core/ui/ka_ui.dart';
import 'package:kachaow_reader/features/social/friends_screen.dart';
import 'package:kachaow_reader/features/social/social_auth.dart';
import 'package:kachaow_reader/features/social/social_models.dart';
import 'package:kachaow_reader/features/social/social_providers.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends SocialAuthController {
  _FakeAuth(this.initial);
  final SocialAuthState initial;
  @override
  SocialAuthState build() => initial;
}

const _elif = SocialPerson(userId: 'u1', displayName: 'Elif', username: 'elif');
const _emre = SocialPerson(userId: 'u2', displayName: 'Emre', username: 'emre');
const _lina = SocialPerson(userId: 'u3', displayName: 'Lina', username: 'lina');

Future<void> _pump(
  WidgetTester tester, {
  required SocialAuthState auth,
  SocialProfile? profile,
  ActivityFeed? feed,
  FriendsSnapshot? friends,
  Locale? locale,
}) async {
  tester.view.physicalSize = const Size(430, 1400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        socialAuthProvider.overrideWith(() => _FakeAuth(auth)),
        socialProfileProvider.overrideWith((ref) async => profile),
        activityFeedProvider.overrideWith((ref) async => feed),
        friendsProvider.overrideWith((ref) async => friends),
      ],
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        home: const FriendsScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('signed out: explains, and offers Sign in with Apple on iOS', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pump(
      tester,
      auth: const SocialAuthState(SocialAuthStatus.signedOut),
    );
    expect(find.text('Friends'), findsWidgets);
    expect(find.text('Continue with Apple'), findsOneWidget);
    // Google needs its client id, which tests don't set.
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.textContaining('An account is optional'), findsOneWidget);
    expect(tester.takeException(), isNull);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('ready: Now, Earlier today, requests and the share switch', (
    tester,
  ) async {
    await _pump(
      tester,
      auth: const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me'),
      profile: const SocialProfile(
        userId: 'me',
        displayName: 'Me',
        username: 'me.reads',
        setupComplete: true,
        ageConfirmed: true,
        inviteCode: 'abc234defg',
      ),
      friends: const FriendsSnapshot(
        friends: [
          FriendEntry(person: _elif),
          FriendEntry(person: _emre),
        ],
        incoming: [_lina],
      ),
      feed: ActivityFeed(
        now: [
          FeedItem(
            friend: _elif,
            state: ActivityState.reading,
            bookTitle: 'Kürk Mantolu Madonna',
            bookAuthor: 'Sabahattin Ali',
            live: true,
            lastBeatAt: DateTime.now(),
            minutes: 3,
          ),
        ],
        earlier: [
          FeedItem(
            friend: _emre,
            state: ActivityState.reading,
            bookTitle: 'Moby-Dick',
            bookAuthor: 'Herman Melville',
            live: false,
            lastBeatAt: DateTime.now().subtract(const Duration(hours: 2)),
            minutes: 25,
          ),
        ],
      ),
    );
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Earlier today'), findsOneWidget);
    expect(find.text('Elif'), findsOneWidget);
    expect(find.textContaining('Reading now'), findsOneWidget);
    expect(find.textContaining('Read 25 min'), findsOneWidget);
    expect(find.text('2h'), findsOneWidget);
    expect(find.text('Lina'), findsOneWidget); // the request
    expect(find.text('Share my activity'), findsOneWidget);
    expect(find.byType(KaSwitch), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Turkish copy, and the quiet empty state', (tester) async {
    await _pump(
      tester,
      locale: const Locale('tr'),
      auth: const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me'),
      profile: const SocialProfile(
        userId: 'me',
        displayName: 'Ben',
        username: 'ben',
        setupComplete: true,
        ageConfirmed: true,
      ),
      friends: const FriendsSnapshot(friends: [FriendEntry(person: _elif)]),
      feed: const ActivityFeed(),
    );
    expect(find.text('Arkadaşlar'), findsWidgets);
    expect(find.text('Şimdilik sessiz'), findsOneWidget);
    expect(find.text('Etkinliğimi paylaş'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed in without a profile: asks to finish setup', (
    tester,
  ) async {
    await _pump(
      tester,
      auth: const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me'),
      profile: const SocialProfile(userId: 'me'),
    );
    expect(find.text('Set up my profile'), findsOneWidget);
  });
}
