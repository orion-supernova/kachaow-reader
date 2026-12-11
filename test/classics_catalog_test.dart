import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kachaow_reader/features/classics/catalog_models.dart';
import 'package:kachaow_reader/features/classics/classics_catalog.dart';
import 'package:kachaow_reader/features/classics/gutenberg_opds.dart';
import 'package:kachaow_reader/features/classics/wikisource.dart';
import 'package:kachaow_reader/ingestion/extractors/markdown_extractor.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _fixture(String name) =>
    File('test/fixtures/classics/$name').readAsStringSync();

void main() {
  group('Gutenberg OPDS', () {
    test('a search feed lists books, not navigation entries', () {
      final books = GutenbergOpds.parseListing(
        _fixture('gutenberg_search.xml'),
        language: CatalogLanguage.english,
      );
      expect(books.map((b) => b.title), isNot(contains('Authors')));
      expect(books.map((b) => b.title), isNot(contains('Subjects')));
      final alice = books.firstWhere(
        (b) => b.title == "Alice's Adventures in Wonderland",
      );
      expect(alice.author, 'Lewis Carroll');
      expect(alice.source, CatalogSource.gutenberg);
      expect(alice.key, '11');
      // The generic data: thumbnail is replaced by the real cover.
      expect(
        alice.coverUrl.toString(),
        'https://www.gutenberg.org/cache/epub/11/pg11.cover.medium.jpg',
      );
      expect(books.map((b) => b.id).toSet().length, books.length);
    });

    test('a book feed gives the EPUB with images, rights and cover', () {
      final d = GutenbergOpds.parseBook(_fixture('gutenberg_book_46.xml'))!;
      expect(
        d.epubUrl.toString(),
        'https://www.gutenberg.org/ebooks/46.epub3.images',
      );
      expect(d.rights, 'Public domain in the USA.');
      expect(GutenbergOpds.isPublicDomain(d.rights), isTrue);
      expect(d.languageCode, 'en');
      expect(d.author, 'Charles Dickens');
      expect(d.coverUrl?.path, '/cache/epub/46/pg46.cover.medium.jpg');
    });

    test('rights other than public domain are refused', () {
      expect(GutenbergOpds.isPublicDomain('Copyrighted.'), isFalse);
      expect(GutenbergOpds.isPublicDomain(null), isFalse);
    });

    test('garbage is an empty listing, not a crash', () {
      expect(
        GutenbergOpds.parseListing(
          '<html>nope',
          language: CatalogLanguage.english,
        ),
        isEmpty,
      );
      expect(GutenbergOpds.parseBook('<feed/>'), isNull);
    });

    test('search URLs use the language filter', () {
      final u = GutenbergOpds.search('dickens', CatalogLanguage.english);
      expect(u.host, 'www.gutenberg.org');
      expect(u.queryParameters['query'], 'dickens l.en');
    });
  });

  group('Vikikaynak', () {
    test('search hits carry the author of their curated category', () {
      final books = Wikisource.parseSearch(_fixture('wikisource_search.json'));
      expect(books, isNotEmpty);
      expect(books.first.title, 'Pembe İncili Kaftan');
      expect(books.first.author, 'Ömer Seyfettin');
      expect(books.first.language, CatalogLanguage.turkish);
      expect(books.every((b) => !b.isCollection), isTrue);
    });

    test('category members and short titles', () {
      final titles = Wikisource.parseCategoryMembers(
        _fixture('wikisource_category.json'),
      );
      expect(titles, contains('Ağaç'));
      expect(Wikisource.shortTitle('Bülbül (Ahmet Haşim)'), 'Bülbül');
      expect(Wikisource.shortTitle('Kitâb-ı Dedem/Begil oğlu'), 'Begil oğlu');
    });

    test('wikitext becomes a clean Markdown book with attribution', () {
      final pages = Wikisource.parsePages(_fixture('wikisource_pages.json'));
      expect(
        pages.keys,
        containsAll(['Yüksek Ökçeler', 'Pembe İncili Kaftan']),
      );
      final text = pages['Pembe İncili Kaftan']!;
      expect(Wikisource.authorOf(text), 'Ömer Seyfettin');

      final md = Wikisource.buildBook(
        title: 'Pembe İncili Kaftan',
        author: 'Ömer Seyfettin',
        pages: [('Pembe İncili Kaftan', text)],
      );
      expect(md, isNot(contains('{{')));
      expect(md, isNot(contains('}}')));
      expect(md, isNot(contains('<ref')));
      expect(md, isNot(contains('[[')));
      expect(md, isNot(contains('&mdash;')));
      expect(md, contains('— Cesur bir adam lazım'));
      expect(md, contains('Vikikaynak'));
      final meta = MarkdownExtractor.frontMatterFields(md);
      expect(meta['title'], 'Pembe İncili Kaftan');
      expect(meta['author'], 'Ömer Seyfettin');
      expect(meta['lang'], 'tr');
    });
  });

  group('ClassicsCatalog', () {
    test('caches listings and identifies itself generically', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        return http.Response.bytes(
          utf8.encode(_fixture('gutenberg_search.xml')),
          200,
        );
      });
      var now = DateTime(2026, 12, 11, 12);
      final catalog = ClassicsCatalog(
        client: client,
        prefs: prefs,
        now: () => now,
      );
      final a = await catalog.search('alice', CatalogLanguage.english);
      final b = await catalog.search(' Alice ', CatalogLanguage.english);
      expect(a, isNotEmpty);
      expect(b.length, a.length);
      expect(requests, hasLength(1), reason: 'second search is cached');
      expect(requests.single.headers['User-Agent'], ClassicsCatalog.userAgent);
      expect(requests.single.headers.keys, isNot(contains('Cookie')));

      // A fresh catalog (next launch) reads the disk cache...
      final again = ClassicsCatalog(
        client: client,
        prefs: prefs,
        now: () => now,
      );
      await again.search('alice', CatalogLanguage.english);
      expect(requests, hasLength(1));

      // ...until it is a day old.
      now = now.add(const Duration(hours: 25));
      await again.search('alice', CatalogLanguage.english);
      expect(requests, hasLength(2));
    });

    test('Turkish browse is the curated list, with no request', () async {
      final catalog = ClassicsCatalog(
        client: MockClient((_) async => throw StateError('no network')),
      );
      final books = await catalog.browse(CatalogLanguage.turkish);
      expect(books.length, kWikisourceCollections.length);
      expect(books.every((b) => b.isCollection), isTrue);
    });

    test('offline turns into a friendly CatalogException', () async {
      final catalog = ClassicsCatalog(
        client: MockClient(
          (_) async => throw const SocketException('Failed host lookup'),
        ),
      );
      await expectLater(
        catalog.browse(CatalogLanguage.english),
        throwsA(
          isA<CatalogException>().having(
            (e) => e.problem,
            'problem',
            CatalogProblem.offline,
          ),
        ),
      );
    });

    test('server errors are reported, not parsed', () async {
      final catalog = ClassicsCatalog(
        client: MockClient((_) async => http.Response('busy', 503)),
      );
      await expectLater(
        catalog.search('x', CatalogLanguage.english),
        throwsA(isA<CatalogException>()),
      );
    });

    test('a Gutenberg download checks rights, then fetches the EPUB', () async {
      final hits = <String>[];
      final catalog = ClassicsCatalog(
        client: MockClient((r) async {
          hits.add(r.url.path);
          if (r.url.path.endsWith('.opds')) {
            return http.Response.bytes(
              utf8.encode(_fixture('gutenberg_book_46.xml')),
              200,
            );
          }
          return http.Response.bytes([0x50, 0x4b, 3, 4], 200);
        }),
      );
      final file = await catalog.download(
        const CatalogBook(
          source: CatalogSource.gutenberg,
          key: '46',
          title: 'A Christmas Carol',
          author: 'Charles Dickens',
          language: CatalogLanguage.english,
        ),
      );
      expect(file.name, 'pg46.epub');
      expect(file.bytes.length, 4);
      expect(hits, ['/ebooks/46.opds', '/ebooks/46.epub3.images']);
    });

    test('a Vikikaynak collection becomes one Markdown book', () async {
      final catalog = ClassicsCatalog(
        client: MockClient((r) async {
          final q = r.url.queryParameters;
          if (q['list'] == 'categorymembers') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode({
                  'query': {
                    'categorymembers': [
                      {'title': 'Yüksek Ökçeler'},
                      {'title': 'Pembe İncili Kaftan'},
                    ],
                  },
                }),
              ),
              200,
            );
          }
          return http.Response.bytes(
            utf8.encode(_fixture('wikisource_pages.json')),
            200,
          );
        }),
      );
      final file = await catalog.download(kWikisourceCollections.first.asBook);
      expect(file.name, endsWith('.md'));
      final md = utf8.decode(file.bytes);
      expect(md, contains('## Yüksek Ökçeler'));
      expect(md, contains('## Pembe İncili Kaftan'));
      expect(
        md.indexOf('## Yüksek Ökçeler'),
        lessThan(md.indexOf('## Pembe İncili Kaftan')),
      );
    });
  });
}
