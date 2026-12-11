import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/core/theme/app_icons.dart';
import 'package:kachaow_reader/core/theme/ka_theme.dart';
import 'package:kachaow_reader/features/reader/audio_narrator.dart';
import 'package:kachaow_reader/features/reader/figures/book_figures.dart';
import 'package:kachaow_reader/features/reader/figures/figure_view.dart';
import 'package:kachaow_reader/features/reader/paged/book_layout.dart';
import 'package:kachaow_reader/features/reader/reader_context.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/l10n/app_localizations.dart';
import 'package:kachaow_reader/models/app_settings.dart';
import 'package:kachaow_reader/models/book_figure.dart';
import 'package:kachaow_reader/models/token.dart';

/// Picture sizes that stress the layout: tall plates, wide panoramas,
/// small vignettes, a square, one with a long caption.
const _shapes = [
  (400, 2400, null),
  (3000, 400, 'A panorama of the harbour at dawn.'),
  (90, 60, null),
  (
    800,
    800,
    'The square. A caption long enough to wrap over several '
        'lines of the page, and then some more words so that it runs on '
        'and on past where a caption usually stops, testing the clamp on '
        'its height, and the picture squeezing up above it to make room.',
  ),
  (600, 900, 'Plate IV'),
];

/// A chapterly book with pictures between paragraphs, after headings and
/// at the very end. Returns the blocks with and without the pictures.
(List<RawBlock>, List<RawBlock>) _blocks({int chapters = 3, int paras = 10}) {
  final rnd = math.Random(11);
  final withFigures = <RawBlock>[];
  final plain = <RawBlock>[];
  var shape = 0;
  RawBlock figure() {
    final (w, h, caption) = _shapes[shape++ % _shapes.length];
    return RawBlock.figureBlock(
      RawFigure(
        src: 'f$shape',
        bytes: Uint8List(8),
        width: w,
        height: h,
        caption: caption,
      ),
    );
  }

  for (var c = 0; c < chapters; c++) {
    final heading = RawBlock('Chapter ${c + 1}', kind: BlockKind.heading);
    withFigures
      ..add(heading)
      ..add(figure()); // chapter art under the title
    plain.add(heading);
    for (var p = 0; p < paras; p++) {
      final n = 4 + rnd.nextInt(90);
      final b = RawBlock(
        '${List.generate(n, (i) => i % 17 == 16 ? 'w$c$p$i.' : 'W$c$p$i').join(' ')}.',
      );
      withFigures.add(b);
      plain.add(b);
      if (p % 3 == 1) withFigures.add(figure());
    }
  }
  withFigures.add(figure()); // after the last word
  return (withFigures, plain);
}

final _tokenizer = Tokenizer(FrequencySet(const ['the']));

BookTypography _typography(double fontSize) {
  final body = TextStyle(fontSize: fontSize, height: 1.5);
  return BookTypography(
    body: body,
    heading: body.copyWith(fontSize: fontSize * 1.4),
    textAlign: TextAlign.justify,
    textScaler: TextScaler.noScaling,
    paragraphGap: fontSize * 0.7,
    headingGapAbove: fontSize * 1.8,
    headingGapBelow: fontSize * 1.1,
  );
}

List<BookFigure> _bookFigures(List<IngestedFigure> figures) => [
  for (final f in figures)
    BookFigure(
      anchor: f.anchor,
      width: f.width,
      height: f.height,
      caption: f.caption,
      length: 8,
    ),
];

BookLayout _layout(
  List<Token> tokens,
  BookFigures? figures, {
  required Size page,
  double fontSize = 14,
}) {
  final paragraphs = ReaderContext.paragraphs(tokens);
  return BookLayout(
    tokens: tokens,
    paragraphs: paragraphs,
    chapters: buildChapters(paragraphs),
    typography: _typography(fontSize),
    pageSize: page,
    figures: figures,
  );
}

