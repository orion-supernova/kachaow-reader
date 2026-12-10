import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/annotations/annotation_painting.dart';
import 'package:kachaow_reader/features/reader/book_paragraph.dart';
import 'package:kachaow_reader/features/reader/book_search.dart';
import 'package:kachaow_reader/features/reader/hyphenation/book_hyphenator.dart';
import 'package:kachaow_reader/features/reader/hyphenation/display_offsets.dart';
import 'package:kachaow_reader/features/reader/hyphenation/liang_hyphenator.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/page_painter.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/token.dart';

List<Token> _tokenize(List<RawBlock> blocks) =>
    Tokenizer(FrequencySet(const [])).tokenize(blocks);

String _show(String s) => s.replaceAll(kSoftHyphen, '-');

BookHyphenator _en() => BookHyphenator.forLanguage('en')!;
BookHyphenator _tr() => BookHyphenator.forLanguage('tr')!;

/// The test font draws every glyph as a square one font-size wide, so
/// [_body] sets exactly 10 px per character.
const _body = TextStyle(fontSize: 10, height: 1.5);

BookTypography _typo({bool hyphenate = false, bool justify = true}) =>
    BookTypography(
      body: _body,
      heading: _body.copyWith(fontSize: 14),
      textAlign: justify ? TextAlign.justify : TextAlign.start,
      textScaler: TextScaler.noScaling,
      paragraphGap: 7,
      headingGapAbove: 18,
      headingGapBelow: 11,
      hyphenate: hyphenate,
    );

BookLayout _layout(
  List<Token> tokens, {
  bool hyphenate = false,
  Size page = const Size(200, 120),
  BookTypography? typography,
}) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: typography ?? _typo(hyphenate: hyphenate),
    pageSize: page,
  );
}

List<BookPage> _pages(BookLayout layout) => [
  for (var s = 0; s < layout.sections.length; s++) ...layout.ensureSection(s),
];

/// An English book long enough for language detection, with plenty of
/// long words.
List<Token> _englishBook({int paragraphs = 14}) {
  const sentences = [
    'The extraordinary understanding of the representatives was remarkable.',
    'It was an unbelievable situation, and they were completely unprepared.',
    'She had nothing but admiration for his determination and his courage.',
    'The international community was watching with considerable interest.',
    'He said that the information would be published in the newspapers.',
    'They walked together through the beautiful countryside in the evening.',
  ];
  final rnd = math.Random(3);
  return _tokenize([
    RawBlock('Chapter One', kind: BlockKind.heading),
    for (var p = 0; p < paragraphs; p++)
      RawBlock(
        List.generate(
          3 + rnd.nextInt(4),
          (_) => sentences[rnd.nextInt(sentences.length)],
        ).join(' '),
      ),
  ]);
}

