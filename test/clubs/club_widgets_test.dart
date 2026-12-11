import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/clubs/club_api.dart';
import 'package:kachaow_reader/features/clubs/club_discussion.dart';
import 'package:kachaow_reader/features/clubs/club_invite.dart';
import 'package:kachaow_reader/features/clubs/club_models.dart';
import 'package:kachaow_reader/features/clubs/club_providers.dart';
import 'package:kachaow_reader/features/clubs/clubs_section.dart';
import 'package:kachaow_reader/features/social/convex_client.dart';
import 'package:kachaow_reader/features/social/invite_links.dart';
import 'package:kachaow_reader/features/social/social_auth.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuth extends SocialAuthController {
  @override
  SocialAuthState build() =>
      const SocialAuthState(SocialAuthStatus.signedIn, userId: 'me');
}

/// Records calls; answers what each test sets up.
class _FakeClubApi implements ClubApi {
  final calls = <String>[];
  ClubBook? createdBook;
  Object? createError;
  Object? joinError;
  ClubPreview? previewResult;

  @override
  Future<({String clubId, String inviteCode})> create({
    required String name,
    ClubBook? book,
  }) async {
    calls.add('create:$name');
    createdBook = book;
    if (createError != null) throw createError!;
    return (clubId: 'c1', inviteCode: 'abcde23456');
  }

  @override
  Future<ClubPreview?> preview(String code) async {
    calls.add('preview:$code');
    return previewResult;
  }

  @override
  Future<String> join(String code) async {
    calls.add('join:$code');
    if (joinError != null) throw joinError!;
    return 'c1';
  }

  @override
  Future<ClubsSnapshot?> mine() async => ClubsSnapshot.fromJson(const {});

  // The club page the app lands on after create/join: keep it simple.
  @override
  Future<ClubPage?> page(String clubId, {double? revealUpTo}) =>
      Completer<ClubPage?>().future;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

ConvexException _appError(String code) =>
    ConvexException(ConvexErrorKind.app, code, code: code);

Book _book(String id, String title, String author, {DateTime? opened}) => Book(
  id: id,
  title: title,
  author: author,
  format: 'epub',
  coverSeed: 0,
  tokenCount: 1000,
  sentenceCount: 1,
  paragraphCount: 1,
  currentToken: 0,
  importedAt: DateTime(2026),
  qualityJson: '{}',
  lastOpenedAt: opened,
);

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget home, {
  required _FakeClubApi api,
  List<Book> books = const [],
  ClubsSnapshot? clubs,
}) async {
  tester.view.physicalSize = const Size(430, 1200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      socialAuthProvider.overrideWith(_FakeAuth.new),
      clubApiProvider.overrideWithValue(api),
      booksProvider.overrideWith((ref) => Stream.value(books)),
      clubsProvider.overrideWith((ref) async => clubs),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.atelier),
        home: Scaffold(body: home),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  return container;
}