List<BookPage> _allPages(BookLayout layout) => [
  for (var s = 0; s < layout.sections.length; s++) ...layout.ensureSection(s),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final (withFigures, plain) = _blocks();
  final (tokens, ingested) = _tokenizer.tokenizeBook(withFigures);
  final plainTokens = _tokenizer.tokenize(plain);
  final paragraphs = ReaderContext.paragraphs(tokens);

  test('pictures add no tokens: the stream is the text-only stream', () {
    expect(ingested, isNotEmpty);
    expect(
      [for (final t in tokens) (t.text, t.flags, t.sentenceIndex)],
      [for (final t in plainTokens) (t.text, t.flags, t.sentenceIndex)],
    );
    expect(ingested.last.anchor, tokens.length);
  });

  group('paged layout', () {
    const pages = [
      Size(300, 420),
      Size(180, 260),
      Size(600, 320),
      Size(340, 140),
      Size(700, 900),
    ];
    for (final page in pages) {
      for (final font in [12.0, 22.0]) {
        test('${page.width}x${page.height} @ $font: every picture fits its '
            'page, once, in order', () {
          final figures = BookFigures(
            path: null,
            figures: _bookFigures(ingested),
            paragraphs: paragraphs,
          );
          final layout = _layout(tokens, figures, page: page, fontSize: font);
          addTearDown(layout.dispose);
          final all = _allPages(layout);

          final placed = <int>[];
          for (final p in all) {
            for (final f in p.figures) {
              placed.add(f.figure);
              final r = f.rect;
              expect(r.left, greaterThanOrEqualTo(-0.01), reason: '$r');
              expect(r.top, greaterThanOrEqualTo(-0.01), reason: '$r');
              expect(r.right, lessThanOrEqualTo(page.width + 0.01));
              expect(r.bottom, lessThanOrEqualTo(page.height + 0.5));
              // Aspect ratio kept.
              final fig = figures.all[f.figure];
              expect(
                r.width / r.height,
                closeTo(fig.aspect, fig.aspect * 0.02),
              );
              final top = f.captionTop;
              if (top != null) {
                final caption = layout.captionPainter(f.figure)!;
                expect(top, greaterThan(r.bottom));
                expect(
                  top + caption.height,
                  lessThanOrEqualTo(page.height + 0.5),
                );
              }
              // A picture sits at the end of the paragraph it follows.
              final para = paragraphs.indexWhere((x) => x.endToken == f.token);
              expect(para, greaterThanOrEqualTo(0));
              expect(figures.after(para), contains(f.figure));
              // Tall plates open a page of their own (or stay with the lone
              // chapter heading above them).
              final tall = layout.figures.all[f.figure].height >= 2000;
              final underHeading =
                  p.slots.isNotEmpty &&
                  p.slots.every(
                    (s) => layout.paragraphs[s.paragraph].isHeading,
                  );
              if (tall && !underHeading) expect(r.top, 0);
            }
          }
          expect(placed, List.generate(ingested.length, (i) => i));

          // Text still runs page to page without a gap or a repeat, and
          // pages stay ordered for position lookups.
          var expected = 0;
          for (var i = 0; i < all.length; i++) {
            final p = all[i];
            if (i > 0) {
              expect(p.startToken, greaterThanOrEqualTo(all[i - 1].startToken));
            }
            if (p.slots.isEmpty) {
              expect(p.figures, isNotEmpty);
              expect(p.startToken, p.endToken);
              continue;
            }
            expect(p.startToken, expected);
            expected = p.endToken;
          }
          expect(expected, tokens.length);
          for (var t = 0; t < tokens.length; t += 7) {
            expect(layout.page(layout.refForToken(t)).containsToken(t), isTrue);
          }
        });
      }
    }

    test('a book without pictures paginates exactly as before', () {
      const page = Size(300, 420);
      final before = _layout(plainTokens, null, page: page);
      final after = _layout(
        plainTokens,
        BookFigures(
          path: null,
          figures: const [],
          paragraphs: ReaderContext.paragraphs(plainTokens),
        ),
        page: page,
      );
      addTearDown(before.dispose);
      addTearDown(after.dispose);
      final a = _allPages(before), b = _allPages(after);
      expect(
        [for (final p in b) (p.startToken, p.endToken, p.lines.length)],
        [for (final p in a) (p.startToken, p.endToken, p.lines.length)],
      );
      expect(b.every((p) => p.figures.isEmpty), isTrue);
    });

    test('progress is measured in words: pictures never move it', () {
      final figures = BookFigures(
        path: null,
        figures: _bookFigures(ingested),
        paragraphs: paragraphs,
      );
      final layout = _layout(tokens, figures, page: const Size(300, 420));
      addTearDown(layout.dispose);
      final plainLayout = _layout(
        plainTokens,
        null,
        page: const Size(300, 420),
      );
      addTearDown(plainLayout.dispose);
      // Same chapters, at the same tokens.
      expect(
        [for (final c in layout.chapters) (c.startToken, c.endToken, c.title)],
        [
          for (final c in plainLayout.chapters)
            (c.startToken, c.endToken, c.title),
        ],
      );
      expect(layout.tokens.length, plainLayout.tokens.length);
    });
  });

  test('narration walks the words and never a picture', () {
    final captions = {for (final f in ingested) ?f.caption};
    List<String> walk(List<Token> ts) {
      final out = <String>[];
      var i = 0;
      while (i < ts.length) {
        final s = SpokenSentence.build(ts, i);
        expect(s.tokenIndices.first, i);
        out.add(s.text);
        i = s.tokenIndices.last + 1; // strictly forward
      }
      return out;
    }

    final spoken = walk(tokens);
    expect(spoken, walk(plainTokens));
    for (final line in spoken) {
      for (final c in captions) {
        expect(line.contains(c), isFalse);
      }
    }
  });

  test('figures are shown after the paragraph before their anchor', () {
    final figures = BookFigures(
      path: null,
      figures: _bookFigures(ingested),
      paragraphs: paragraphs,
    );
    var total = 0;
    for (var p = 0; p < paragraphs.length; p++) {
      for (final i in figures.after(p)) {
        total++;
        final anchor = figures.all[i].anchor;
        expect(paragraphs[p].endToken, anchor);
      }
    }
    expect(total, ingested.length);
  });

  test('fitFigure keeps the aspect ratio inside the box', () {
    const f = BookFigure(anchor: 0, width: 1000, height: 3000);
    final s = fitFigure(f, maxWidth: 320, maxHeight: 400);
    expect(s.height, closeTo(400, 0.01));
    expect(s.width, closeTo(400 / 3, 0.01));
    const small = BookFigure(anchor: 0, width: 60, height: 40);
    expect(fitFigure(small, maxWidth: 320, maxHeight: 400), const Size(60, 40));
  });

  testWidgets('a scroll figure is sized to fit, captioned and opens full '
      'screen', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final figures = BookFigures(
      path: null,
      figures: const [
        BookFigure(
          anchor: 3,
          width: 1200,
          height: 6000,
          caption: 'A very tall tower',
          length: 8,
        ),
      ],
      paragraphs: ReaderContext.paragraphs(plainTokens),
      readBytes: (_) async => null,
    );
    addTearDown(figures.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildThemeData(KaTheme.obsidian),
        builder: (context, child) => AppIconScope(
          icons: const AppIconSet(AppIconStyle.phosphor),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            children: [
              BookFigureBlocks(
                figures: figures,
                indices: const [0],
                typography: _typography(16),
                margin: 24,
              ),
            ],
          ),
        ),
      ),
    );
    final box = tester.getSize(find.byType(FigurePicture));
    // Never taller than the screen; never wider than the text column.
    expect(box.height, lessThan(800));
    expect(box.width, lessThanOrEqualTo(400 - 48));
    expect(box.width / box.height, closeTo(0.2, 0.01));
    expect(find.text('A very tall tower'), findsOneWidget);

    await tester.tap(find.byType(FigurePicture));
    await tester.pumpAndSettle();
    expect(find.byType(FigureViewer), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(FigureViewer), findsNothing);
  });
}
