import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/db/app_database.dart';
import 'package:kachaow_reader/data/repositories/stats_repository.dart';
import 'package:kachaow_reader/features/home_widget/home_widget_channel.dart';
import 'package:kachaow_reader/features/home_widget/home_widget_link.dart';
import 'package:kachaow_reader/features/home_widget/home_widget_snapshot.dart';
import 'package:kachaow_reader/features/home_widget/home_widget_sync.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';

Book _book({
  String id = 'b1',
  String title = 'The Dispossessed',
  int current = 500,
  int tokens = 1001,
  DateTime? lastOpened,
  String? cover,
}) => Book(
  id: id,
  title: title,
  author: 'Ursula K. Le Guin',
  format: 'epub',
  coverPath: cover,
  coverSeed: 3,
  tokenCount: tokens,
  sentenceCount: 10,
  paragraphCount: 5,
  currentToken: current,
  importedAt: DateTime(2026, 5, 1),
  lastOpenedAt: lastOpened,
  qualityJson: '{}',
);

DayTotal _day(DateTime d, int seconds) => DayTotal(
  dayKey: StatsRepository.dayKeyOf(d),
  seconds: seconds,
  words: 0,
);

final _labels = HomeWidgetLabels(
  continueLabel: 'Continue',
  emptyTitle: 'Nothing open yet',
  emptyBody: 'Open a book',
  openLibrary: 'Library',
  minuteUnit: 'min',
  goalMet: 'Goal met',
  noStreak: 'No streak',
  streakDays: (n) => '$n-day streak',
);

HomeWidgetSnapshot _build({
  List<DayTotal> totals = const [],
  List<Book> books = const [],
  DateTime? now,
  int goal = 20,
}) => HomeWidgetSnapshot.build(
  totals: totals,
  goalMinutes: goal,
  books: books,
  now: now ?? DateTime(2026, 12, 11, 15, 30),
  labels: _labels,
  coverPathOf: (b) => b.coverPath == null ? null : '/covers/${b.coverPath}',
);

