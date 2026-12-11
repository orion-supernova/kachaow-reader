import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/classics/catalog_models.dart';
import 'package:kachaow_reader/features/classics/classics_catalog.dart';
import 'package:kachaow_reader/features/classics/gutenberg_catalog.dart';

Uint8List _csv() =>
    File('test/fixtures/classics/pg_catalog_sample.csv').readAsBytesSync();

Uint8List _gz() => Uint8List.fromList(gzip.encode(_csv()));

List<String> _numbers(List<GutenbergEntry> e) => [for (final x in e) x.number];

void main() {
  group('the Authors field', () {
    test('death years are read from the Authors field', () {
      int? death(String s) => GutenbergPerson.parse(s).deathYear;
      expect(death('Austen, Jane, 1775-1817'), 1817);
      expect(death('Brown, William Wells, 1814?-1884'), 1884);
      expect(death('Bierce, Ambrose, 1842-1914?'), 1914);
      expect(death('Martorell, Joanot, -1468'), 1468);
      expect(death('Homer, 751? BCE-651? BCE'), -651);
      expect(death('Raymond, Eric S., 1957- [Editor]'), isNull);
      expect(death('Carter, Herbert, active 1909-1917'), isNull);
      expect(death('Chrétien, de Troyes, active 12th century'), 1300);
      expect(death('Sunzi, active 6th century B.C.'), 0);
      expect(death('Anonymous'), isNull);
      expect(death('Sartre, Jean-Paul'), isNull);
      expect(
        GutenbergPerson.parse(
          'Garnett, Constance, 1861-1946 [Translator]',
        ).role,
        'Translator',
      );
    });

    test('display names read naturally', () {
      String name(String s) => GutenbergPerson.parse(s).displayName;
      expect(
        name('Fitzgerald, F. Scott (Francis Scott), 1896-1940'),
        'F. Scott Fitzgerald',
      );
      expect(name('Henry, O., 1862-1910'), 'O. Henry');
      expect(name('Pliny, the Elder, 24?-79'), 'Pliny the Elder');
      expect(
        name('Marcus Aurelius, Emperor of Rome, 121-180'),
        'Marcus Aurelius',
      );
      expect(name('Tolstoy, Leo, graf, 1828-1910'), 'Leo Tolstoy');
      expect(name('Alger, Horatio, Jr., 1832-1899'), 'Horatio Alger Jr.');
      expect(name('Homer, 751? BCE-651? BCE'), 'Homer');
    });
  });

  group('parsing the CSV', () {
    test('keeps every English text, whatever the death years', () {
      final e = GutenbergCatalog.parse(_csv(), language: 'en');
      expect(_numbers(e), [
        '1342',
        '135',
        '2554',
        '5200',
        '67098',
        '99001',
        '99002',
        '99003',
        '1727',
        '132',
        '2680',
        '5348',
        '64317',
      ]);
      final hugo = e.firstWhere((x) => x.number == '135');
      // A multi-line title keeps its first line; translators aren't shown.
      expect(hugo.title, 'Les Misérables');
      expect(hugo.author, 'Victor Hugo');
      expect(e.first.author, 'Jane Austen');
      expect(
        e.firstWhere((x) => x.number == '99001').title,
        'A Book of "Quoted" Sayings',
      );
      // Only an editor is named: they stand in for the author.
      expect(
        e.firstWhere((x) => x.number == '99003').author,
        'Eric S. Raymond',
      );
      expect(e.firstWhere((x) => x.number == '99002').author, 'Anonymous');
    });

    test('gzip and plain CSV parse the same; other languages filter', () {
      final a = GutenbergCatalog.parse(_gz(), language: 'en');
      final b = GutenbergCatalog.parse(_csv(), language: 'en');
      expect(_numbers(a), _numbers(b));
      final fr = GutenbergCatalog.parse(_csv(), language: 'fr');
      expect(_numbers(fr), ['99004']);
      expect(GutenbergCatalog.looksLikeCatalog(_gz()), isTrue);
      expect(GutenbergCatalog.looksLikeCatalog(_csv()), isTrue);
      expect(
        GutenbergCatalog.looksLikeCatalog(
          Uint8List.fromList('<html>'.codeUnits),
        ),
        isFalse,
      );
    });

    test('garbage is an empty list, not a crash', () {
      expect(
        GutenbergCatalog.parse(
          Uint8List.fromList('<html>nope</html>'.codeUnits),
          language: 'en',
        ),
        isEmpty,
      );
    });

    test('a large catalog parses on a background isolate', () async {
      final dir = await Directory.systemTemp.createTemp('pgcat');
      addTearDown(() => dir.delete(recursive: true));
      final lines = File(
        'test/fixtures/classics/pg_catalog_sample.csv',
      ).readAsLinesSync();
      final big = StringBuffer('${lines.first}\r\n');
      for (var i = 0; i < 20000; i++) {
        big.write(
          '${100000 + i},Text,2020-01-01,Book number $i,en,'
          '"Writer, Some, 1800-1880",,,\r\n',
        );
      }
      final f = File('${dir.path}/c.csv.gz')
        ..writeAsBytesSync(gzip.encode(big.toString().codeUnits));
      final e = await GutenbergCatalog.parseFileInBackground(
        f.path,
        language: 'en',
      );
      expect(e, hasLength(20000));
      expect(e.last.author, 'Some Writer');
    });
  });

  group('searching', () {
    final index = GutenbergCatalog.parse(_csv(), language: 'en');

    test('matches every word in title or author, ignoring accents', () {
      expect(_numbers(GutenbergCatalog.search(index, 'miserables')), ['135']);
      expect(_numbers(GutenbergCatalog.search(index, 'HUGO')), ['135']);
      expect(_numbers(GutenbergCatalog.search(index, 'crime dostoyevsky')), [
        '2554',
      ]);
      expect(_numbers(GutenbergCatalog.search(index, 'kafka')), ['5200']);
      expect(GutenbergCatalog.search(index, 'zzzz'), isEmpty);
      expect(GutenbergCatalog.search(index, '   '), isEmpty);
    });

    test('title starts first, then titles, then authors', () {
      final extra = [
        ...index,
        GutenbergEntry(number: '7', title: 'Emma', author: 'Jane Austen'),
        GutenbergEntry(
          number: '8',
          title: 'Letters about Emma',
          author: 'Someone Else',
        ),
        GutenbergEntry(number: '9', title: 'Poems', author: 'Emma Lazarus'),
      ];
      expect(_numbers(GutenbergCatalog.search(extra, 'emma')), ['7', '8', '9']);
    });

    test('popular books lead within a group', () {
      final extra = [
        GutenbergEntry(number: '5', title: 'Dracula', author: 'A'),
        GutenbergEntry(number: '345', title: 'Dracula', author: 'Bram Stoker'),
      ];
      expect(
        _numbers(GutenbergCatalog.search(extra, 'dracula', popular: {'345'})),
        ['345', '5'],
      );
    });
  });

  group('ClassicsCatalog (English)', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('classics'));
    tearDown(() => dir.delete(recursive: true));

    ClassicsCatalog catalog(http.Client client, {DateTime Function()? now}) =>
        ClassicsCatalog(
          client: client,
          now: now ?? () => DateTime(2026, 12, 11),
          cacheDir: () async => dir,
        );

    test('browse is a built-in list with no request', () async {
      final c = catalog(
        MockClient((_) async => throw StateError('no request expected')),
      );
      final books = await c.browse(CatalogLanguage.english);
      expect(books.length, kGutenbergPopular.length);
      expect(books.map((b) => b.title), contains('Pride and Prejudice'));
      expect(
        books.first.coverUrl?.path,
        '/cache/epub/1342/pg1342.cover.medium.jpg',
      );
      expect(books.first.author, 'Jane Austen');
    });

    test('the first search downloads the catalog once and caches it', () async {
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        return http.Response.bytes(_gz(), 200);
      });
      final c = catalog(client);
      final a = await c.search('pride', CatalogLanguage.english);
      expect(a.map((b) => b.title), ['Pride and Prejudice']);
      await c.search('hugo', CatalogLanguage.english);
      expect(requests, hasLength(1));
      final r = requests.single;
      expect(r.url, GutenbergCatalog.csvGzUrl);
      expect(r.url.path, isNot(contains('/ebooks/search')));
      expect(r.headers['User-Agent'], ClassicsCatalog.userAgent);
      expect(r.headers.keys, isNot(contains('Cookie')));
      final file = File(
        '${dir.path}/classics/${ClassicsCatalog.catalogFileName}',
      );
      expect(file.existsSync(), isTrue);

      // Next launch: the week-old-at-most copy on disk, no request.
      final again = catalog(client);
      expect(
        await again.search('odyssey', CatalogLanguage.english),
        hasLength(1),
      );
      expect(requests, hasLength(1));

      // After a week it is refreshed.
      file.setLastModifiedSync(
        DateTime.now().subtract(const Duration(days: 8)),
      );
      final later = catalog(client);
      await later.search('odyssey', CatalogLanguage.english);
      expect(requests, hasLength(2));
    });

    test('a stale copy is used when the refresh fails', () async {
      final file = File(
        '${dir.path}/classics/${ClassicsCatalog.catalogFileName}',
      )..createSync(recursive: true);
      file.writeAsBytesSync(_gz());
      file.setLastModifiedSync(
        DateTime.now().subtract(const Duration(days: 30)),
      );
      final c = catalog(
        MockClient((_) async => throw const SocketException('offline')),
      );
      expect(await c.search('gatsby', CatalogLanguage.english), hasLength(1));
    });

    test(
      'offline with no copy is a friendly error, and retry retries',
      () async {
        var calls = 0;
        var online = false;
        final c = catalog(
          MockClient((_) async {
            calls++;
            if (!online) throw const SocketException('offline');
            return http.Response.bytes(_gz(), 200);
          }),
        );
        await expectLater(
          c.search('pride', CatalogLanguage.english),
          throwsA(
            isA<CatalogException>().having(
              (e) => e.problem,
              'problem',
              CatalogProblem.offline,
            ),
          ),
        );
        online = true;
        expect(await c.search('pride', CatalogLanguage.english), hasLength(1));
        expect(calls, 2);
      },
    );

    test('falls back to the plain CSV if the .gz is missing', () async {
      final paths = <String>[];
      final c = catalog(
        MockClient((r) async {
          paths.add(r.url.path);
          if (r.url.path.endsWith('.gz')) return http.Response('gone', 404);
          return http.Response.bytes(_csv(), 200);
        }),
      );
      expect(await c.search('emperor', CatalogLanguage.english), isEmpty);
      expect(
        await c.search('meditations', CatalogLanguage.english),
        hasLength(1),
      );
      expect(paths, [
        '/cache/epub/feeds/pg_catalog.csv.gz',
        '/cache/epub/feeds/pg_catalog.csv',
      ]);
    });

    test('a page that is not a catalog is refused', () async {
      final c = catalog(
        MockClient((_) async => http.Response('<html>maintenance</html>', 200)),
      );
      await expectLater(
        c.search('pride', CatalogLanguage.english),
        throwsA(isA<CatalogException>()),
      );
    });
  });
}