/// Lets toasts and sheet animations finish, then unmounts.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('Friends tab: no clubs yet invites you to start or join one', (
    tester,
  ) async {
    await _pump(
      tester,
      const SingleChildScrollView(child: ClubsSection()),
      api: _FakeClubApi(),
      clubs: ClubsSnapshot.fromJson(const {'clubs': []}),
    );
    expect(find.text('BOOK CLUBS'), findsOneWidget);
    expect(find.text('Read together'), findsOneWidget);
    expect(find.text('Start a club'), findsOneWidget);
    expect(find.text('Join with a code'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Friends tab lists clubs with their unread count', (
    tester,
  ) async {
    await _pump(
      tester,
      const SingleChildScrollView(child: ClubsSection()),
      api: _FakeClubApi(),
      clubs: ClubsSnapshot.fromJson(const {
        'clubs': [
          {
            'id': 'c1',
            'name': 'Sunday Readers',
            'role': 'owner',
            'memberCount': 4,
            'unread': 3,
            'book': {'title': 'Moby-Dick', 'author': 'Herman Melville', 'key': 'k'},
          },
        ],
      }),
    );
    expect(find.text('Sunday Readers'), findsOneWidget);
    expect(find.textContaining('Moby-Dick'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('3 new posts')), findsOneWidget);
  });

  testWidgets('create: names the club and shares the last opened book', (
    tester,
  ) async {
    final api = _FakeClubApi();
    await _pump(
      tester,
      const CreateClubSheet(),
      api: api,
      books: [
        _book('old', 'Old Book', 'Someone', opened: DateTime(2026, 1, 1)),
        _book('now', 'Moby-Dick', 'Herman Melville', opened: DateTime(2026, 12, 1)),
      ],
    );
    // The book you read last is picked for you.
    expect(find.text('Moby-Dick'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '  Sunday Readers ');
    await tester.pump();
    await tester.tap(find.text('Create club'));
    await tester.pump();
    expect(api.calls, contains('create:Sunday Readers'));
    expect(api.createdBook?.title, 'Moby-Dick');
    expect(api.createdBook?.author, 'Herman Melville');
    await _settle(tester);
  });

  testWidgets('create: hitting the club limit says so plainly', (
    tester,
  ) async {
    final api = _FakeClubApi()..createError = _appError('club_limit');
    await _pump(tester, const CreateClubSheet(), api: api);
    // With an empty library the sheet points to the free classics.
    expect(find.text('Browse Free classics'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Sunday Readers');
    await tester.pump();
    await tester.tap(find.text('Create club'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text(
        "You're in as many clubs as you can be. Leave one to join another.",
      ),
      findsOneWidget,
    );
    // Still on the sheet, ready to try again.
    expect(find.text('Create club'), findsOneWidget);
    await _settle(tester);
  });

  testWidgets('join via link: the invite opens a preview, then joins', (
    tester,
  ) async {
    final links = StreamController<Uri>();
    addTearDown(links.close);
    final api = _FakeClubApi()
      ..previewResult = ClubPreview.fromJson(const {
        'clubId': 'c1',
        'name': 'Sunday Readers',
        'memberCount': 4,
        'startedBy': 'Elif',
        'book': {'title': 'Moby-Dick', 'author': 'Herman Melville'},
      });
    final container = await _pump(
      tester,
      InviteLinkListener(
        links: links.stream,
        child: const PendingClubInviteHandler(child: SizedBox.expand()),
      ),
      api: api,
    );
    links.add(Uri.parse('kachaow://club/ABCDE23456'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(api.calls, contains('preview:abcde23456'));
    expect(container.read(pendingClubInviteProvider), isNull);
    expect(find.text('Sunday Readers'), findsOneWidget);
    expect(find.textContaining('Started by Elif'), findsOneWidget);
    await tester.tap(find.text('Join club'));
    await tester.pump();
    expect(api.calls, contains('join:abcde23456'));
    await _settle(tester);
  });

  testWidgets('join: a full club explains instead of offering to join', (
    tester,
  ) async {
    final api = _FakeClubApi()
      ..previewResult = ClubPreview.fromJson(const {
        'clubId': 'c1',
        'name': 'Sunday Readers',
        'memberCount': 30,
        'memberCap': 30,
        'full': true,
      });
    await _pump(tester, const JoinClubSheet(code: 'abcde23456'), api: api);
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text('This club is full. A club can have up to 30 members.'),
      findsOneWidget,
    );
    expect(find.text('Join club'), findsNothing);
  });

  testWidgets('spoiler cover: hides what is ahead until you choose to see it', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      const Padding(
        padding: EdgeInsets.all(16),
        child: AheadCover(
          clubId: 'c1',
          group: AheadGroup(fromPct: 70, toPct: 72.5, count: 2, chapterIndex: 8),
        ),
      ),
      api: _FakeClubApi(),
    );
    // Only a count and a chapter number: no text, names or titles.
    expect(find.text('2 posts further ahead'), findsOneWidget);
    expect(find.text('Chapter 9'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        RegExp('2 posts further ahead, Chapter 9. Hidden until you get there.'),
      ),
      findsOneWidget,
    );

    // Backing out keeps them hidden.
    await tester.tap(find.text('Show anyway'));
    await tester.pumpAndSettle();
    expect(find.text('Show posts further ahead?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(clubRevealProvider('c1')), isNull);

    // Confirming asks the server for posts up to there.
    await tester.tap(find.text('Show anyway'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show them'));
    await tester.pumpAndSettle();
    expect(container.read(clubRevealProvider('c1')), 72.5);
  });
}