void main() {
  final now = DateTime(2026, 12, 11, 15, 30);
  final today = DateTime(2026, 12, 11);
  DateTime ago(int n) => DateTime(2026, 12, 11 - n);

  group('days', () {
    test('today carries minutes and streak; later days roll over', () {
      final s = _build(
        totals: [
          _day(today, 12 * 60 + 30),
          _day(ago(1), 600),
          _day(ago(2), 600),
        ],
        now: now,
      );
      expect(s.days.map((d) => d.dayKey), [
        '2026-12-11',
        '2026-12-12',
        '2026-12-13',
      ]);
      expect(s.days[0].minutes, 12);
      expect(s.days[0].streak, 3);
      // Read today: the streak survives midnight, the ring empties.
      expect(s.days[1].minutes, 0);
      expect(s.days[1].streak, 3);
      // Nothing read tomorrow either: gone the day after.
      expect(s.days[2].minutes, 0);
      expect(s.days[2].streak, 0);
    });

    test('a streak not yet extended today ends at midnight', () {
      final s = _build(totals: [_day(ago(1), 600), _day(ago(2), 600)]);
      // Today still shows it: there's time to read before midnight.
      expect(s.days[0].streak, 2);
      expect(s.days[0].minutes, 0);
      expect(s.days[1].streak, 0);
    });

    test('under a minute today does not carry the streak over', () {
      final s = _build(totals: [_day(today, 59), _day(ago(1), 600)]);
      expect(s.days[0].streak, 1);
      expect(s.days[1].streak, 0);
    });

    test('rolls over month and year ends by calendar day', () {
      final s = _build(now: DateTime(2026, 12, 31, 23, 59));
      expect(s.days.map((d) => d.dayKey), [
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
      ]);
    });

    test('empty log: zero everywhere', () {
      final s = _build();
      expect(s.days.every((d) => d.minutes == 0 && d.streak == 0), isTrue);
    });
  });

  group('book', () {
    test('picks the most recently opened unfinished book', () {
      final s = _build(
        books: [
          _book(id: 'old', lastOpened: DateTime(2026, 12, 1)),
          _book(id: 'new', lastOpened: DateTime(2026, 12, 10), cover: 'c.jpg'),
          _book(
            id: 'done',
            current: 1000,
            lastOpened: DateTime(2026, 12, 11),
          ),
          _book(id: 'never'),
        ],
      );
      expect(s.book?.id, 'new');
      expect(s.book?.progress, closeTo(0.5, 1e-9));
      expect(s.book?.coverPath, '/covers/c.jpg');
    });

    test('none opened yet: no book', () {
      expect(_build(books: [_book()]).book, isNull);
    });

    test('tiny books never divide by zero', () {
      final s = _build(
        books: [_book(tokens: 1, current: 0, lastOpened: today)],
      );
      expect(s.book?.progress, 0);
    });
  });

  group('json', () {
    test('has the shape the native widgets read', () {
      final s = _build(
        totals: [_day(today, 25 * 60)],
        books: [_book(current: 333, lastOpened: today)],
        goal: 20,
      );
      final json = jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>;
      expect(json['v'], HomeWidgetSnapshot.version);
      expect(json['goalMinutes'], 20);
      final days = json['days'] as List;
      expect(days.first, {
        'day': '2026-12-11',
        'minutes': 25,
        'streak': 1,
        'streakLabel': '1-day streak',
      });
      expect((days.last as Map)['streakLabel'], 'No streak');
      final book = json['book'] as Map;
      expect(book['id'], 'b1');
      expect(book['title'], 'The Dispossessed');
      expect(book['author'], 'Ursula K. Le Guin');
      // Whole percent only.
      expect(book['progress'], 0.33);
      expect(book['coverPath'], isNull);
      expect(json['labels'], {
        'continue': 'Continue',
        'emptyTitle': 'Nothing open yet',
        'emptyBody': 'Open a book',
        'openLibrary': 'Library',
        'minuteUnit': 'min',
        'goalMet': 'Goal met',
      });
    });

    test('no book encodes as null', () {
      expect(_build().toJson()['book'], isNull);
    });
  });

  group('labels', () {
    for (final code in ['en', 'tr']) {
      test('every label is translated ($code)', () async {
        final l10n = await AppLocalizations.delegate.load(Locale(code));
        final labels = homeWidgetLabels(l10n);
        for (final v in labels.toJson().values) {
          expect(v, isA<String>());
          expect(v as String, isNotEmpty);
        }
        expect(labels.streakLabel(4), contains('4'));
        expect(labels.streakLabel(0), l10n.widgetNoStreak);
      });
    }
  });

  group('link', () {
    test('parses book and library links', () {
      expect(
        HomeWidgetLink.parse('kachaow://widget/book?id=abc-123'),
        const HomeWidgetLink.book('abc-123'),
      );
      expect(
        HomeWidgetLink.parse('kachaow://widget/library'),
        const HomeWidgetLink.library(),
      );
      // A book link that lost its id still opens the app usefully.
      expect(
        HomeWidgetLink.parse('kachaow://widget/book'),
        const HomeWidgetLink.library(),
      );
    });

    test('ignores everything else', () {
      expect(HomeWidgetLink.parse('https://widget/book?id=x'), isNull);
      expect(HomeWidgetLink.parse('kachaow://other/book?id=x'), isNull);
      expect(HomeWidgetLink.parse('file:///tmp/book.epub'), isNull);
    });
  });

  group('channel', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('kachaow/home_widget');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('sends the snapshot and drains links', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          'update' => true,
          'takePendingLink' => 'kachaow://widget/book?id=b1',
          _ => null,
        };
      });
      final c = HomeWidgetChannel();
      final s = _build(books: [_book(lastOpened: today, cover: 'c.jpg')]);
      expect(await c.update(s), isTrue);
      final args = calls.single.arguments as Map;
      expect(args['bookId'], 'b1');
      expect(args['coverPath'], '/covers/c.jpg');
      expect(jsonDecode(args['json'] as String), s.toJson());
      expect(await c.takePendingLink(), const HomeWidgetLink.book('b1'));
      c.dispose();
    });

    test('no native side: quietly does nothing', () async {
      final c = HomeWidgetChannel();
      expect(await c.update(_build()), isFalse);
      expect(await c.takePendingLink(), isNull);
      c.dispose();
    });
  });
}
