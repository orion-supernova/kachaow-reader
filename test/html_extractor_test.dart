import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/constants.dart';
import 'package:kachaow_reader/ingestion/extractors/extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/html_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';

import 'support/ingest_harness.dart';

/// Standalone .html/.htm/.xhtml import: the EPUB block walker on a single
/// page, through the full pipeline.
void main() {
  const html = HtmlExtractor();
  Uint8List utf(String s) => Uint8List.fromList(utf8.encode(s));

  Future<List<String>> page(String source, {String name = 'page.html'}) =>
      paragraphsOf(html, utf(source), fileName: name);

  test('html, htm and xhtml are registered formats', () {
    for (final ext in ['html', 'htm', 'xhtml', 'HTML']) {
      expect(IngestionService.supports(ext), isTrue);
    }
    expect(kSupportedExtensions, containsAll(['html', 'htm', 'xhtml']));
  });

  test('title, author and language from the head', () async {
    final result = await ingest(
      html,
      utf(
        '<!DOCTYPE html><html lang="fr"><head><title> Le  Petit Livre '
        '</title><meta name="author" content="Ann Auteur"></head><body>'
        '<h2>Un</h2><p>Bonjour.</p></body></html>',
      ),
      fileName: 'x.html',
    );
    expect(result.title, 'Le Petit Livre');
    expect(result.author, 'Ann Auteur');
    expect(result.language, 'fr');
    expect(describe(result.tokens), ['#1 Un', 'Bonjour.']);
  });

  test('title falls back to the first h1, then the file name', () async {
    final a = await ingest(
      html,
      utf('<body><h1>Real Title</h1><p>x.</p></body>'),
      fileName: 'a.htm',
    );
    expect(a.title, 'Real Title');
    final b = await ingest(
      html,
      utf('<body><p>Just text.</p></body>'),
      fileName: 'my_saved_page.html',
    );
    expect(b.title, 'my saved page');
  });

  test('Project Gutenberg page: title, author, boilerplate dropped', () async {
    final result = await ingest(
      html,
      utf(
        '<html><head><title>The Project Gutenberg eBook of Emma, by Jane '
        'Austen</title></head><body><section class="pg-boilerplate '
        'pgheader" id="pg-header"><h2>The Project Gutenberg eBook of Emma'
        '</h2><p>This eBook is for the use of anyone anywhere.</p>'
        '</section><h1>EMMA</h1><h2>CHAPTER I</h2><p>Emma Woodhouse, '
        'handsome, clever, and rich.</p><section class="pg-boilerplate" '
        'id="pg-footer"><p>End of the Project Gutenberg eBook.</p>'
        '</section></body></html>',
      ),
      fileName: 'pg158.html',
    );
    expect(result.title, 'Emma');
    expect(result.author, 'Jane Austen');
    expect(describe(result.tokens), [
      '#1 EMMA',
      '#2 CHAPTER I',
      'Emma Woodhouse, handsome, clever, and rich.',
    ]);
  });

  test('embedded <style> and inline styles apply', () async {
    expect(
      await page(
        '<html><head><style>.ad{display:none} .ctr{text-align:center} '
        '.sc{font-variant:small-caps} blockquote.pull{display:none}</style>'
        '</head><body><div class="ad">Buy now!</div><p class="ctr">~ Part '
        'One ~</p><p><span class="sc">ONCE UPON</span> a time.</p>'
        '<blockquote class="pull">Pulled quote.</blockquote>'
        '<p style="display:none">Hidden.</p></body></html>',
      ),
      ['^ ~ Part One ~', 'Once upon a time.'],
    );
  });

  test('XHTML self-closing syntax and XML declaration', () async {
    expect(
      await page(
        '<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org'
        '/1999/xhtml"><head><title/></head><body><p>Line<br/>break</p>'
        '<div class="x"/><p>After<a id="anchor"/> anchor.</p></body></html>',
        name: 'doc.xhtml',
      ),
      ['Line\nbreak', 'After anchor.'],
    );
  });

  test('tag soup is read the way a browser would', () async {
    expect(
      await page(
        '<HTML><BODY><P>First & foremost<P>Second <B>bold<I> both</B> '
        'italic</I><BR><BR>Third&nbsp;para<TABLE><TR><TD>a<TD>b</TABLE>',
      ),
      ['First & foremost', 'Second bold both italic', 'Third para', 'a — b'],
    );
  });

  test('a windows-1252 page with a meta charset decodes', () async {
    final bytes = Uint8List.fromList([
      ...latin1.encode(
        '<html><head><meta charset="windows-1252"><title>t</title></head>'
        '<body><p>',
      ),
      0x93, ...latin1.encode('Caf'), 0xE9, 0x94, // “Café”
      ...latin1.encode(' and na'),
      0xEF,
      ...latin1.encode('ve.</p></body></html>'),
    ]);
    expect(await paragraphsOf(html, bytes, fileName: 'old.htm'), [
      '“Café” and naïve.',
    ]);
  });

  test('structure: verse, lists, scene breaks, notes', () async {
    expect(
      await page(
        '<body><h3>Poems</h3><div class="poem"><div class="stanza">'
        '<span class="line">One line</span><br/><span class="line">Two '
        'line</span></div></div><hr/><ol><li>First</li><li>Second</li></ol>'
        '<p>Note here<sup><a href="#fn1">1</a></sup>.</p><div '
        'class="footnotes"><p id="fn1">1. The note.</p></div></body>',
      ),
      [
        '#1 Poems',
        'One line\nTwo line',
        '* 1. First',
        '2. Second',
        'Note here.',
      ],
    );
  });

  test('a page with no text fails cleanly', () async {
    expect(
      () => html.extract(
        utf('<html><body><img src="a.png"/></body></html>'),
        fileName: 'pic.html',
      ),
      throwsA(isA<ExtractionException>()),
    );
  });
}
