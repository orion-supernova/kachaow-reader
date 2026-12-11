import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:kachaow_reader/features/library/incoming_files.dart';
import 'package:kachaow_reader/features/web_import/web_article_importer.dart';
import 'package:kachaow_reader/features/web_import/web_fetcher.dart';
import 'package:kachaow_reader/features/web_import/web_link.dart';
import 'package:kachaow_reader/ingestion/extractors/web/web_bundle.dart';
import 'package:kachaow_reader/ingestion/extractors/web/web_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';

import '../support/ingest_harness.dart';

Uint8List _png(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

void main() {
  group('findWebLink', () {
    test('a bare link', () {
      expect(findWebLink('https://example.com/a?b=1').toString(),
          'https://example.com/a?b=1');
    });
    test('inside shared text, trailing punctuation dropped', () {
      expect(
        findWebLink('Great read: "Paper notebooks" https://blog.example/p/1.')
            .toString(),
        'https://blog.example/p/1',
      );
      expect(
        findWebLink('See https://en.wikipedia.org/wiki/Bash_(Unix_shell))')
            .toString(),
        'https://en.wikipedia.org/wiki/Bash_(Unix_shell)',
      );
    });
    test('a typed domain becomes https', () {
      expect(findWebLink('www.haber.example/gundem/1').toString(),
          'https://www.haber.example/gundem/1');
      expect(findWebLink('ornek.com.tr').toString(), 'https://ornek.com.tr');
    });
    test('no link', () {
      expect(findWebLink('just some words'), isNull);
      expect(findWebLink(''), isNull);
      expect(findWebLink('ftp://example.com/file'), isNull);
      expect(findWebLink('mailto:a@b.com'), isNull);
    });
  });

  test('canonical URL ignores tracking, www, amp, fragment, slash', () {
    final a = canonicalArticleUrl(Uri.parse(
        'https://www.news.example/story/1/?utm_source=x&fbclid=y&id=7#top'));
    final b = canonicalArticleUrl(
        Uri.parse('http://amp.news.example/story/1/amp?id=7'));
    expect(a, 'https://news.example/story/1?id=7');
    expect(b, a);
    expect(webArticleHash(Uri.parse('https://news.example/story/1?id=7')),
        webArticleHash(Uri.parse('https://www.news.example/story/1/?id=7')));
  });

  test('file names are safe', () {
    expect(webArticleFileName('A/B: "C"?', 'web'), 'A B C.web');
    expect(webArticleFileName('', 'web'), 'article.web');
  });

  test('shared links are recognised by extension', () {
    expect(const IncomingFile(name: 'shared.weblink').isSharedLink, isTrue);
    expect(const IncomingFile(name: 'book.epub').isSharedLink, isFalse);
  });

  group('WebFetcher', () {
    test('HTTP charset decodes a legacy Turkish page', () async {
      final bytes =
          File('test/fixtures/web/turkish_article_cp1254.html').readAsBytesSync();
      final client = MockClient((r) async => http.Response.bytes(bytes, 200,
          headers: {'content-type': 'text/html; charset=windows-1254'}));
      final page =
          await WebFetcher(client: client).fetchPage(Uri.parse('https://t.example/'));
      expect(page.isHtml, isTrue);
      expect(page.charset, 'windows-1254');
      expect(page.decodeText(), contains('Göreme, Uçhisar ve Ürgüp'));
    });

    test('UTF-8 wins over a wrong legacy header', () async {
      final bytes = utf8.encode('<html><body><p>Şişli’de güzel bir gün</p></body></html>');
      final client = MockClient((r) async => http.Response.bytes(bytes, 200,
          headers: {'content-type': 'text/html; charset=iso-8859-1'}));
      final page =
          await WebFetcher(client: client).fetchPage(Uri.parse('https://t.example/'));
      expect(page.decodeText(), contains('Şişli’de güzel'));
    });

    test('HTTP failures map to friendly problems', () async {
      Future<WebFetchProblem> statusProblem(int status) async {
        final client = MockClient((r) async => http.Response('', status));
        try {
          await WebFetcher(client: client).fetchPage(Uri.parse('https://x.example/'));
        } on WebFetchException catch (e) {
          return e.problem;
        }
        fail('no exception');
      }

      expect(await statusProblem(404), WebFetchProblem.notFound);
      expect(await statusProblem(403), WebFetchProblem.blocked);
      expect(await statusProblem(429), WebFetchProblem.blocked);
      expect(await statusProblem(503), WebFetchProblem.serverError);

      final offline = MockClient((r) async => throw const SocketException('down'));
      expect(
        () => WebFetcher(client: offline).fetchPage(Uri.parse('https://x.example/')),
        throwsA(isA<WebFetchException>()
            .having((e) => e.problem, 'problem', WebFetchProblem.offline)),
      );
    });

    test('sends a browser identity', () async {
      String? ua;
      final client = MockClient((r) async {
        ua = r.headers['User-Agent'];
        return http.Response('<html></html>', 200);
      });
      await WebFetcher(client: client).fetchPage(Uri.parse('https://x.example/'));
      expect(ua, contains('Safari'));
    });
  });

  group('WebArticleImporter end to end', () {
    late MockClient client;
    final requested = <String>[];
    setUp(() {
      requested.clear();
      final news = File('test/fixtures/web/news_article.html').readAsBytesSync();
      client = MockClient((r) async {
        requested.add(r.url.toString());
        if (r.url.path.endsWith('/riverside-park')) {
          return http.Response.bytes(news, 200,
              headers: {'content-type': 'text/html; charset=utf-8'});
        }
        if (r.url.path.endsWith('roundhouse.jpg')) {
          return http.Response.bytes(_png(400, 300), 200,
              headers: {'content-type': 'image/png'});
        }
        if (r.url.path.endsWith('.pdf')) {
          return http.Response.bytes(utf8.encode('%PDF-1.4'), 200,
              headers: {'content-type': 'application/pdf'});
        }
        if (r.url.path.endsWith('.dmg')) {
          return http.Response.bytes([1, 2, 3], 200,
              headers: {'content-type': 'application/x-apple-diskimage'});
        }
        return http.Response('', 404);
      });
    });

    test('article → bundle → book with figure, metadata and source', () async {
      final importer = WebArticleImporter(WebFetcher(client: client));
      final url = Uri.parse('https://www.morningledger.example/news/2026/riverside-park');
      final file = await importer.prepare(url);
      expect(file.name, endsWith('.web'));
      expect(file.hash, webArticleHash(url));
      expect(requested,
          contains('https://www.morningledger.example/media/2026/roundhouse.jpg'));

      final bundle = WebBundle.decode(file.bytes)!;
      expect(bundle.url, url.toString());
      expect(bundle.images.keys.single, endsWith('roundhouse.jpg'));

      final result = await ingest(const WebArticleExtractor(), file.bytes,
          fileName: file.name);
      expect(result.title,
          'City Council Approves New Riverside Park After Decade of Debate');
      expect(result.author, 'Dana Whitfield, Marco Ruiz');
      expect(result.publisher, 'The Morning Ledger');
      expect(result.language, 'en-US');
      expect(result.sourceUrl, url.toString());
      expect(result.figures, hasLength(1));
      final paras = describe(result.tokens);
      expect(paras.first, startsWith('#1 City Council Approves'));
      expect(paras, contains('#2 A long road to approval'));
      expect(paras.any((p) => p.startsWith('> We heard the neighborhood')), isTrue);
      expect(paras.join('\n'), isNot(contains('Advertisement')));
    });

    test('a link to a PDF imports the PDF itself', () async {
      final importer = WebArticleImporter(WebFetcher(client: client));
      final file = await importer.prepare(Uri.parse('https://x.example/papers/study.pdf'));
      expect(file.name, 'study.pdf');
      expect(file.hash, isNull);
    });

    test('other files are unsupported', () async {
      final importer = WebArticleImporter(WebFetcher(client: client));
      expect(
        () => importer.prepare(Uri.parse('https://x.example/a.dmg')),
        throwsA(isA<WebFetchException>()
            .having((e) => e.problem, 'problem', WebFetchProblem.unsupported)),
      );
    });

    test('cancel stops before the import', () async {
      final importer = WebArticleImporter(WebFetcher(client: client));
      expect(
        () => importer.prepare(
          Uri.parse('https://www.morningledger.example/news/2026/riverside-park'),
          isCancelled: () => true,
        ),
        throwsA(isA<WebImportCancelled>()),
      );
    });
  });

  test('web is a registered (but not pickable) format', () {
    expect(IngestionService.supports(kWebArticleFormat), isTrue);
  });

  test('a damaged bundle fails cleanly', () async {
    expect(
      () => ingest(const WebArticleExtractor(), Uint8List.fromList([1, 2, 3]),
          fileName: 'x.web'),
      throwsA(isA<Exception>()),
    );
  });
}
