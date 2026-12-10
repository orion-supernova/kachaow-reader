import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/paged/page_turn.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';

/// A deterministic book: [chapters] chapters, each a heading and
/// [paras] paragraphs of varying length.
List<Token> _book({int chapters = 3, int paras = 12, bool headings = true}) {
  final rnd = math.Random(7);
  final blocks = <RawBlock>[];
  for (var c = 0; c < chapters; c++) {
    if (headings)
      blocks.add(RawBlock('Chapter ${c + 1}', kind: BlockKind.heading));
    for (var p = 0; p < paras; p++) {
      final n = 4 + rnd.nextInt(70);
      final words = List.generate(n, (i) => 'w${c}x${p}y$i');
      blocks.add(RawBlock('${words.join(' ')}.'));
    }
  }
  return Tokenizer(FrequencySet(const ['the'])).tokenize(blocks);
}

BookLayout _layout(
  List<Token> tokens, {
  double fontSize = 14,
  Size page = const Size(300, 420),
}) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  final body = TextStyle(fontSize: fontSize, height: 1.5);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: BookTypography(
      body: body,
      heading: body.copyWith(fontSize: fontSize * 1.4),
      textAlign: TextAlign.start,
      textScaler: TextScaler.noScaling,
      paragraphGap: fontSize * 0.7,
      headingGapAbove: fontSize * 1.8,
      headingGapBelow: fontSize * 1.1,
    ),
    pageSize: page,
  );
}

