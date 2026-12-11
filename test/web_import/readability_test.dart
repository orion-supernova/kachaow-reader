import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/text_decoding.dart';
import 'package:kachaow_reader/ingestion/extractors/web/readability.dart';

String fixture(String name) =>
    File('test/fixtures/web/$name').readAsStringSync();

Uint8List fixtureBytes(String name) =>
    File('test/fixtures/web/$name').readAsBytesSync();

/// The article body as plain text (tags dropped, whitespace squashed).
String textOf(WebArticle a) => a.html
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ');

void main() {
  group('news article', () {
    late WebArticle a;
    setUpAll(() {
      a = extractWebArticle(
        fixture('news_article.html'),
        Uri.parse('https://www.morningledger.example/news/2026/riverside-park'),
      );
    });

    test('metadata from JSON-LD and Open Graph', () {
      expect(a.title, 'City Council Approves New Riverside Park After Decade of Debate');
      expect(a.byline, 'Dana Whitfield, Marco Ruiz');
      expect(a.siteName, 'The Morning Ledger');
      expect(a.language, 'en-US');
      expect(a.published, '2026-11-03T08:15:00Z');
      expect(a.excerpt, contains('40-acre park'));
      expect(
        a.leadImage,
        'https://www.morningledger.example/media/2026/riverside-park-lead.jpg',
      );
    });

    test('keeps the story, headings, quote and list', () {
      final t = textOf(a);
      expect(t, contains('After more than ten years of hearings'));
      expect(t, contains('Construction crews are expected'));
      expect(a.html, contains('<h2>A long road to approval</h2>'));
      expect(a.html, contains('<blockquote>'));
      expect(a.html, contains('<li>A two-mile riverside walking'));
    });

    test('drops page furniture', () {
      final t = textOf(a);
      for (final junk in [
        'We use cookies',
        'Most read',
        'Share on X',
        'Advertisement',
        '42 comments',
        'Residents rally',
        'All rights reserved',
        'Sports',
      ]) {
        expect(t, isNot(contains(junk)), reason: junk);
      }
    });

    test('opens with the title once', () {
      expect(a.html, contains('<h1>City Council Approves'));
      expect('<h1>'.allMatches(a.html).length, 1);
    });

    test('pictures are absolute, lazy sources resolved', () {
      expect(
        a.imageUrls,
        contains('https://www.morningledger.example/media/2026/roundhouse.jpg'),
      );
      expect(a.html, isNot(contains('data:image/gif')));
      expect(a.html, isNot(contains('class=')));
    });
  });

  group('blog post', () {
    late WebArticle a;
    setUpAll(() {
      a = extractWebArticle(
        fixture('blog_post.html'),
        Uri.parse('https://fieldnotes.example/2026/paper-notebook/'),
      );
    });

    test('title without the site suffix, host as site name', () {
      expect(a.title, 'Why I Still Keep a Paper Notebook');
      expect(a.siteName, 'fieldnotes.example');
      expect(a.byline, 'Sam Okafor');
    });

    test('body, code and inline picture kept; widgets dropped', () {
      final t = textOf(a);
      expect(t, contains('Every few months someone asks me'));
      expect(t, contains('see what sticks'));
      expect(a.html, contains('<pre>'));
      expect(
        a.imageUrls,
        ['https://cdn.fieldnotes.example/img/notebook-open.jpg'],
      );
      for (final junk in ['Subscribe', 'Tweet', 'Comments', 'Archive', 'Privacy']) {
        expect(t, isNot(contains(junk)), reason: junk);
      }
    });
  });

  group('Turkish article in Windows-1254', () {
    late WebArticle a;
    setUpAll(() {
      // No charset declared anywhere: detection must find Turkish.
      final html = decodeHtmlBytes(fixtureBytes('turkish_article_cp1254.html'));
      a = extractWebArticle(html, Uri.parse('https://gezigundemi.example/haber/1'));
    });

    test('decodes Turkish letters', () {
      expect(a.title, "Kapadokya'da Balon Turları Yeni Sezona Hazırlanıyor");
      expect(textOf(a), contains('Göreme, Uçhisar ve Ürgüp'));
      expect(textOf(a), contains('peribacaları'));
    });

    test('metadata and Turkish class names', () {
      expect(a.siteName, 'Gezi Gündemi');
      expect(a.byline, 'Ayşe Yılmaz');
      expect(a.language, 'tr');
      final t = textOf(a);
      expect(t, contains('Peribacaları arasında gün doğumu'));
      for (final junk in ['İlgili Haberler', 'Reklam', 'Paylaş', 'Ana Sayfa']) {
        expect(t, isNot(contains(junk)), reason: junk);
      }
    });
  });

  test('a shop page is not an article', () {
    expect(
      () => extractWebArticle(
        fixture('junk_page.html'),
        Uri.parse('https://shopmart.example/'),
      ),
      throwsA(
        isA<WebArticleException>().having(
          (e) => e.problem,
          'problem',
          WebArticleProblem.notArticle,
        ),
      ),
    );
  });

  test('a subscriber-only teaser is reported as paywalled', () {
    const html = '''<html><head><title>Markets in turmoil</title>
<script type="application/ld+json">{"@type":"NewsArticle","headline":"Markets in turmoil","isAccessibleForFree":"False"}</script>
</head><body><article><h1>Markets in turmoil</h1>
<p>Stocks fell sharply on Monday as investors weighed new data on inflation and jobs.</p>
<div class="paywall"><p>Subscribe to keep reading.</p></div></article></body></html>''';
    expect(
      () => extractWebArticle(html, Uri.parse('https://paper.example/a')),
      throwsA(
        isA<WebArticleException>().having(
          (e) => e.problem,
          'problem',
          WebArticleProblem.paywalled,
        ),
      ),
    );
  });

  test('a script-built shell asks for a browser', () {
    const html = '''<!doctype html><html><head><title>App</title>
<script src="/a.js"></script><script src="/b.js"></script></head>
<body><noscript>You need to enable JavaScript to run this app.</noscript>
<div id="root"></div><script src="/c.js"></script></body></html>''';
    expect(
      () => extractWebArticle(html, Uri.parse('https://spa.example/post/1')),
      throwsA(
        isA<WebArticleException>().having(
          (e) => e.problem,
          'problem',
          WebArticleProblem.needsJavascript,
        ),
      ),
    );
  });

  test('srcset and noscript fallbacks give the real picture', () {
    final para =
        '<p>${List.filled(30, 'Words make a sentence, and sentences make prose.').join(' ')}</p>';
    final html =
        '''<html><head><title>Pictures</title></head><body><article>
$para
<img src="data:image/gif;base64,R0lGOD" srcset="/s.jpg 320w, /l.jpg 1600w, /m.jpg 800w">
$para
<img class="lazy" src="/placeholder.gif"><noscript><img src="/real.jpg"></noscript>
$para
</article></body></html>''';
    final a = extractWebArticle(html, Uri.parse('https://x.example/p/'));
    expect(a.imageUrls, ['https://x.example/l.jpg', 'https://x.example/real.jpg']);
  });
}
