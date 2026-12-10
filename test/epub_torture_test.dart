import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/epub_extractor.dart';
import 'package:kachaow_reader/ingestion/extractors/html_blocks.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/models/token.dart';

import 'support/ingest_harness.dart';

/// Messy-EPUB torture suite. Every case builds a synthetic book, runs it
/// through the *whole* import pipeline (extract → cleanup → tokenize) and
/// asserts the paragraphs that come out — text, heading levels and
/// structural flags — exactly. See [describe] for the prefix notation.
void main() {
  const epub = EpubExtractor();

  Future<List<String>> book(
    List<String> docs, {
    List<Toc> toc = const [],
    String css = '',
    String metadata =
        '<dc:title>Torture</dc:title><dc:creator>Tester</dc:creator>',
    Map<int, String> spineExtra = const {},
    List<String>? names,
    bool ncx = false,
  }) => paragraphsOf(
    epub,
    buildEpub(
      docs: docs,
      toc: toc,
      css: css,
      metadata: metadata,
      spineExtra: spineExtra,
      names: names,
      ncx: ncx,
    ),
  );

  Future<List<String>> body(String html, {String css = ''}) =>
      book([html], css: css);

  group('drop caps and decorative initials', () {
    test('span initial glued to the word', () async {
      expect(await body('<p><span class="dropcap">T</span>he sun rose.</p>'), [
        'The sun rose.',
      ]);
    });

    test('span initial with a stray space', () async {
      expect(
        await body('<p><span class="first-letter">T</span> he sun rose.</p>'),
        ['The sun rose.'],
      );
    });

    test('initial in its own div or paragraph', () async {
      expect(await body('<div class="drop">T</div><p>he sun rose.</p>'), [
        'The sun rose.',
      ]);
      expect(await body('<p class="initial">T</p><p>he sun rose.</p>'), [
        'The sun rose.',
      ]);
    });

    test('floated initial before the paragraph', () async {
      expect(
        await body(
          '<div style="float:left;font-size:4em">W</div><p>hen it rained.</p>',
        ),
        ['When it rained.'],
      );
    });

    test('initial as an image with alt text', () async {
      expect(await body('<p><img src="t.png" alt="T"/>he sun rose.</p>'), [
        'The sun rose.',
      ]);
      expect(
        await body(
          '<div class="cap"><img src="t.png" alt="T"/></div><p>he sun rose.</p>',
        ),
        ['The sun rose.'],
      );
    });

    test('initial wrapped in <big> or <font size>', () async {
      expect(await body('<p><big>T</big>he sun.</p>'), ['The sun.']);
      expect(await body('<p><font size="6">T</font> he sun.</p>'), [
        'The sun.',
      ]);
    });

    test('a drop-cap "A" that is a word keeps its space', () async {
      expect(await body('<p><span class="dropcap">A</span> man came.</p>'), [
        'A man came.',
      ]);
      expect(await body('<p><span class="dropcap">A</span> nd so.</p>'), [
        'And so.',
      ]);
      expect(await body('<p class="drop">A</p><p>long road.</p>'), [
        'A long road.',
      ]);
    });

    test('small-caps lead-in typed in capitals', () async {
      expect(
        await body(
          '<p><span class="smallcaps">IT WAS</span> a bright cold day.</p>',
        ),
        ['It was a bright cold day.'],
      );
    });

    test('drop cap followed by a small-caps run', () async {
      expect(
        await body(
          '<p><span class="dropcap">I</span><span class="sc">T WAS</span> '
          'a bright day.</p>',
        ),
        ['It was a bright day.'],
      );
      expect(
        await body(
          '<div class="drop">I</div><p><span class="sc">T WAS</span> a dark '
          'night.</p>',
        ),
        ['It was a dark night.'],
      );
    });

    test('capitals lead-in keeps titles and names capitalised', () async {
      expect(
        await body('<p><span class="sc">MR. DARCY</span> said nothing.</p>'),
        ['Mr. Darcy said nothing.'],
      );
      expect(
        await body(
          '<p><span class="dropcap">M</span><span class="sc">ISS BINGLEY'
          '</span> came.</p>',
        ),
        ['Miss Bingley came.'],
      );
    });

    test('unmarked capitals after an image initial (Gutenberg)', () async {
      expect(
        await body(
          '<p class="nind"><span class="letra"><img alt="W" src="w.png"/>'
          '</span>ITH no greater events.</p><p class="nind"><span '
          'class="letra"><img alt="M" src="m.png"/></span>R. BENNET was '
          'among the earliest.</p><p><img alt="W" src="w.png"/>HEN Jane '
          'left.</p>',
        ),
        [
          'With no greater events.',
          'Mr. Bennet was among the earliest.',
          'When Jane left.',
        ],
      );
    });

    test('small caps from the book stylesheet', () async {
      expect(
        await body(
          '<p><span class="lead">THE MORNING</span> was cold.</p>',
          css: '.lead { font-variant: small-caps; }',
        ),
        ['The morning was cold.'],
      );
    });

    test('text-transform is display-only: source case is kept', () async {
      expect(
        await body(
          '<p><span class="up">It was</span> late.</p>',
          css: '.up { text-transform: uppercase; }',
        ),
        ['It was late.'],
      );
    });

    test('small-caps acronyms later in a paragraph keep their case', () async {
      expect(
        await body('<p>In 1066 <span class="sc">AD</span> the king fell.</p>'),
        ['In 1066 AD the king fell.'],
      );
    });
  });

  group('CSS awareness', () {
    test('display:none and visibility:hidden content is dropped', () async {
      expect(
        await body(
          '<p class="hide">Secret.</p><p>Keep <span style="visibility:hidden">'
          'gone </span>this.</p><div class="box"><p>Boxed.</p></div>',
          css: '.hide { display: none } div.box p { display: none; }',
        ),
        ['Keep this.'],
      );
    });

    test('text-align:center marks the paragraph centred', () async {
      expect(
        await body(
          '<p class="c">For my mother.</p><p>Plain.</p>',
          css: '.c { text-align: center; }',
        ),
        ['^ For my mother.', 'Plain.'],
      );
    });

    test('quote by class name and by margins', () async {
      expect(
        await body(
          '<div class="extract"><p>Quoted text.</p></div>'
          '<p class="epigraph">Know thyself.</p>'
          '<p class="ind">Indented both sides.</p>'
          '<p>One.</p><p>Two.</p><p>Three.</p>',
          css: '.ind { margin: 0 3em; }',
        ),
        [
          '> Quoted text.',
          '> Know thyself.',
          '> Indented both sides.',
          'One.',
          'Two.',
          'Three.',
        ],
      );
    });

    test('a measure applied to every paragraph is not a quote', () async {
      final out = await body(
        '<p>One.</p><p>Two.</p><p>Three.</p><p>Four.</p><p>Five.</p>',
        css: 'p { margin-left: 3em; margin-right: 3em; text-align: center }',
      );
      expect(out, ['One.', 'Two.', 'Three.', 'Four.', 'Five.']);
    });

    test('bold and italic classes become style flags', () async {
      final result = await ingest(
        epub,
        buildEpub(
          docs: [
            '<p>A <span class="it">slanted</span> and <span class="bd">heavy'
                '</span> word.</p>',
          ],
          css:
              '.it { font-style: italic } .bd { font-weight: 700 } '
              '@media amzn-kf8 { .it { font-style: normal } }',
        ),
      );
      final tokens = {for (final t in result.tokens) t.text: t};
      expect(tokens['slanted']!.isItalic, isTrue);
      expect(tokens['heavy']!.isBold, isTrue);
      expect(tokens['word.']!.isBold || tokens['word.']!.isItalic, isFalse);
    });

    test('large bold short paragraph is a heading candidate', () async {
      expect(
        await body(
          '<p class="big">The Storm</p><p>Rain fell all night.</p>',
          css: '.big { font-size: 2em; font-weight: bold; }',
        ),
        ['#1 The Storm', 'Rain fell all night.'],
      );
    });

    test('inline-block display override keeps a div inline', () async {
      expect(
        await body(
          '<p><span class="d">T</span>he end.</p>',
          css: 'span.d { display: inline-block; float: left }',
        ),
        ['The end.'],
      );
    });
  });

  group('chapter structure', () {
    test('nested nav depth becomes heading levels', () async {
      expect(
        await book(
          [
            '<h2>Part One</h2>',
            '<h3>Chapter 1</h3><p>Text.</p>',
            '<h3>Chapter 2</h3><p>More.</p>',
          ],
          toc: [
            (1, 'Part One', 'ch1.xhtml'),
            (2, 'Chapter 1', 'ch2.xhtml'),
            (2, 'Chapter 2', 'ch3.xhtml'),
          ],
        ),
        ['#1 Part One', '#2 Chapter 1', 'Text.', '#2 Chapter 2', 'More.'],
      );
    });

    test('NCX depth (EPUB 2) works the same', () async {
      expect(
        await book(
          ['<h1>Part One</h1><h1 id="c1">Chapter 1</h1><p>Text.</p>'],
          toc: [(1, 'Part One', 'ch1.xhtml'), (2, 'Chapter 1', 'ch1.xhtml#c1')],
          ncx: true,
        ),
        ['#1 Part One', '#2 Chapter 1', 'Text.'],
      );
    });

    test('image heading takes the TOC label', () async {
      expect(
        await book(
          ['<h1><img src="c1.png"/></h1><p>It began.</p>'],
          toc: [(1, 'Chapter One', 'ch1.xhtml')],
        ),
        ['#1 Chapter One', 'It began.'],
      );
    });

    test('image heading with alt text uses the alt', () async {
      expect(
        await book(
          ['<h1><img src="c1.png" alt="The Beginning"/></h1><p>It began.</p>'],
          toc: [(1, 'Chapter One', 'ch1.xhtml')],
        ),
        ['#1 The Beginning', 'It began.'],
      );
    });

    test('<p class="chapter-title"> becomes the heading', () async {
      expect(
        await book(
          ['<p class="chapter-title">Chapter Two</p><p>Body.</p>'],
          toc: [(1, 'Chapter Two', 'ch1.xhtml')],
        ),
        ['#1 Chapter Two', 'Body.'],
      );
    });

    test('plain title-like paragraph is promoted, not duplicated', () async {
      expect(
        await book(
          ['<p>CHAPTER ONE</p><p>Body text here.</p>'],
          toc: [(1, 'Chapter One', 'ch1.xhtml')],
        ),
        ['#1 CHAPTER ONE', 'Body text here.'],
      );
    });

    test('in-text heading plus matching label: no duplicate', () async {
      expect(
        await book(
          ['<h2>CHAPTER ONE</h2><p>Body.</p>'],
          toc: [(1, 'Chapter One', 'ch1.xhtml')],
        ),
        ['#1 CHAPTER ONE', 'Body.'],
      );
    });

    test('heading followed by a repeated title is deduplicated', () async {
      expect(await body('<h2>Chapter One</h2><h3>CHAPTER ONE</h3><p>B.</p>'), [
        '#1 Chapter One',
        'B.',
      ]);
    });

    test('fragment targets inside one file', () async {
      expect(
        await book(
          [
            '<h2 id="c1">One</h2><p>a.</p><div id="c2"></div><h2>Two</h2>'
                '<p>b.</p><p id="c3">Third starts with prose.</p>',
          ],
          toc: [
            (1, 'One', 'ch1.xhtml#c1'),
            (1, 'Two', 'ch1.xhtml#c2'),
            (1, 'Three', 'ch1.xhtml#c3'),
          ],
        ),
        [
          '#1 One',
          'a.',
          '#1 Two',
          'b.',
          '#1 Three',
          'Third starts with prose.',
        ],
      );
    });

    test('real <h*> levels are relative to the shallowest', () async {
      expect(await body('<h3>Title</h3><h4>Sub</h4><p>x.</p><h3>Next</h3>'), [
        '#1 Title',
        '#2 Sub',
        'x.',
        '#1 Next',
      ]);
    });

    test('untargeted sub-sections stay below their TOC chapter', () async {
      expect(
        await book(
          ['<h1>Chapter</h1><p>a.</p><h2>Section</h2><p>b.</p>'],
          toc: [(2, 'Chapter', 'ch1.xhtml')],
        ),
        ['#1 Chapter', 'a.', '#2 Section', 'b.'],
      );
    });

    test('cover, title page, copyright and contents are skipped', () async {
      expect(
        await book(
          [
            '<div><img src="cover.jpg" alt="Cover"/></div>',
            '<section epub:type="titlepage"><h1>Torture</h1><p>by Tester</p>'
                '</section>',
            '<section epub:type="copyright-page"><p>Copyright 2020.</p>'
                '</section>',
            '<h1>Contents</h1><p><a href="ch5.xhtml">One</a></p>'
                '<p><a href="ch5.xhtml#b">Two</a></p><p><a href="ch5.xhtml#c">'
                'Three</a></p>',
            '<h1>One</h1><p>Body.</p>',
          ],
          names: [
            'cover.xhtml',
            'title.xhtml',
            'copy.xhtml',
            'contents.xhtml',
            'ch5.xhtml',
          ],
          toc: [(1, 'One', 'ch5.xhtml')],
        ),
        ['#1 One', 'Body.'],
      );
    });

    test('title-page text is kept when it is the only text', () async {
      expect(
        await body(
          '<section epub:type="titlepage"><h1>Torture</h1><p>by Tester</p>'
          '</section>',
        ),
        ['#1 Torture', 'by Tester'],
      );
    });
  });

  group('structure', () {
    test('<br> inside a paragraph is a real line break', () async {
      expect(await body('<p>Roses are red,<br/>Violets are blue.</p>'), [
        'Roses are red,\nViolets are blue.',
      ]);
    });

    test('poem lines in stanza containers', () async {
      expect(
        await body(
          '<div class="poem"><div class="stanza"><p class="line">Line one</p>'
          '<p class="line">Line two</p></div><div class="stanza">'
          '<p class="line">Line three</p><p class="line">Line four</p></div>'
          '</div>',
        ),
        ['Line one\nLine two', 'Line three\nLine four'],
      );
    });

    test('poem as span.line inside a stanza paragraph', () async {
      expect(
        await body(
          '<div class="verse"><p><span class="line">Up the hill</span>'
          '<span class="line">Down the dale</span></p></div>',
        ),
        ['Up the hill\nDown the dale'],
      );
    });

    test('Standard Ebooks poem markup', () async {
      expect(
        await body(
          '<blockquote epub:type="z3998:poem"><p><span>Tyger Tyger, burning '
          'bright,</span><br/><span class="i1">In the forests of the night;'
          '</span></p><p><span>What immortal hand or eye,</span><br/>'
          '<span class="i1">Could frame thy fearful symmetry?</span></p>'
          '</blockquote>',
        ),
        [
          '> Tyger Tyger, burning bright,\nIn the forests of the night;',
          '> What immortal hand or eye,\nCould frame thy fearful symmetry?',
        ],
      );
    });

    test('poem lines without stanza wrappers; blank line splits', () async {
      expect(
        await body(
          '<div class="poem"><p>Line one</p><p>Line two</p><p>&#160;</p>'
          '<p>Line three</p><p>Line four</p></div>',
        ),
        ['Line one\nLine two', 'Line three\nLine four'],
      );
    });

    test('Gutenberg poem markup (spans + br)', () async {
      expect(
        await body(
          '<div class="poem"><div class="stanza"><span class="i0">So we\'ll '
          'go no more a roving<br/></span><span class="i2">So late into the '
          'night,<br/></span></div></div>',
        ),
        ["So we'll go no more a roving\nSo late into the night,"],
      );
    });

    test('scene breaks of every kind', () async {
      expect(
        await body(
          '<p>One.</p><hr/><p>Two.</p><p class="scene-break">* * *</p>'
          '<p>Three.</p><div class="space-break"></div><p>Four.</p>'
          '<p class="center">❧</p><p>Five.</p><p>⁂</p><p>Six.</p><p>#</p>'
          '<p>Seven.</p>',
        ),
        [
          'One.',
          '* Two.',
          '* Three.',
          '* Four.',
          '* Five.',
          '* Six.',
          '* Seven.',
        ],
      );
    });

    test('a break right before a heading is absorbed', () async {
      expect(await body('<p>End.</p><hr/><h2>Next</h2><p>Start.</p>'), [
        'End.',
        '#1 Next',
        'Start.',
      ]);
    });

    test('<blockquote> is a quote', () async {
      expect(
        await body(
          '<p>He said:</p><blockquote><p>Go.</p><p>Now.</p>'
          '</blockquote>',
        ),
        ['He said:', '> Go.', '> Now.'],
      );
    });

    test('lists get bullets and numbers', () async {
      expect(
        await body(
          '<ul><li>Apples</li><li><p>Pears</p></li></ul>'
          '<ol start="3"><li>Third</li><li>Fourth<ul><li>Nested</li></ul>'
          '</li></ol><ul style="list-style:none"><li>Plain</li></ul>'
          '<ol type="i"><li>Roman</li><li>Two</li></ol>',
        ),
        [
          '• Apples',
          '• Pears',
          '3. Third',
          '4. Fourth',
          '• Nested',
          'Plain',
          'i. Roman',
          'ii. Two',
        ],
      );
    });

    test('data tables: one paragraph per row', () async {
      expect(
        await body(
          '<table><thead><tr><th>Name</th><th>Age</th></tr></thead><tbody>'
          '<tr><td>Ann</td><td>30</td></tr><tr><td>Bo</td><td></td></tr>'
          '</tbody></table>',
        ),
        ['Name — Age', 'Ann — 30', 'Bo'],
      );
    });

    test('a one-cell layout table is plain content', () async {
      expect(
        await body(
          '<table><tr><td><p>Just prose.</p><p>More prose.</p></td></tr>'
          '</table>',
        ),
        ['Just prose.', 'More prose.'],
      );
    });

    test('ruby keeps the base text only', () async {
      expect(
        await body(
          '<p><ruby>漢<rp>(</rp><rt>kan</rt><rp>)</rp>字<rt>ji</rt></ruby>'
          'です。</p>',
        ),
        ['漢字です。'],
      );
    });

    test('sup/sub inside words join; marker superscripts go', () async {
      expect(
        await body(
          '<p>Water is H<sub>2</sub>O and E = mc<sup>2</sup>, the 1<sup>st'
          '</sup> rule.<sup>3</sup> Next<sup>*</sup> one.</p>',
        ),
        ['Water is H2O and E = mc2, the 1st rule. Next one.'],
      );
    });

    test('definition lists read as "term — definition"', () async {
      expect(
        await body(
          '<dl><dt>Ennui</dt><dd>Boredom.</dd><dt>Joie</dt><dd><p>Joy.</p>'
          '</dd></dl>',
        ),
        ['Ennui — Boredom.', 'Joie — Joy.'],
      );
    });

    test('pre keeps its lines', () async {
      expect(await body('<pre>line one\n  line two</pre>'), [
        'line one\nline two',
      ]);
    });
  });

  group('footnotes and endnotes', () {
    test('EPUB 3 noteref, aside footnote and backlink', () async {
      expect(
        await body(
          '<p>Claim<a epub:type="noteref" href="#n1">1</a> stands.</p>'
          '<aside epub:type="footnote" id="n1"><p><a href="#r1">↩</a> The '
          'note.</p></aside><p>After.</p>',
        ),
        ['Claim stands.', 'After.'],
      );
    });

    test('section.footnotes with bracket refs and ↩ backlinks', () async {
      expect(
        await body(
          '<p>Text<a href="#fn1" id="r1">[1]</a>.</p><section class="footnotes">'
          '<ol><li id="fn1">Note body <a href="#r1">↩</a></li></ol></section>',
        ),
        ['Text.'],
      );
    });

    test('Gutenberg footnotes and div.notes', () async {
      expect(
        await body(
          '<p>Word<a id="FNanchor_1" href="#Footnote_1" class="fnanchor">[1]'
          '</a> goes.</p><div class="footnote"><p><a id="Footnote_1" '
          'href="#FNanchor_1"><span class="label">[1]</span></a> Body.</p>'
          '</div><div class="notes"><p>Note 2.</p></div><p>On.</p>',
        ),
        ['Word goes.', 'On.'],
      );
    });

    test('an endnotes document drops out entirely', () async {
      expect(
        await book([
          '<p>Main text.</p>',
          '<section epub:type="endnotes" role="doc-endnotes"><ol><li '
              'id="en1"><p>Endnote. <a href="ch1.xhtml#r" '
              'epub:type="backlink">↩</a></p></li></ol></section>',
        ]),
        ['Main text.'],
      );
    });

    test('a chapter number link mid-sentence is kept', () async {
      expect(
        await body('<p>See chapter <a href="ch2.xhtml#c12">12</a> later.</p>'),
        ['See chapter 12 later.'],
      );
    });

    test('page-number furniture is dropped', () async {
      expect(
        await body(
          '<p>Half a sen<span class="pagenum"><a id="Page_12">[Pg 12]</a>'
          '</span>tence <span epub:type="pagebreak" title="13">13</span>'
          'continues.</p>',
        ),
        ['Half a sentence continues.'],
      );
    });
  });

  group('text hygiene', () {
    test('soft hyphens, NBSP, zero-width, ligatures', () async {
      expect(
        await body(
          '<p>won­der­ful&#160;day, zero​width, '
          'ﬁnd the ﬂow.</p>',
        ),
        ['wonderful day, zerowidth, find the flow.'],
      );
    });

    test('ZWNJ inside a word survives extraction', () async {
      final blocks = const HtmlBlockConverter().convert('<p>می‌خواهم ‌x</p>');
      expect(blocks.single.text, 'می‌خواهم x');
    });

    test('entities: HTML-only names, double escapes, smart quotes', () async {
      expect(
        await body(
          '<p>“Hi,” she said &mdash; caf&eacute;&hellip; A&amp;nbsp;B '
          'it&rsquo;s.</p>',
        ),
        ['“Hi,” she said — café… A B it’s.'],
      );
    });

    test('CDATA sections are text', () async {
      expect(await body('<p><![CDATA[Fish & chips]]> today.</p>'), [
        'Fish & chips today.',
      ]);
    });

    test('words split across inline tags are not split', () async {
      expect(
        await body('<p><i>W</i>ord and Wo<span>rd</span> and <b>bo</b>ld.</p>'),
        ['Word and Word and bold.'],
      );
    });

    test('block boundaries never glue words', () async {
      expect(await body('end.<p>Start</p>tail<div>more</div>'), [
        'end.',
        'Start',
        'tail',
        'more',
      ]);
    });

    test('self-closing non-void tags do not swallow text', () async {
      expect(
        await body('<p>One <a id="x"/>two.</p><div class="sp"/><p>Three.</p>'),
        ['One two.', 'Three.'],
      );
    });
  });

  group('robustness', () {
    test('malformed XHTML falls back to lenient parsing', () async {
      expect(
        await body('<p>Fish & chips<p>Unclosed <b>bold</p><p>A &bogus; b'),
        ['Fish & chips', 'Unclosed bold', 'A &bogus; b'],
      );
    });

    test('windows-1252 declared document decodes', () async {
      final latin = latin1.encode(
        '<?xml version="1.0" encoding="windows-1252"?>'
        '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>t</title>'
        '</head><body><p>Café X</p></body></html>',
      );
      // 0x93/0x94 are curly quotes in cp1252.
      final bytes = Uint8List.fromList(
        latin.map((b) => b == 0x58 ? 0x93 : b).toList()..addAll([]),
      );
      final epubBytes = zipFiles({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': containerXml,
        'OEBPS/content.opf': _opf(['ch1.xhtml']),
        'OEBPS/ch1.xhtml': bytes,
      });
      expect(await paragraphsOf(epub, epubBytes), ['Café “']);
    });

    test('missing spine items, linear=no and duplicate idrefs', () async {
      final bytes = zipFiles({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': containerXml,
        'OEBPS/content.opf': _opf(
          ['ch1.xhtml', 'gone.xhtml', 'notes.xhtml'],
          spine:
              '<itemref idref="d0"/><itemref idref="d1"/>'
              '<itemref idref="d2" linear="no"/><itemref idref="d0"/>'
              '<itemref idref="nope"/>',
        ),
        'OEBPS/ch1.xhtml': xhtml('<p>Only once.</p>'),
        'OEBPS/notes.xhtml': xhtml('<p>Non-linear.</p>'),
      });
      expect(await paragraphsOf(epub, bytes), ['Only once.']);
    });

    test('no container.xml, no mimetype, OPF in an odd place', () async {
      final bytes = zipFiles({
        'stuff/deep/package.opf': _opf(['../../text/ch1.xhtml']),
        'text/ch1.xhtml': xhtml('<p>Found anyway.</p>'),
      });
      expect(await paragraphsOf(epub, bytes), ['Found anyway.']);
    });

    test('backslash zip paths and case-mismatched hrefs', () async {
      final bytes = zipFiles({
        'mimetype': 'application/epub+zip',
        'META-INF\\container.xml': containerXml,
        'OEBPS\\content.opf': _opf(['Text/Chapter1.xhtml']),
        'OEBPS\\text\\chapter1.XHTML': xhtml('<p>Windows made this.</p>'),
      });
      expect(await paragraphsOf(epub, bytes), ['Windows made this.']);
    });

    test('image-only spine items are skipped', () async {
      expect(
        await book([
          '<div><img src="plate.jpg" alt=""/></div>',
          '<p>Words.</p>',
        ]),
        ['Words.'],
      );
    });

    test('malformed OPF still yields the spine', () async {
      final bytes = zipFiles({
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': containerXml,
        'OEBPS/content.opf':
            '<package><metadata><dc:title>Bad & Broken</dc:title>'
            '</metadata><manifest><item id="a" href="a.xhtml" '
            'media-type="application/xhtml+xml"></manifest><spine>'
            '<itemref idref="a"></spine>',
        'OEBPS/a.xhtml': xhtml('<p>Survived.</p>'),
      });
      final result = await ingest(epub, bytes);
      expect(describe(result.tokens), ['Survived.']);
      expect(result.title, 'Bad & Broken');
    });

    test('fixed layout: positioned text in reading order', () async {
      String page(String spans) => xhtml(spans);
      final bytes = buildEpub(
        docs: [
          page(
            '<div style="position:absolute;top:200px;left:40px;'
            'font-size:20px">second line.</div>'
            '<div style="position:absolute;top:100px;left:150px;'
            'font-size:20px">world, this is the</div>'
            '<div style="position:absolute;top:100px;left:40px;'
            'font-size:20px">Hello</div>'
            '<div style="position:absolute;top:130px;left:40px;'
            'font-size:20px">first page and its</div>',
          ),
        ],
        metadata:
            '<dc:title>FXL</dc:title><meta property="rendition:layout">'
            'pre-paginated</meta>',
      );
      final result = await ingest(epub, bytes);
      expect(describe(result.tokens), [
        'Hello world, this is the first page and its',
        'second line.',
      ]);
      expect(result.quality.warnings.join(), isNot(contains('fixed-layout')));
    });

    test('fixed layout: per-glyph positioning warns', () async {
      final glyphs = StringBuffer();
      const word = 'Scattered';
      for (var i = 0; i < word.length; i++) {
        glyphs.write(
          '<span style="position:absolute;top:50px;left:${10 + i * 10}px;'
          'font-size:20px">${word[i]}</span>',
        );
      }
      final bytes = buildEpub(
        docs: [glyphs.toString()],
        metadata:
            '<dc:title>FXL</dc:title><meta property="rendition:layout">'
            'pre-paginated</meta>',
      );
      final result = await ingest(epub, bytes);
      expect(describe(result.tokens), ['Scattered']);
      expect(result.quality.warnings.join(), contains('fixed-layout'));
    });

    test('inline SVG text is read', () async {
      expect(
        await body(
          '<svg xmlns="http://www.w3.org/2000/svg"><text x="0" y="20">'
          'Vector title</text><image href="a.png"/></svg><p>Body.</p>',
        ),
        ['Vector title', 'Body.'],
      );
    });

    test('RTL and vertical text keep logical order', () async {
      expect(
        await body(
          '<p dir="rtl">שלום עולם</p><p dir="rtl">مرحبا بالعالم</p>'
          '<p class="v">縦書きの文章です。</p>',
          css: '.v { writing-mode: vertical-rl; }',
        ),
        ['שלום עולם', 'مرحبا بالعالم', '縦書きの文章です。'],
      );
    });

    test('huge single-file book stays linear', () async {
      final b = StringBuffer();
      for (var i = 0; i < 100000; i++) {
        b.write('<p>Paragraph number $i is <i>here</i>.</p>\n');
      }
      final bytes = buildEpub(docs: [b.toString()]);
      final sw = Stopwatch()..start();
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'huge.epub',
      );
      sw.stop();
      expect(result.blocks.length, 100000);
      expect(result.blocks.last.text, 'Paragraph number 99999 is here.');
      // Generous for a debug-mode test VM; release desktop is far faster.
      expect(sw.elapsed, lessThan(const Duration(seconds: 20)));
    });
  });

  group('metadata', () {
    test('main title by refines, authors by role, file-as', () async {
      final bytes = buildEpub(
        docs: ['<p>x.</p>'],
        metadata:
            '<dc:title id="t2">A Subtitle</dc:title>'
            '<meta refines="#t2" property="title-type">subtitle</meta>'
            '<dc:title id="t1">The Real Title</dc:title>'
            '<meta refines="#t1" property="title-type">main</meta>'
            '<dc:creator id="c1">Jane Doe</dc:creator>'
            '<meta refines="#c1" property="role" scheme="marc:relators">aut'
            '</meta>'
            '<dc:creator id="c2">Ivan Ill</dc:creator>'
            '<meta refines="#c2" property="role">ill</meta>'
            '<dc:creator opf:role="aut" opf:file-as="Smith, John"></dc:creator>'
            '<dc:language>en-GB</dc:language>',
      );
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'm.epub',
      );
      expect(result.title, 'The Real Title');
      expect(result.author, 'Jane Doe, John Smith');
      expect(result.language, 'en-GB');
    });

    test('EPUB 2 creators with opf:role', () async {
      final bytes = buildEpub(
        docs: ['<p>x.</p>'],
        metadata:
            '<dc:title>T</dc:title>'
            '<dc:creator opf:role="trl">A Translator</dc:creator>'
            '<dc:creator opf:role="aut" opf:file-as="Tolstoy, Leo">Leo '
            'Tolstoy</dc:creator>',
      );
      final result = await const EpubExtractor().extract(
        bytes,
        fileName: 'm.epub',
      );
      expect(result.author, 'Leo Tolstoy');
    });
  });

  test('chapter count reflects TOC headings', () async {
    final result = await ingest(
      epub,
      buildEpub(
        docs: [
          '<h1><img src="1.png"/></h1><p>One.</p>',
          '<p class="ct">II</p><p>Two.</p>',
          '<p>Three starts here without a heading.</p>',
        ],
        toc: [
          (1, 'Chapter I', 'ch1.xhtml'),
          (1, 'Chapter II', 'ch2.xhtml'),
          (1, 'Chapter III', 'ch3.xhtml'),
        ],
      ),
    );
    expect(describe(result.tokens), [
      '#1 Chapter I',
      'One.',
      '#1 II',
      'Two.',
      '#1 Chapter III',
      'Three starts here without a heading.',
    ]);
    expect(result.chapterCount, 3);
    final heading = result.tokens.firstWhere((t) => t.isHeading);
    expect(heading.flags & TokenFlags.heading, isNot(0));
    expect(BlockKind.heading, isNotNull);
  });
}

String _opf(List<String> hrefs, {String? spine}) =>
    '''<?xml version="1.0"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Robust</dc:title><dc:identifier id="id">x</dc:identifier>
  </metadata>
  <manifest>
    ${[for (var i = 0; i < hrefs.length; i++) '<item id="d$i" href="${hrefs[i]}" media-type="application/xhtml+xml"/>'].join()}
  </manifest>
  <spine>${spine ?? [for (var i = 0; i < hrefs.length; i++) '<itemref idref="d$i"/>'].join()}</spine>
</package>''';