List<BookPage> _allPages(BookLayout layout) => [
  for (var s = 0; s < layout.sections.length; s++) ...layout.ensureSection(s),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('chapters', () {
    test('split at heading runs, front matter first, titles joined', () {
      final tokens = Tokenizer(FrequencySet(const [])).tokenize([
        RawBlock('A preface before any heading.'),
        RawBlock('Part One', kind: BlockKind.heading),
        RawBlock('The Beginning', kind: BlockKind.heading),
        RawBlock('Body of one.'),
        RawBlock('Part Two', kind: BlockKind.heading),
        RawBlock('Body of two.'),
      ]);
      final chapters = buildChapters(ReaderContext.paragraphs(tokens));
      expect(chapters, hasLength(3));
      expect(chapters[0].title, isNull);
      expect(chapters[1].title, 'Part One · The Beginning');
      expect(chapters[2].title, 'Part Two');
      expect(chapters.last.endToken, tokens.length);
      for (var i = 1; i < chapters.length; i++) {
        expect(chapters[i].startToken, chapters[i - 1].endToken);
      }
    });

    test('a heading-less book is one chapter, sliced for layout', () {
      final tokens = _book(chapters: 1, paras: 400, headings: false);
      final paragraphs = ReaderContext.paragraphs(tokens);
      final chapters = buildChapters(paragraphs);
      expect(chapters, hasLength(1));
      final sections = buildSections(chapters, paragraphs: paragraphs);
      expect(sections.length, (400 / kMaxParagraphsPerSection).ceil());
      expect(sections.every((s) => s.chapter == 0), isTrue);
    });
  });

  group('pagination', () {
    late List<Token> tokens;
    late BookLayout layout;

    setUp(() {
      tokens = _book();
      layout = _layout(tokens);
    });
    tearDown(() => layout.dispose());

    test('every token is on exactly one page, in order', () {
      final pages = _allPages(layout);
      expect(pages.first.startToken, 0);
      expect(pages.last.endToken, tokens.length);
      for (var i = 1; i < pages.length; i++) {
        expect(
          pages[i].startToken,
          pages[i - 1].endToken,
          reason: 'gap or overlap between pages ${i - 1} and $i',
        );
      }
    });

    test('no page overflows its text block', () {
      for (final page in _allPages(layout)) {
        for (final slot in page.slots) {
          expect(slot.top + slot.height, lessThanOrEqualTo(420 + 0.5));
        }
        for (var i = 1; i < page.lines.length; i++) {
          expect(
            page.lines[i].top,
            greaterThanOrEqualTo(page.lines[i - 1].top),
          );
        }
      }
    });

    test('a page only starts a section on a chapter boundary', () {
      for (final page in _allPages(layout)) {
        if (page.indexInSection != 0) continue;
        final chapter = layout.chapters[page.chapter];
        expect(chapter.containsToken(page.startToken), isTrue);
      }
    });

    test('headings are never stranded at the foot of a page', () {
      for (final page in _allPages(layout)) {
        final last = page.slots.last;
        final isLastParagraph = last.paragraph == layout.paragraphs.length - 1;
        if (layout.paragraphs[last.paragraph].isHeading) {
          expect(isLastParagraph, isTrue);
        }
      }
    });

    test('lines tile each page and map back to their tokens', () {
      for (final page in _allPages(layout)) {
        if (page.lines.isEmpty) continue;
        expect(page.lines.first.startToken, page.startToken);
        expect(page.lines.last.endToken, page.endToken);
      }
    });

    test('refForToken finds the page showing every token', () {
      for (var t = 0; t < tokens.length; t += 7) {
        final ref = layout.refForToken(t);
        expect(layout.page(ref).containsToken(t), isTrue, reason: 'token $t');
      }
    });

    test('next/previous walk the whole book both ways', () {
      final total = _allPages(layout).length;
      var ref = const PageRef(0, 0);
      var forward = 1;
      while (true) {
        final next = layout.next(ref);
        if (next == null) break;
        ref = next;
        forward++;
      }
      expect(forward, total);
      var back = 1;
      while (true) {
        final prev = layout.previous(ref);
        if (prev == null) break;
        ref = prev;
        back++;
      }
      expect(back, total);
      expect(ref, const PageRef(0, 0));
    });

    test('background pagination completes and numbers every page', () {
      final fresh = _layout(tokens);
      addTearDown(fresh.dispose);
      fresh.ensureSection(1);
      expect(fresh.isComplete, isFalse);
      expect(fresh.globalPageIndex(const PageRef(1, 0)), isNull);
      while (fresh.paginateNextPending(near: 1)) {}
      expect(fresh.isComplete, isTrue);
      expect(fresh.totalPages, _allPages(layout).length);
      expect(
        fresh.globalPageIndex(const PageRef(1, 0)),
        fresh.ensureSection(0).length,
      );
      expect(fresh.refForGlobalIndex(0), const PageRef(0, 0));
      final left = fresh.pagesLeftInChapter(const PageRef(0, 0));
      expect(left, fresh.ensureSection(0).length - 1);
    });

    test('a bigger font sets more pages', () {
      final big = _layout(tokens, fontSize: 22);
      addTearDown(big.dispose);
      expect(_allPages(big).length, greaterThan(_allPages(layout).length));
    });

    test('a bounded paragraph cache still paints any page', () {
      final small = BookLayout(
        tokens: tokens,
        paragraphs: layout.paragraphs,
        chapters: layout.chapters,
        typography: layout.typography,
        pageSize: layout.pageSize,
        cacheSize: 4,
      );
      addTearDown(small.dispose);
      final pages = _allPages(small);
      expect(pages.length, _allPages(layout).length);
      // Evicted paragraphs lay out again on demand, identically.
      final p = pages[pages.length ~/ 2].slots.first.paragraph;
      expect(small.paragraph(p).height, layout.paragraph(p).height);
    });
  });

  group('curl geometry', () {
    const size = Size(390, 800);

    test('the grabbed point lands exactly under the finger', () {
      final rnd = math.Random(3);
      for (var i = 0; i < 200; i++) {
        final grab = Offset(size.width, rnd.nextDouble() * size.height);
        final finger = Offset(
          -size.width + rnd.nextDouble() * size.width * 1.6,
          rnd.nextDouble() * size.height,
        );
        final g = curlFor(grab: grab, finger: finger, size: size);
        if (g == null) continue;
        final arc = g.distanceOf(grab);
        if (arc <= math.pi * g.radius) continue; // still on the cylinder
        // A point that has rolled over lies at −(s − πr) from the fold.
        final shown = g.origin - g.direction * (arc - math.pi * g.radius);
        expect((shown - finger).distance, lessThan(1e-6));
      }
    });

    test('flat when the finger is on the grab point', () {
      const grab = Offset(390, 700);
      expect(curlFor(grab: grab, finger: grab, size: size), isNull);
    });

    test('the canned end position turns the page fully away', () {
      const grab = Offset(390, 720);
      final g = curlFor(
        grab: grab,
        finger: fullyTurnedFinger(grab, size),
        size: size,
      )!;
      expect(isFullyTurned(g, size), isTrue);
    });

    test('grabs near the top or bottom snap to the corner', () {
      expect(grabPointFor(const Offset(200, 20), size), const Offset(390, 0));
      expect(
        grabPointFor(const Offset(200, 780), size),
        const Offset(390, 800),
      );
      expect(
        grabPointFor(const Offset(200, 400), size),
        const Offset(390, 400),
      );
    });
  });
}