List<Token> _turkishBook() {
  const sentences = [
    'Bu kitaplarımızdan biri çok değerli ve anlamlı bir hikaye anlatıyor.',
    'Ama sonra her şey değişti ve öğretmenlerimiz için yeni bir dönem başladı.',
    'Gerçekten de bilgisayarların gelişmesi ile birlikte hayatımız değişti.',
    'Ben de onu gördüm ama ne diye bir şey söylemedi, bilmiyorum.',
  ];
  return _tokenize([
    for (var p = 0; p < 10; p++)
      RawBlock(List.generate(4, (i) => sentences[(p + i) % 4]).join(' ')),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Liang patterns', () {
    test('every bundled language loads and splits sensibly', () {
      final expected = {
        'en': ('hyphenation', 'hy-phen-ation'),
        'tr': ('kitaplarımızdan', 'ki-tap-la-rı-mız-dan'),
        'de': ('Silbentrennung', 'Sil-ben-tren-nung'),
        'fr': ('gouvernement', 'gou-ver-ne-ment'),
        'es': ('constitucional', 'cons-ti-tu-cio-nal'),
        'it': ('costituzionale', 'co-sti-tu-zio-na-le'),
        'pt': ('extraordinário', 'ex-tra-or-di-ná-rio'),
        'nl': ('verantwoordelijkheid', 'ver-ant-woor-de-lijk-heid'),
      };
      expect(LiangHyphenator.bundledLanguages.toSet(), expected.keys.toSet());
      for (final MapEntry(key: lang, value: (word, want)) in expected.entries) {
        final h = BookHyphenator.forLanguage(lang)!;
        expect(h.patterns.patternCount, greaterThan(200), reason: lang);
        expect(_show(h.hyphenateWord(word)!.text), want, reason: lang);
      }
    });

    test('exceptions override the patterns', () {
      // hyph-en-us lists "as-so-ciate" among its exceptions.
      expect(_show(_en().hyphenateWord('associate')!.text), 'as-so-ciate');
      final custom = LiangHyphenator.fromText(
        'xx',
        '1b 1c 1d 1e 1f',
        exceptions: 'abc-def',
        leftMin: 1,
        rightMin: 1,
      );
      expect(custom.breaks('abcdef'), [3]);
      expect(custom.breaks('abcdefg'), [1, 2, 3, 4, 5]);
    });

    test('left and right minimums hold', () {
      final h = LiangHyphenator.bundled('en')!;
      for (final w in ['understanding', 'hyphenation', 'extraordinary']) {
        for (final b in h.breaks(w)) {
          expect(b, greaterThanOrEqualTo(h.leftMin));
          expect(w.length - b, greaterThanOrEqualTo(h.rightMin));
        }
      }
      expect(h.breaks('abc'), isEmpty);
      expect(LiangHyphenator.bundled('EN-gb'), same(h));
      expect(LiangHyphenator.bundled('xx'), isNull);
    });

    test('Turkish lowercases dotted and dotless i the Turkish way', () {
      expect(
        _show(_tr().hyphenateWord('Işıklandırma')!.text),
        'Işık-lan-dır-ma',
      );
      expect(_show(_tr().hyphenateWord('İstanbul')!.text), 'İs-tan-bul');
      expect(
        _show(_tr().hyphenateWord('OKUYAMAYACAĞIM')?.text ?? 'OKUYAMAYACAĞIM'),
        'OKUYAMAYACAĞIM',
        reason: 'all capitals is an acronym or a shout: left alone',
      );
      expect(
        _show(_tr().hyphenateWord('okuyamayacağım')!.text),
        'oku-ya-ma-ya-ca-ğım',
      );
    });
  });

  group('word rules', () {
    test('short words are never broken', () {
      for (final w in ['table', 'about', 'quite', 'house.', '“Hello”']) {
        expect(_en().hyphenateWord(w), isNull, reason: w);
      }
      expect(_en().hyphenateWord('present'), isNull, reason: 'no break');
    });

    test('punctuation stays put around a hyphenated core', () {
      final h = _en().hyphenateWord('“extraordinary,”')!;
      expect(_show(h.text), '“ex-tra-or-di-nary,”');
      expect(h.text.replaceAll(kSoftHyphen, ''), '“extraordinary,”');
      for (final i in h.inserted) {
        expect(h.text[i], kSoftHyphen);
      }
    });

    test('proper nouns, acronyms, numbers and addresses are left alone', () {
      final h = _en();
      expect(
        h.hyphenateWord('Washington', sentenceStart: false),
        isNull,
        reason: 'capitalized mid-sentence',
      );
      expect(h.hyphenateWord('Washington', sentenceStart: true), isNotNull);
      for (final w in [
        'UNESCO-WORLDWIDE',
        'NATIONALITY',
        'https://example.com/understanding',
        'www.understanding.org',
        'someone@understanding.com',
        'understanding.com',
        'path/to/understanding',
        'snake_case_identifier',
        'understanding2024',
        '1234567890',
      ]) {
        expect(h.hyphenateWord(w), isNull, reason: w);
      }
    });

    test('compounds hyphenate each long part', () {
      final h = _en().hyphenateWord('self-understanding')!;
      expect(_show(h.text), 'self-un-der-stand-ing');
    });

    test('token flags decide proper nouns', () {
      final tokens = _tokenize([
        RawBlock('Yesterday Washington announced extraordinary measures.'),
      ]);
      final h = _en();
      final byText = {for (final t in tokens) t.text: t};
      expect(byText['Washington']!.isProperNoun, isTrue);
      expect(h.hyphenate(byText['Washington']!), isNull);
      expect(h.hyphenate(byText['extraordinary']!), isNotNull);
      expect(h.hyphenate(byText['Yesterday']!), isNotNull, reason: 'opener');
    });

    test('free text (the settings sample)', () {
      final out = _en().hyphenateText(
        'Understanding is extraordinary. Remarkable Washington representatives.',
      );
      expect(
        _show(out),
        'Un-der-stand-ing is ex-tra-or-di-nary. Re-mark-able Washington '
        'representatives.',
      );
    });
  });

  group('language detection', () {
    test('English and Turkish books', () {
      expect(detectBookLanguage(_englishBook()), 'en');
      expect(detectBookLanguage(_turkishBook()), 'tr');
    });

    test('other bundled languages', () {
      String? detect(String text) => detectBookLanguage(
        _tokenize([for (var i = 0; i < 6; i++) RawBlock(text)]),
      );
      expect(
        detect(
          'Der Mann und die Frau gingen mit dem Hund auf den Berg, und es war '
          'nicht kalt, aber sie hatten auch keine Zeit für eine Pause.',
        ),
        'de',
      );
      expect(
        detect(
          'Le gouvernement a annoncé que les mesures seront prises dans les '
          'prochains jours, et il est clair que la situation est grave pour '
          'une partie de la population qui ne peut pas attendre.',
        ),
        'fr',
      );
      expect(
        detect(
          'El gobierno anunció que los cambios para las familias se harán '
          'con cuidado, pero la gente del pueblo no está contenta y por eso '
          'sus vecinos fueron al centro de la ciudad.',
        ),
        'es',
      );
    });

    test('too little text or an unsupported language gives nothing', () {
      expect(detectBookLanguage(const []), isNull);
      expect(
        detectBookLanguage(_tokenize([RawBlock('Hello there friend.')])),
        isNull,
      );
      expect(
        detectBookLanguage(
          _tokenize([
            for (var i = 0; i < 10; i++)
              RawBlock(
                'Мы шли по улице и говорили о том, что будет завтра, когда '
                'солнце снова встанет над городом.',
              ),
          ]),
        ),
        isNull,
      );
    });

    test('per-book cache, declared language wins', () {
      final tokens = _englishBook();
      final a = BookHyphenator.forTokens(tokens);
      expect(a?.language, 'en');
      expect(BookHyphenator.forTokens(tokens), same(a));
      expect(BookHyphenator.forTokens(tokens, language: 'tr')?.language, 'tr');
      expect(BookHyphenator.forTokens(tokens, language: 'ru')?.language, 'en');
    });
  });

  group('display offset map', () {
    test('identity', () {
      const m = DisplayOffsetMap.identity;
      for (var i = 0; i < 20; i++) {
        expect(m.toSource(i), i);
        expect(m.toDisplayStart(i), i);
        expect(m.toDisplayEnd(i), i);
      }
      expect(m.sourceText('abc'), 'abc');
    });

    test('round-trips every offset for random insertions', () {
      final rnd = math.Random(11);
      for (var trial = 0; trial < 200; trial++) {
        final source = String.fromCharCodes(
          List.generate(1 + rnd.nextInt(40), (_) => 0x61 + rnd.nextInt(26)),
        );
        final display = StringBuffer();
        final inserted = <int>[];
        for (var i = 0; i <= source.length; i++) {
          while (rnd.nextDouble() < 0.25) {
            inserted.add(display.length);
            display.write(rnd.nextBool() ? kSoftHyphen : '￼');
          }
          if (i < source.length) display.write(source[i]);
        }
        final d = display.toString();
        final m = DisplayOffsetMap(inserted);
        expect(m.sourceText(d), source);
        for (var s = 0; s <= source.length; s++) {
          final a = m.toDisplayStart(s);
          final b = m.toDisplayEnd(s);
          expect(m.toSource(a), s);
          expect(m.toSource(b), s);
          expect(a, greaterThanOrEqualTo(b));
          if (s < source.length) {
            expect(d[a], source[s], reason: 'start lands on the character');
            expect(m.isInserted(a), isFalse);
          }
          if (s > 0) {
            expect(d[b - 1], source[s - 1], reason: 'end follows the char');
          }
        }
        // Any source range maps to a display range whose text, minus the
        // inserted characters, is the source range.
        for (var k = 0; k < 10; k++) {
          final x = rnd.nextInt(source.length + 1);
          final y = x + rnd.nextInt(source.length - x + 1);
          final a = m.toDisplayStart(x);
          final b = m.toDisplayEnd(y);
          if (y > x) {
            final inside = StringBuffer();
            for (var i = a; i < b; i++) {
              if (!m.isInserted(i)) inside.write(d[i]);
            }
            expect(inside.toString(), source.substring(x, y));
          }
        }
      }
    });

    test('display ranges skip indent placeholders, keep soft hyphens', () {
      // "ab cd" displayed as "a­b\n￼cd" (wrap before "cd").
      const d = 'a­b\n￼cd';
      final m = DisplayOffsetMap([1, 4]);
      expect(m.sourceText(d), 'ab\ncd');
      expect(m.displayRanges(d, 0, 5), [(0, 4), (5, 7)]);
      expect(m.displayRanges(d, 0, 2), [(0, 3)]);
      expect(m.displayRanges(d, 3, 5), [(5, 7)]);
      expect(m.displayRanges(d, 2, 2), isEmpty);
    });
  });

  group('composed paragraphs', () {
    test('hyphenation inserts only soft hyphens; tokens map exactly', () {
      final tokens = _englishBook();
      final paragraphs = ReaderContext.paragraphs(tokens);
      for (final slice in paragraphs.skip(1).take(5)) {
        final composed = composeParagraph(
          tokens: tokens,
          start: slice.startToken,
          end: slice.endToken,
          style: _body,
          hyphenator: _en(),
        );
        final plain = composed.span.toPlainText();
        final index = composed.charIndex;
        expect(plain.contains(kSoftHyphen), isTrue);
        expect(plain.replaceAll(kSoftHyphen, ''), slice.text);
        expect(index.offsets.sourceText(plain), slice.text);
        for (var t = slice.startToken; t < slice.endToken; t++) {
          final i = t - slice.startToken;
          final shown = plain.substring(index.starts[i], index.ends[i]);
          expect(shown.replaceAll(kSoftHyphen, ''), tokens[t].text);
          expect(index.tokenAtChar(index.starts[i]), t);
          expect(index.tokenAtChar(index.ends[i] - 1), t);
          // Source ↔ display agree on token boundaries.
          final src = index.offsets.toSource(index.starts[i]);
          expect(index.offsets.toDisplayStart(src), index.starts[i]);
          expect(
            index.offsets.toDisplayEnd(index.offsets.toSource(index.ends[i])),
            index.ends[i],
          );
        }
        final sel = index.charSelection(slice.startToken, slice.endToken);
        expect(sel.textInside(plain).replaceAll(kSoftHyphen, ''), slice.text);
      }
    });

    test('the last word of a paragraph is never broken', () {
      final tokens = _tokenize([
        RawBlock('They admired the extraordinary representatives'),
      ]);
      final composed = composeParagraph(
        tokens: tokens,
        start: 0,
        end: tokens.length,
        style: _body,
        hyphenator: _en(),
      );
      final plain = composed.span.toPlainText();
      expect(
        _show(plain),
        'They ad-mired the ex-tra-or-di-nary representatives',
      );
    });

    test('without a hyphenator nothing changes', () {
      final tokens = _englishBook(paragraphs: 3);
      final slice = ReaderContext.paragraphs(tokens)[1];
      final composed = composeParagraph(
        tokens: tokens,
        start: slice.startToken,
        end: slice.endToken,
        style: _body,
      );
      expect(composed.span.toPlainText(), slice.text);
      expect(composed.charIndex.offsets.isIdentity, isTrue);
      final plain = TokenCharIndex.forTokens(
        tokens,
        slice.startToken,
        slice.endToken,
      );
      expect(composed.charIndex.starts, plain.starts);
      expect(composed.charIndex.ends, plain.ends);
    });

    test('an indent placeholder is in the map too', () {
      final tokens = _englishBook(paragraphs: 2);
      final slice = ReaderContext.paragraphs(tokens)[1];
      final composed = composeParagraph(
        tokens: tokens,
        start: slice.startToken,
        end: slice.endToken,
        style: _body,
        indent: 16,
        hyphenator: _en(),
      );
      final plain = composed.span.toPlainText();
      expect(plain.codeUnitAt(0), 0xFFFC);
      expect(composed.charIndex.offsets.sourceText(plain), slice.text);
      expect(composed.charIndex.offsets.toDisplayStart(0), 1);
    });

    test('the layout really breaks at soft hyphens and draws a hyphen', () {
      final tokens = _tokenize([
        RawBlock('the extraordinary understanding of hyphenation'),
      ]);
      final composed = composeParagraph(
        tokens: tokens,
        start: 0,
        end: tokens.length,
        style: _body,
        hyphenator: _en(),
      );
      final plain = composed.span.toPlainText();
      final tp = TextPainter(
        text: composed.span,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 100);
      addTearDown(tp.dispose);
      final unbroken = TextPainter(
        text: TextSpan(text: plain.replaceAll(kSoftHyphen, ''), style: _body),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 100);
      addTearDown(unbroken.dispose);
      // Some line ends right after a soft hyphen, mid-word.
      var midWord = 0;
      for (var offset = 0; offset < plain.length;) {
        final line = tp.getLineBoundary(TextPosition(offset: offset));
        if (line.end <= offset) break;
        if (line.end < plain.length &&
            plain.codeUnitAt(line.end - 1) == kSoftHyphenUnit) {
          midWord++;
        }
        offset = line.end;
      }
      expect(midWord, greaterThan(0));
      // The hyphenated text fills lines better than the unbroken one.
      expect(
        tp.computeLineMetrics().length,
        lessThanOrEqualTo(unbroken.computeLineMetrics().length),
      );
    });
  });

  group('paged layout with hyphenation', () {
    test('off: token→page mapping is exactly the unhyphenated layout', () {
      final tokens = _englishBook();
      final plain = _layout(tokens);
      final off = _layout(tokens, typography: _typo());
      addTearDown(plain.dispose);
      addTearDown(off.dispose);
      final a = _pages(plain), b = _pages(off);
      expect(b.length, a.length);
      for (var i = 0; i < a.length; i++) {
        expect(b[i].startToken, a[i].startToken);
        expect(b[i].endToken, a[i].endToken);
        expect(
          [for (final l in b[i].lines) (l.startToken, l.endToken, l.top)],
          [for (final l in a[i].lines) (l.startToken, l.endToken, l.top)],
        );
      }
      for (var p = 0; p < plain.paragraphs.length; p++) {
        expect(
          off.paragraph(p).painter.plainText.contains(kSoftHyphen),
          isFalse,
        );
        expect(off.paragraph(p).offsets.isIdentity, isTrue);
      }
      for (var t = 0; t < tokens.length; t += 7) {
        expect(off.refForToken(t), plain.refForToken(t));
      }
    });

    test('on, unknown language: identical to off', () {
      final tokens = _tokenize([
        for (var i = 0; i < 12; i++)
          RawBlock(
            'Мы шли по улице и говорили о том, что будет завтра, когда '
            'солнце снова встанет над городом и все проснутся.',
          ),
      ]);
      final on = _layout(tokens, hyphenate: true);
      final off = _layout(tokens);
      addTearDown(on.dispose);
      addTearDown(off.dispose);
      expect(
        [for (final p in _pages(on)) p.startToken],
        [for (final p in _pages(off)) p.startToken],
      );
    });

    test('on: pages still cover every token in order, headings intact', () {
      final tokens = _englishBook();
      final on = _layout(tokens, hyphenate: true);
      final off = _layout(tokens);
      addTearDown(on.dispose);
      addTearDown(off.dispose);
      final pages = _pages(on);
      expect(pages.first.startToken, 0);
      for (var i = 1; i < pages.length; i++) {
        expect(
          pages[i].startToken,
          greaterThanOrEqualTo(pages[i - 1].startToken),
        );
        expect(pages[i].startToken, lessThanOrEqualTo(pages[i - 1].endToken));
      }
      expect(pages.last.endToken, tokens.length);
      expect(
        pages.length,
        lessThanOrEqualTo(_pages(off).length),
        reason: 'hyphenation never needs more lines',
      );
      // Headings are never hyphenated; body paragraphs are.
      expect(on.paragraph(0).painter.plainText.contains(kSoftHyphen), isFalse);
      expect(on.paragraph(1).painter.plainText.contains(kSoftHyphen), isTrue);
      // Every token of every paragraph maps onto its own characters.
      for (var p = 0; p < on.paragraphs.length; p++) {
        final laid = on.paragraph(p);
        final text = laid.painter.plainText;
        final slice = on.paragraphs[p];
        expect(laid.offsets.sourceText(text), slice.text);
        for (var t = slice.startToken; t < slice.endToken; t++) {
          final r = laid.charRangeOf(t);
          expect(
            text.substring(r.start, r.end).replaceAll(kSoftHyphen, ''),
            tokens[t].text,
          );
        }
      }
    });

    /// The first token whose word the layout broke across two lines, with
    /// its paragraph, or null.
    (int, int)? brokenWord(BookLayout layout) {
      for (var p = 0; p < layout.paragraphs.length; p++) {
        final laid = layout.paragraph(p);
        final text = laid.painter.plainText;
        for (final line in laid.lines.skip(1)) {
          final c = line.firstChar;
          if (c > 0 && text.codeUnitAt(c - 1) == kSoftHyphenUnit) {
            return (p, laid.tokenAtChar(c));
          }
        }
      }
      return null;
    }

    test('a highlight on a hyphenated word covers both halves', () {
      final tokens = _englishBook();
      final layout = _layout(
        tokens,
        hyphenate: true,
        page: const Size(200, 600),
      );
      addTearDown(layout.dispose);
      final (p, token) = brokenWord(layout)!;
      final laid = layout.paragraph(p);
      final r = laid.charRangeOf(token);
      final boxes = mergeLineBoxes(
        laid.painter.getBoxesForSelection(
          TextSelection(baseOffset: r.start, extentOffset: r.end),
        ),
      );
      expect(boxes, hasLength(2), reason: 'one rect on each line');
      expect(boxes[1].top, greaterThan(boxes[0].top));
      // Each half is as wide as its letters (10 px each), and the first
      // half reaches the line end where the hyphen is drawn.
      final text = laid.painter.plainText;
      final lineBreak = laid.lines
          .firstWhere((l) => l.firstChar > r.start && l.firstChar < r.end)
          .firstChar;
      final tail = text.substring(lineBreak, r.end).replaceAll(kSoftHyphen, '');
      expect(boxes[1].width, closeTo(tail.length * 10.0, 0.5));
      expect(boxes[0].right, greaterThan(150));

      // Through the page painter's geometry too.
      const frame = PageFrame(
        size: Size(240, 660),
        content: Rect.fromLTWH(20, 30, 200, 600),
        headerBaseline: 15,
        footerBaseline: 645,
      );
      final ref = layout.refForToken(token);
      final page = layout.page(ref);
      final rects = pageRangeRects(layout, page, frame, token, token + 1);
      if (page.containsToken(token) &&
          page.slots.any((s) => s.paragraph == p)) {
        expect(rects, isNotEmpty);
      }

      // A tap on the second half hits the same word.
      final second = laid.painter.getPositionForOffset(
        Offset(boxes[1].left + 5, boxes[1].center.dy),
      );
      expect(laid.tokenAtChar(second.offset), token);
      final first = laid.painter.getPositionForOffset(
        Offset(boxes[0].left + 5, boxes[0].center.dy),
      );
      expect(laid.tokenAtChar(first.offset), token);
    });

    test('a word hyphenated across a page break highlights on both', () {
      final tokens = _englishBook(paragraphs: 30);
      final layout = _layout(tokens, hyphenate: true);
      addTearDown(layout.dispose);
      const frame = PageFrame(
        size: Size(240, 180),
        content: Rect.fromLTWH(20, 30, 200, 120),
        headerBaseline: 15,
        footerBaseline: 165,
      );
      final pages = _pages(layout);
      var checked = 0;
      for (var i = 0; i + 1 < pages.length; i++) {
        final last = pages[i].slots.last;
        final next = pages[i + 1].slots.first;
        if (last.paragraph != next.paragraph) continue;
        final laid = layout.paragraph(last.paragraph);
        final text = laid.painter.plainText;
        final split = laid.lines.firstWhere(
          (l) => (l.top - next.sourceTop).abs() < 0.5,
        );
        if (split.firstChar == 0 ||
            text.codeUnitAt(split.firstChar - 1) != kSoftHyphenUnit) {
          continue;
        }
        final token = laid.tokenAtChar(split.firstChar);
        final before = pageRangeRects(
          layout,
          pages[i],
          frame,
          token,
          token + 1,
        );
        final after = pageRangeRects(
          layout,
          pages[i + 1],
          frame,
          token,
          token + 1,
        );
        expect(before, hasLength(1), reason: 'first half on page $i');
        expect(after, hasLength(1), reason: 'second half on page ${i + 1}');
        expect(
          before.single.bottom,
          lessThanOrEqualTo(frame.content.bottom + 1),
        );
        // On the first line of the next page (one 15 px line).
        expect(
          after.single.top,
          inInclusiveRange(frame.content.top, frame.content.top + 15),
        );
        checked++;
      }
      expect(checked, greaterThan(0), reason: 'the book has such a page');
    });

    test('search hits across a hyphen break light both halves', () {
      final tokens = _englishBook();
      final layout = _layout(
        tokens,
        hyphenate: true,
        page: const Size(200, 600),
      );
      addTearDown(layout.dispose);
      final (p, token) = brokenWord(layout)!;
      final laid = layout.paragraph(p);
      final word = tokens[token].text.replaceAll(
        RegExp(r'[^\p{L}]', unicode: true),
        '',
      );
      final rects = searchMatchRects(laid, foldForSearch(word));
      final r = laid.charRangeOf(token);
      final wordBoxes = mergeLineBoxes(
        laid.painter.getBoxesForSelection(
          TextSelection(baseOffset: r.start, extentOffset: r.end),
        ),
      );
      final lines = mergeLineBoxes([
        for (final x in rects)
          TextBox.fromLTRBD(
            x.left,
            x.top,
            x.right,
            x.bottom,
            TextDirection.ltr,
          ),
      ]);
      expect(
        lines.where(
          (l) => wordBoxes.any((w) => (w.center.dy - l.center.dy).abs() < 1),
        ),
        hasLength(2),
      );
      // A phrase ending inside the broken word, and one starting there.
      final firstHalf = laid.painter.plainText
          .substring(r.start, r.end)
          .split(kSoftHyphen)
          .first;
      final prefix = searchMatchRects(laid, foldForSearch(firstHalf));
      expect(prefix, isNotEmpty);
      for (final x in prefix) {
        expect(x.width, greaterThan(0));
      }
    });
  });

  group('verse search highlights', () {
    List<Token> poem() => _tokenize([
      RawBlock('The poem below.'),
      RawBlock(
        'Shall I compare thee\n'
        'to a summer day that lingers long beyond the evening light and '
        'never fades away\n'
        'Thou art more lovely',
      ),
    ]);

    test('a match across a wrapped verse line highlights fully', () {
      final tokens = poem();
      final layout = _layout(tokens, page: const Size(200, 600));
      addTearDown(layout.dispose);
      final laid = layout.paragraph(1);
      final text = laid.painter.plainText;
      expect(text.contains('\n￼'), isTrue, reason: 'the line wraps');
      // Find the words either side of the first wrap.
      final wrap = text.indexOf('\n￼');
      final before = laid.tokenAtChar(wrap - 1);
      final after = laid.tokenAtChar(wrap + 2);
      final phrase = '${tokens[before].text} ${tokens[after].text}';
      // The old behaviour: no match in the laid-out text.
      expect(foldForSearch(text).contains(foldForSearch(phrase)), isFalse);
      final rects = searchMatchRects(laid, foldForSearch(phrase));
      expect(rects.length, greaterThanOrEqualTo(2));
      final lines = {for (final r in rects) r.top.round()};
      expect(lines, hasLength(2), reason: 'both lines lit');
      final bRange = laid.charRangeOf(before), aRange = laid.charRangeOf(after);
      final bBox = laid.painter
          .getBoxesForSelection(
            TextSelection(baseOffset: bRange.start, extentOffset: bRange.end),
          )
          .single;
      final aBox = laid.painter
          .getBoxesForSelection(
            TextSelection(baseOffset: aRange.start, extentOffset: aRange.end),
          )
          .single;
      expect(
        rects.any(
          (r) => r.left <= bBox.left + 0.5 && r.right >= bBox.right - 0.5,
        ),
        isTrue,
      );
      expect(
        rects.any(
          (r) => r.left <= aBox.left + 0.5 && r.right >= aBox.right - 0.5,
        ),
        isTrue,
      );
      // The hanging indent itself is never washed.
      for (final r in rects) {
        if ((r.top - aBox.top).abs() < 1) {
          expect(r.left, greaterThanOrEqualTo(aBox.left - 0.5));
        }
      }
    });

    test('a match across a hard line break highlights fully', () {
      final tokens = poem();
      final layout = _layout(tokens, page: const Size(400, 600));
      addTearDown(layout.dispose);
      final laid = layout.paragraph(1);
      final rects = searchMatchRects(laid, foldForSearch('compare thee to a'));
      expect({for (final r in rects) r.top.round()}, hasLength(2));
      final rects2 = searchMatchRects(laid, foldForSearch('away thou art'));
      expect({for (final r in rects2) r.top.round()}, hasLength(2));
    });

    test('single-line matches still work, case and dotted i folded', () {
      final tokens = _tokenize([
        RawBlock('İstanbul is lovely and ISTANBUL is old.'),
      ]);
      final layout = _layout(tokens, page: const Size(400, 600));
      addTearDown(layout.dispose);
      final rects = searchMatchRects(
        layout.paragraph(0),
        foldForSearch('istanbul'),
      );
      expect(rects, hasLength(2));
      expect(searchMatchRects(layout.paragraph(0), ''), isEmpty);
      expect(searchMatchRects(layout.paragraph(0), 'zzz'), isEmpty);
    });

    test('verse is never hyphenated', () {
      final tokens = poem();
      final layout = _layout(
        tokens,
        hyphenate: true,
        page: const Size(200, 600),
      );
      addTearDown(layout.dispose);
      expect(
        layout.paragraph(1).painter.plainText.contains(kSoftHyphen),
        isFalse,
      );
    });
  });

  group('settings', () {
    test('auto follows justify; explicit choices stick', () {
      expect(bookHyphenates(const AppSettings()), isFalse);
      expect(bookHyphenates(const AppSettings(bookJustify: true)), isTrue);
      expect(
        bookHyphenates(
          const AppSettings(
            bookJustify: true,
            bookHyphenation: BookHyphenation.off,
          ),
        ),
        isFalse,
      );
      expect(
        bookHyphenates(const AppSettings(bookHyphenation: BookHyphenation.on)),
        isTrue,
      );
    });

    test('migration: absent → auto; bools and names accepted', () {
      final legacy = AppSettings.fromJson({'bookJustify': true});
      expect(legacy.bookHyphenation, BookHyphenation.auto);
      expect(bookHyphenates(legacy), isTrue);
      expect(
        AppSettings.fromJson({'bookHyphenation': false}).bookHyphenation,
        BookHyphenation.off,
      );
      expect(
        AppSettings.fromJson({'bookHyphenation': true}).bookHyphenation,
        BookHyphenation.on,
      );
      expect(
        AppSettings.fromJson({'bookHyphenation': 'garbage'}).bookHyphenation,
        BookHyphenation.auto,
      );
      const s = AppSettings(bookHyphenation: BookHyphenation.off);
      final back = AppSettings.decode(jsonEncode(s.toJson()));
      expect(back.bookHyphenation, BookHyphenation.off);
      expect(
        s.copyWith(bookJustify: true).bookHyphenation,
        BookHyphenation.off,
      );
    });

    test('typography carries the flag and relayouts on change', () {
      expect(_typo(hyphenate: true), isNot(_typo()));
      expect(_typo(hyphenate: true), _typo(hyphenate: true));
      expect(_typo(hyphenate: true).hashCode, _typo(hyphenate: true).hashCode);
    });
  });

  group('scrolling surface', () {
    Future<(String, TokenCharIndex)> pump(
      WidgetTester tester,
      AppSettings settings,
      List<Token> tokens,
      ParagraphSlice slice,
    ) async {
      TokenCharIndex? index;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 220,
              child: BookParagraphText(
                slice: slice,
                tokens: tokens,
                settings: settings,
                color: Colors.black,
                textKey: key,
                decorate: (text, i) {
                  index = i;
                  return text;
                },
              ),
            ),
          ),
        ),
      );
      final rp = key.currentContext!.findRenderObject()! as RenderParagraph;
      return (rp.text.toPlainText(), index!);
    }

    testWidgets('hyphenates when on, maps offsets for the tile painters', (
      tester,
    ) async {
      final tokens = _englishBook(paragraphs: 3);
      final slice = ReaderContext.paragraphs(tokens)[1];
      final (text, index) = await pump(
        tester,
        const AppSettings(bookJustify: true),
        tokens,
        slice,
      );
      expect(text.contains(kSoftHyphen), isTrue);
      expect(index.offsets.sourceText(text), slice.text);
      final sel = index.charSelection(
        slice.startToken + 1,
        slice.startToken + 3,
      );
      expect(
        sel.textInside(text).replaceAll(kSoftHyphen, ''),
        '${tokens[slice.startToken + 1].text} ${tokens[slice.startToken + 2].text}',
      );
    });

    testWidgets('plain text when off, and for headings', (tester) async {
      final tokens = _englishBook(paragraphs: 3);
      final paragraphs = ReaderContext.paragraphs(tokens);
      final (text, index) = await pump(
        tester,
        const AppSettings(
          bookJustify: true,
          bookHyphenation: BookHyphenation.off,
        ),
        tokens,
        paragraphs[1],
      );
      expect(text, paragraphs[1].text);
      expect(index.offsets.isIdentity, isTrue);
      final (heading, _) = await pump(
        tester,
        const AppSettings(bookJustify: true),
        tokens,
        paragraphs[0],
      );
      expect(heading, paragraphs[0].text);
    });
  });
}
