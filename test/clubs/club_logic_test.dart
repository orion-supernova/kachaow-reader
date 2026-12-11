import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/features/classics/catalog_models.dart';
import 'package:kachaow_reader/features/clubs/club_book.dart';
import 'package:kachaow_reader/features/clubs/club_links.dart';
import 'package:kachaow_reader/features/clubs/club_models.dart';
import 'package:kachaow_reader/features/clubs/club_nudges.dart';
import 'package:kachaow_reader/features/clubs/club_providers.dart';
import 'package:kachaow_reader/features/clubs/club_widgets.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Book book(
  String id,
  String title,
  String author, {
  int tokens = 1000,
  int at = 0,
  String? language,
}) => Book(
  id: id,
  title: title,
  author: author,
  format: 'epub',
  coverSeed: 0,
  tokenCount: tokens,
  sentenceCount: 1,
  paragraphCount: 1,
  currentToken: at,
  importedAt: DateTime(2026),
  qualityJson: '{}',
  language: language,
);

void main() {
  group('club codes and links', () {
    test('typed codes forgive dashes, spaces and capitals', () {
      expect(normalizeClubCode(' ABCDE-fghij '), 'abcdefghij');
      expect(normalizeClubCode('abc de fgh ij'), 'abcdefghij');
      expect(normalizeClubCode('ab'), isNull);
      expect(normalizeClubCode('abc!defghij'), isNull);
    });

    test('reads the app scheme and the web link, nothing else', () {
      expect(clubCodeFromUri(Uri.parse('kachaow://club/abcde23456')), 'abcde23456');
      expect(
        clubCodeFromUri(
          Uri.parse('https://kachaow-api.walhallaa.com/v1/club/ABCDE23456'),
        ),
        'abcde23456',
      );
      // A pasted link works where a code is asked for.
      expect(
        normalizeClubCode('https://kachaow-api.walhallaa.com/v1/club/abcde23456'),
        'abcde23456',
      );
      expect(clubCodeFromUri(Uri.parse('kachaow://add/abcde23456')), isNull);
      expect(clubCodeFromUri(Uri.parse('https://evil.example/v1/club/abcde23456')), isNull);
    });

    test('formats a code in fives', () {
      expect(formatClubCode('abcdefghij'), 'abcde-fghij');
      expect(formatClubCode('abcdefg'), 'abcde-fg');
    });
  });

  group('finding the club book in the library', () {
    const club = ClubBook(title: 'Kürk Mantolu Madonna', author: 'Sabahattin Ali', key: 'k1');

    test('matches title and author across accents, case and subtitles', () {
      expect(isSameBook(club, title: 'kurk mantolu madonna', author: 'SABAHATTİN ALİ'), isTrue);
      expect(isSameBook(club, title: 'Kürk Mantolu Madonna: Roman', author: 'Ali, Sabahattin'), isTrue);
      expect(isSameBook(club, title: 'Kürk Mantolu Madonna', author: 'Someone Else'), isFalse);
      expect(isSameBook(club, title: 'İçimizdeki Şeytan', author: 'Sabahattin Ali'), isFalse);
      // Unknown author on either side: the title decides.
      expect(isSameBook(club, title: 'Kürk Mantolu Madonna', author: ''), isTrue);
    });

    test('a copy linked by hand wins over a title match', () {
      final books = [
        book('a', 'Kürk Mantolu Madonna', 'Sabahattin Ali'),
        book('b', 'My scan', ''),
      ];
      expect(findClubBook(club, books)?.id, 'a');
      expect(findClubBook(club, books, linkedId: 'b')?.id, 'b');
      expect(findClubBook(club, books, linkedId: 'gone')?.id, 'a');
      expect(findClubBook(club, const []), isNull);
    });

    test('progress uses the furthest place reached', () {
      final b = book('a', 'T', 'A', tokens: 200, at: 49);
      expect(progressPctOf(b), 25);
      expect(progressPctOf(b, reachToken: 150), 75);
      expect(progressPctOf(book('e', 'T', 'A', tokens: 0)), 0);
    });

    test('links remember the book per club book only', () async {
      SharedPreferences.setMockInitialValues({});
      final links = ClubBookLinks(await SharedPreferences.getInstance());
      await links.link('club1', 'key1', 'bookA');
      expect(links.bookFor('club1', 'key1'), 'bookA');
      // A new club book: the old link no longer applies.
      expect(links.bookFor('club1', 'key2'), isNull);
      await links.forget('club1');
      expect(links.bookFor('club1', 'key1'), isNull);
    });
  });

  group('getting the book', () {
    test('a bundled starter book is recognised, with or without a source', () {
      final fromLibrary = clubBookFrom(
        book('s', 'Kaşağı ve Başka Hikâyeler', 'Ömer Seyfettin', language: 'tr'),
      );
      expect(fromLibrary.source, 'starter:seyfettin-kasagi');
      expect(fromLibrary.language, 'tr');
      expect(ClubBookSource.of(fromLibrary), isA<StarterSource>());
      expect(
        ClubBookSource.of(
          const ClubBook(title: 'Children’s Stories', author: 'Oscar Wilde'),
        ),
        isA<StarterSource>(),
      );
    });

    test('a free classic with a catalog source downloads directly', () {
      final source = ClubBookSource.of(
        const ClubBook(
          title: 'Moby-Dick',
          author: 'Herman Melville',
          source: 'gutenberg:2701',
          language: 'en',
        ),
      );
      expect(source, isA<CatalogSourceRef>());
      final ref = source as CatalogSourceRef;
      expect(ref.book.source, CatalogSource.gutenberg);
      expect(ref.book.key, '2701');
    });

    test('anything else is the member’s own copy, and a search hit must really match', () {
      const club = ClubBook(title: 'Moby-Dick', author: 'Herman Melville');
      expect(ClubBookSource.of(club), isA<UnknownSource>());
      const hits = [
        CatalogBook(
          source: CatalogSource.gutenberg,
          key: '1',
          title: 'Moby Dick Retold',
          author: 'Someone',
          language: CatalogLanguage.english,
        ),
        CatalogBook(
          source: CatalogSource.gutenberg,
          key: '2701',
          title: 'Moby-Dick; or, The Whale',
          author: 'Melville, Herman',
          language: CatalogLanguage.english,
        ),
      ];
      expect(pickCatalogMatch(club, hits)?.key, '2701');
      expect(pickCatalogMatch(club, hits.take(1).toList()), isNull);
    });
  });

  group('models', () {
    test('parses a page leniently and threads replies under their post', () {
      final page = ClubPage.fromJson({
        'club': {
          'id': 'c1',
          'name': 'Pazar',
          'inviteCode': 'abcde23456',
          'memberCount': 2,
          'book': {'title': 'T', 'author': 'A', 'key': 'k'},
        },
        'me': {'userId': 'u1', 'role': 'moderator', 'progressPct': 12.5},
        'members': [
          {'userId': 'u1', 'displayName': 'Me', 'username': 'me', 'role': 'moderator', 'me': true},
        ],
        'posts': [
          {'id': 'p1', 'body': 'Hi', 'positionPct': 3, 'createdAt': 0},
          {'id': 'p2', 'parentId': 'p1', 'body': 'Hello', 'positionPct': 5, 'createdAt': 1},
          {'id': 'p3', 'parentId': 'missing', 'body': 'Orphan', 'positionPct': 6, 'createdAt': 2},
        ],
        'ahead': [
          {'chapterIndex': 8, 'fromPct': 70, 'toPct': 72, 'count': 2},
        ],
        'aheadTotal': 2,
        'visibleUpTo': 13,
      });
      expect(page.me.role.canManage, isTrue);
      expect(page.club.book?.key, 'k');
      final threads = threadsOf(page.posts);
      expect(threads.map((t) => t.post.id), ['p1', 'p3']);
      expect(threads.first.replies.single.id, 'p2');
      expect(page.ahead.single.chapterIndex, 8);
      expect(page.aheadTotal, 2);
    });

    test('sums unread posts across clubs', () {
      final snap = ClubsSnapshot.fromJson({
        'clubs': [
          {'id': 'a', 'name': 'A', 'role': 'owner', 'unread': 2},
          {'id': 'b', 'name': 'B', 'role': 'member', 'unread': 3},
        ],
        'clubCap': 2,
      });
      expect(snap.unread, 5);
      expect(snap.atCap, isTrue);
    });
  });

  group('labels', () {
    test('percentages follow the language', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final tr = lookupAppLocalizations(const Locale('tr'));
      expect(pctLabel(en, 42.34), '42%');
      expect(pctLabel(tr, 42.34), '%42');
      expect(pctLabel(en, 0.5), '0.5%');
      expect(pctLabel(tr, 0.5), '%0,5');
      const group = AheadGroup(fromPct: 70, toPct: 72, count: 2, chapterIndex: 8);
      expect(aheadPlaceLabel(en, group), 'Chapter 9');
      expect(aheadPlaceLabel(tr, group), '9. bölüm');
      expect(
        aheadPlaceLabel(en, const AheadGroup(fromPct: 55, toPct: 58, count: 1)),
        'Around 55%',
      );
    });
  });

  group('progress sync', () {
    test('throttle rules', () {
      var now = DateTime(2026, 12, 11, 12);
      final gate = ClubSendGate(now: () => now);
      expect(gate.shouldSend('c', 10), isTrue);
      gate.sent('c', 10);
      expect(gate.shouldSend('c', 10.05), isFalse); // unchanged
      expect(gate.shouldSend('c', 20), isFalse); // too soon
      expect(gate.shouldSend('c', 100, finished: true), isTrue);
      expect(gate.shouldSend('other', 20), isTrue);
      now = now.add(const Duration(minutes: 1));
      expect(gate.shouldSend('c', 20), isTrue);
    });
  });

  group('nudges', () {
    final now = DateTime(2026, 12, 11, 20);
    test('only with unread posts, when on, at most about once a day', () {
      expect(shouldScheduleClubNudge(enabled: true, unread: 2, now: now), isTrue);
      expect(shouldScheduleClubNudge(enabled: false, unread: 2, now: now), isFalse);
      expect(shouldScheduleClubNudge(enabled: true, unread: 0, now: now), isFalse);
      expect(
        shouldScheduleClubNudge(
          enabled: true,
          unread: 2,
          now: now,
          lastFiredAt: now.subtract(const Duration(hours: 5)),
        ),
        isFalse,
      );
      expect(
        shouldScheduleClubNudge(
          enabled: true,
          unread: 2,
          now: now,
          lastFiredAt: now.subtract(const Duration(hours: 21)),
        ),
        isTrue,
      );
    });
  });
}
