import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/annotations/annotation_painting.dart';
import 'package:kachaow_reader/features/reader/book_paragraph.dart';
import 'package:kachaow_reader/features/reader/book_search.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/page_painter.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';

List<Token> _tokenize(List<RawBlock> blocks) =>
    Tokenizer(FrequencySet(const [])).tokenize(blocks);

const _page = Size(300, 420);
const _body = TextStyle(fontSize: 14, height: 1.5);

BookLayout _layout(List<Token> tokens, {Size page = _page}) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: BookTypography(
      body: _body,
      heading: _body.copyWith(fontSize: 14 * 1.45, fontWeight: FontWeight.w700),
      textAlign: TextAlign.start,
      textScaler: TextScaler.noScaling,
      paragraphGap: 14 * 0.7,
      headingGapAbove: 14 * 1.8,
      headingGapBelow: 14 * 1.1,
    ),
    pageSize: page,
  );
}

List<BookPage> _allPages(BookLayout layout) => [
  for (var s = 0; s < layout.sections.length; s++) ...layout.ensureSection(s),
];

/// A short poem: three source lines, the second long enough to wrap at
/// 300px, between two prose paragraphs.
List<RawBlock> _poemBlocks() => [
  RawBlock('Prose before the poem sets the scene for it.'),
  RawBlock(
    'Shall I compare thee\n'
    'to a summer day that lingers long and golden over every field and '
    'river in the land\n'
    'Thou art more lovely',
  ),
  RawBlock('Prose after the poem.'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('paragraph text', () {
    test('a source line break is a newline, still one character', () {
      final tokens = _tokenize(_poemBlocks());
      final paragraphs = ReaderContext.paragraphs(tokens);
      final poem = paragraphs[1];
      expect(poem.hasLineBreaks, isTrue);
      expect(poem.text.split('\n'), hasLength(3));
      expect(poem.text.startsWith('Shall I compare thee\nto a summer'), isTrue);
      // Tokens joined by exactly one separator each.
      final words = [
        for (var t = poem.startToken; t < poem.endToken; t++) tokens[t].text,
      ];
      expect(poem.text.length, words.join(' ').length);
      expect(paragraphs[0].hasLineBreaks, isFalse);
    });

    test('structure flags reach the slice', () {
      final tokens = _tokenize([
        RawBlock('Title', kind: BlockKind.heading, level: 1, centered: true),
        RawBlock('Quoted words.', quote: true),
        RawBlock('After a break.', breakBefore: true),
        RawBlock('Sub', kind: BlockKind.heading, level: 3),
      ]);
      final p = ReaderContext.paragraphs(tokens);
      expect(p[0].isHeading, isTrue);
      expect(p[0].headingLevel, 1);
      expect(p[0].isCentered, isTrue);
      expect(p[1].isBlockquote, isTrue);
      expect(p[1].headingLevel, 0);
      expect(p[2].sectionBreakBefore, isTrue);
      expect(p[3].headingLevel, 3);
    });
  });

  group('search across a verse line break', () {
    late List<Token> tokens;
    late List<ParagraphSlice> paragraphs;
    setUp(() {
      tokens = _tokenize(_poemBlocks());
      paragraphs = ReaderContext.paragraphs(tokens);
    });

    test('a word after the break lands on its own token', () {
      final hits = searchBook(paragraphs, buildChapters(paragraphs), 'lovely');
      expect(hits, hasLength(1));
      expect(tokens[hits.single.token].text, 'lovely');
      final to = searchBook(paragraphs, buildChapters(paragraphs), 'to a');
      expect(tokens[to.single.token].text, 'to');
      expect(tokens[to.single.token].breaksLineBefore, isTrue);
    });

    test('a phrase spanning the break matches, snippet on one line', () {
      final hits = searchBook(
        paragraphs,
        buildChapters(paragraphs),
        'thee to a summer',
      );
      expect(hits, hasLength(1));
      expect(tokens[hits.single.token].text, 'thee');
      expect(hits.single.snippet.contains('\n'), isFalse);
      final s = hits.single;
      expect(
        s.snippet.substring(s.matchStart, s.matchStart + s.matchLength),
        'thee to a summer',
      );
    });
  });

  group('composed verse', () {
    test('a wrapped line continues on a hanging indent; maps stay exact', () {
      final tokens = _tokenize(_poemBlocks());
      final poem = ReaderContext.paragraphs(tokens)[1];
      const hang = 21.0;
      final wraps = verseWraps(
        tokens: tokens,
        start: poem.startToken,
        end: poem.endToken,
        style: _body,
        width: 300,
        hang: hang,
      );
      expect(wraps, isNotEmpty, reason: 'the long middle line wraps');
      // Wraps only inside the long source line, never at its own start.
      for (final w in wraps) {
        expect(tokens[w].breaksLineBefore, isFalse);
      }
      final composed = composeParagraph(
        tokens: tokens,
        start: poem.startToken,
        end: poem.endToken,
        style: _body,
        wraps: wraps,
        hang: hang,
      );
      expect(composed.placeholders, wraps.length);
      final plain = composed.span.toPlainText();
      final index = composed.charIndex;
      for (var t = poem.startToken; t < poem.endToken; t++) {
        final i = t - poem.startToken;
        expect(
          plain.substring(index.starts[i], index.ends[i]),
          tokens[t].text,
          reason: 'token $t maps onto its own characters',
        );
        expect(index.tokenAtChar(index.starts[i]), t);
      }
      final tp = TextPainter(
        text: composed.span,
        textDirection: TextDirection.ltr,
      )..setPlaceholderDimensions(composed.placeholderDimensions);
      tp.layout(maxWidth: 300);
      final wrapped = wraps.first - poem.startToken;
      final box = tp.getBoxesForSelection(
        TextSelection(
          baseOffset: index.starts[wrapped],
          extentOffset: index.ends[wrapped],
        ),
      );
      expect(box.first.left, closeTo(hang, 1.5), reason: 'hanging indent');
      final lineStart = index
          .starts[tokens.indexWhere((t) => t.text == 'Thou') - poem.startToken];
      final thou = tp.getBoxesForSelection(
        TextSelection(baseOffset: lineStart, extentOffset: lineStart + 4),
      );
      expect(thou.first.left, closeTo(0, 0.5), reason: 'source line at 0');
      tp.dispose();
    });

    test('plain token index treats a newline like a space', () {
      final tokens = _tokenize(_poemBlocks());
      final poem = ReaderContext.paragraphs(tokens)[1];
      final index = TokenCharIndex.forTokens(
        tokens,
        poem.startToken,
        poem.endToken,
      );
      for (var t = poem.startToken; t < poem.endToken; t++) {
        final i = t - poem.startToken;
        expect(
          poem.text.substring(index.starts[i], index.ends[i]),
          tokens[t].text,
        );
      }
      final sel = index.charSelection(poem.startToken + 3, poem.startToken + 5);
      expect(sel.textInside(poem.text), 'thee\nto');
    });
  });

  group('paged layout', () {
    test('verse keeps its lines; highlights land on the right words', () {
      final tokens = _tokenize(_poemBlocks());
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      final laid = layout.paragraph(1);
      final text = laid.painter.plainText;
      expect('\n'.allMatches(text).length, greaterThanOrEqualTo(3));
      // 3 source lines, the middle one wrapped at least once.
      expect(laid.lines.length, greaterThanOrEqualTo(4));
      for (
        var t = layout.paragraphs[1].startToken;
        t < layout.paragraphs[1].endToken;
        t++
      ) {
        final r = laid.charRangeOf(t);
        expect(text.substring(r.start, r.end), tokens[t].text);
      }
      // Every line of the page starts at a real word.
      final page = layout.page(const PageRef(0, 0));
      for (final line in page.lines) {
        expect(tokens[line.startToken].text.trim(), isNotEmpty);
      }
      final thou = tokens.indexWhere((t) => t.text == 'Thou');
      expect(
        page.lines.where((l) => l.startToken == thou),
        hasLength(1),
        reason: 'the third source line starts a page line of its own',
      );
      // A highlight on "Thou" paints one rect at the left edge.
      const frame = PageFrame(
        size: Size(340, 500),
        content: Rect.fromLTWH(20, 40, 300, 420),
        headerBaseline: 20,
        footerBaseline: 480,
      );
      final rects = pageRangeRects(layout, page, frame, thou, thou + 1);
      expect(rects, hasLength(1));
      expect(rects.single.left, closeTo(20, 0.5));
    });

    test('a block quotation is indented on both sides and set smaller', () {
      final tokens = _tokenize([
        RawBlock('Plain prose ' * 4),
        RawBlock('Quoted prose ' * 4, quote: true),
        RawBlock('Second quoted paragraph.', quote: true),
      ]);
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      final quote = layout.paragraph(1);
      final inset = layout.typography.quoteInsetPx;
      expect(quote.dx, inset);
      expect(quote.painter.width, closeTo(_page.width - inset * 2, 0.01));
      expect(layout.paragraph(0).dx, 0);
      final page = layout.page(const PageRef(0, 0));
      final gapBetweenQuotes =
          page.slots[2].top - (page.slots[1].top + page.slots[1].height);
      final gapBeforeQuote =
          page.slots[1].top - (page.slots[0].top + page.slots[0].height);
      expect(gapBetweenQuotes, lessThan(gapBeforeQuote));
    });

    test('a centred paragraph is centred', () {
      final tokens = _tokenize([RawBlock('For my mother', centered: true)]);
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      final laid = layout.paragraph(0);
      final box = laid.painter.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: 3),
      );
      expect(box.first.left, greaterThan(40));
    });

    test('heading sizes scale by level', () {
      final tokens = _tokenize([
        RawBlock('Part', kind: BlockKind.heading, level: 1),
        RawBlock('Body text here.'),
        RawBlock('Section', kind: BlockKind.heading, level: 2),
        RawBlock('Body text here.'),
        RawBlock('Aside', kind: BlockKind.heading, level: 4),
        RawBlock('Body text here.'),
      ]);
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      double h(int p) => layout.paragraph(p).lines.first.height;
      expect(h(0), greaterThan(h(2)));
      expect(h(2), greaterThan(h(4)));
      // Only level-1 headings open chapters (and so pages); the deeper ones
      // run on in the same page.
      expect(layout.chapters, hasLength(1));
      expect(_allPages(layout), hasLength(1));
    });

    test('a scene break draws an ornament mid-page, never at a page head', () {
      final tokens = _tokenize([
        for (var i = 0; i < 3; i++) RawBlock('Scene one prose. ' * 2),
        RawBlock('Scene two begins here.', breakBefore: true),
        for (var i = 0; i < 40; i++) RawBlock('Filler prose line $i. ' * 3),
        RawBlock('Scene three begins.', breakBefore: true),
      ]);
      final layout = _layout(tokens);
      addTearDown(layout.dispose);
      final pages = _allPages(layout);
      final first = pages.first;
      expect(first.ornaments, hasLength(1));
      final sceneTwo = first.slots.firstWhere((s) => s.paragraph == 3);
      final prev = first.slots.firstWhere((s) => s.paragraph == 2);
      final y = first.ornaments.single;
      expect(y, greaterThan(prev.top + prev.height));
      expect(y, lessThan(sceneTwo.top));
      expect(
        sceneTwo.top - (prev.top + prev.height),
        greaterThan(layout.typography.paragraphGap * 2),
      );
      // Wherever a break falls at the head of a page, no ornament is drawn.
      for (final page in pages) {
        final top = layout.paragraphs[page.slots.first.paragraph];
        if (top.sectionBreakBefore && page.slots.first.sourceTop == 0) {
          expect(
            page.ornaments.where((o) => o < page.slots.first.top),
            isEmpty,
            reason: 'an ornament never sits alone at the top of a page',
          );
        }
      }
    });

    test('an ornament that would head a page drops to plain space', () {
      // Fill the first page exactly so the break lands at the next head.
      final tokens = _tokenize([
        for (var i = 0; i < 60; i++) RawBlock('Line $i of prose.'),
        RawBlock('After the break.', breakBefore: true),
      ]);
      final layout = _layout(tokens, page: const Size(300, 200));
      addTearDown(layout.dispose);
      final pages = _allPages(layout);
      final p = pages.indexWhere(
        (pg) => pg.slots.any((s) => s.paragraph == 60),
      );
      final page = pages[p];
      final slot = page.slots.firstWhere((s) => s.paragraph == 60);
      // Six one-line paragraphs fill a 200px page, so paragraph 60 heads
      // page 11.
      expect(p, 10);
      expect(identical(slot, page.slots.first), isTrue);
      expect(page.ornaments, isEmpty);
      expect(slot.top, greaterThan(0), reason: 'plain space instead');
    });
  });

  group('chapters', () {
    test('split only at the shallowest level; deeper heads nest', () {
      final tokens = _tokenize([
        RawBlock('Preface text.'),
        RawBlock('Part One', kind: BlockKind.heading, level: 1),
        RawBlock('Intro to part one.'),
        RawBlock('Chapter A', kind: BlockKind.heading, level: 2),
        RawBlock('Body A.'),
        RawBlock('A detail', kind: BlockKind.heading, level: 3),
        RawBlock('Body A2.'),
        RawBlock('Chapter B', kind: BlockKind.heading, level: 2),
        RawBlock('Body B.'),
        RawBlock('Part Two', kind: BlockKind.heading, level: 1),
        RawBlock('Body two.'),
      ]);
      final paragraphs = ReaderContext.paragraphs(tokens);
      final chapters = buildChapters(paragraphs);
      expect(chapters.map((c) => c.title), [null, 'Part One', 'Part Two']);
      expect(chapters[1].level, 1);
      expect(chapters[1].subheadings.map((h) => (h.title, h.level)), [
        ('Chapter A', 2),
        ('A detail', 3),
        ('Chapter B', 2),
      ]);
      expect(chapters[2].subheadings, isEmpty);
      expect(tokens[chapters[1].subheadings.first.startToken].text, 'Chapter');
    });

    test('a book of level-2 headings splits at level 2', () {
      final tokens = _tokenize([
        RawBlock('One', kind: BlockKind.heading, level: 2),
        RawBlock('Body.'),
        RawBlock('Two', kind: BlockKind.heading, level: 2),
        RawBlock('Body.'),
      ]);
      final chapters = buildChapters(ReaderContext.paragraphs(tokens));
      expect(chapters.map((c) => c.title), ['One', 'Two']);
      expect(chapters.first.level, 2);
    });
  });
}
