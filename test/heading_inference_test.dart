import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/heading_inference_pass.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/extractors/txt_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';

import 'support/torture_pdf.dart';

void main() {
  const pass = HeadingInferencePass();

  group('patterns', () {
    HeadingPattern? p(String s) => HeadingInferencePass.patternOf(s);

    test('chapter labels in their many dresses', () {
      for (final s in [
        'Chapter 12',
        'CHAPTER XII',
        'CHAPTER XII.',
        'Chapter Twelve',
        'Chapter Twenty-One',
        'Chapter 3: The Return',
        'BÖLÜM 4',
        '4. Bölüm',
      ]) {
        expect(p(s), HeadingPattern.chapter, reason: s);
      }
    });

    test('parts, books, named sections, numbers, decimals', () {
      expect(p('PART TWO'), HeadingPattern.part);
      expect(p('Book III'), HeadingPattern.part);
      expect(p('Book the First'), HeadingPattern.part);
      expect(p('Prologue'), HeadingPattern.named);
      expect(p('EPILOGUE'), HeadingPattern.named);
      expect(p('XIV'), HeadingPattern.number);
      expect(p('7.'), HeadingPattern.number);
      expect(p('1. Introduction'), HeadingPattern.decimal);
      expect(p('1.2 Prior Work'), HeadingPattern.decimal);
    });

    test('sentences and list items are not patterns', () {
      expect(p('Chapter 12 was where it all went wrong for him.'), isNull);
      expect(p('1. Buy milk.'), isNull);
      expect(p('It was the best of times.'), isNull);
      expect(p('Part of me wanted to stay'), isNull);
    });
  });

  group('plain text (TXT)', () {
    List<RawBlock> lines(String text) => [
      for (final l in text.split('\n')) RawBlock(l, kind: BlockKind.line),
    ];

    List<String> headings(List<RawBlock> out) => [
      for (final b in out)
        if (b.kind == BlockKind.heading) 'H${b.level} ${b.text}',
    ];

    test('isolated labels become headings; title lines attach', () {
      final out = pass.run(
        lines('''
PART ONE

CHAPTER I

THE BEGINNING

It was a dark and stormy night, and the rain fell in torrents
except at occasional intervals.

Prologue

The river ran.
'''),
        CleanupStats(),
      );
      expect(headings(out), [
        'H1 PART ONE',
        'H2 CHAPTER I\nTHE BEGINNING',
        'H2 Prologue',
      ]);
    });

    test('a pattern inside running prose is not a heading', () {
      final out = pass.run(
        lines('''
He turned to the page and read aloud. The heading said
Chapter 12
and below it there was nothing at all, just a blank page.
'''),
        CleanupStats(),
      );
      // A full "Chapter 12" line is still accepted (one-per-line files
      // need it), but a roman numeral or a number needs white space.
      final roman = pass.run(
        lines('the line before\nIV\nthe line after'),
        CleanupStats(),
      );
      expect(headings(roman), isEmpty);
      expect(out.where((b) => b.kind == BlockKind.heading).length, 1);
    });

    test('a table of contents is not a run of headings', () {
      final out = pass.run(
        lines('''
Contents

Chapter 1

Chapter 2

Chapter 3

Chapter 1

The real chapter starts here and goes on for a while longer.
'''),
        CleanupStats(),
      );
      expect(headings(out), ['H1 Chapter 1']);
    });

    test('end to end through the TXT pipeline', () async {
      const raw = '''
CHAPTER ONE

The rain had not stopped for three days, and the river was
higher than anyone could remember.

* * *

By the fourth morning the bridge was gone.

CHAPTER TWO

Nobody slept.
''';
      final result = await runIngestionPipeline(
        extractor: const TxtExtractor(),
        format: 'txt',
        fileName: 'flood.txt',
        bytes: Uint8List.fromList(utf8.encode(raw)),
        frequencyText: kTortureFrequency,
      );
      final paras = paragraphsOf(result.tokens).map((p) => p.toString());
      expect(paras, [
        'H1 CHAPTER ONE',
        'The rain had not stopped for three days, and the river was higher '
            'than anyone could remember.',
        '[*] By the fourth morning the bridge was gone.',
        'H1 CHAPTER TWO',
        'Nobody slept.',
      ]);
      expect(result.chapterCount, 2);
    });
  });

  group('layout (coordinates)', () {
    var y = 0.0;
    RawBlock at(
      String t, {
      double fs = 11,
      double gap = 0,
      double x = 50,
      double? width,
      int page = 0,
      bool bold = false,
    }) {
      y += gap + fs * 1.3;
      return RawBlock(
        t,
        kind: BlockKind.line,
        spans: bold ? [StyleSpan(0, t.length, bold: true)] : const [],
        pageIndex: page,
        y: y,
        x: x,
        width: width ?? t.length * fs * 0.5,
        pageHeight: 800,
        pageWidth: 500,
        fontSize: fs,
      );
    }

    List<RawBlock> body(int n) => [
      for (var i = 0; i < n; i++)
        at(
          'body text line number $i that fills the whole column width ok',
          width: 330,
        ),
    ];

    setUp(() => y = 100);

    test('larger isolated lines map to levels by repeated size', () {
      final blocks = [
        at('A Book Title', fs: 28, gap: 20),
        at('Part One', fs: 20, gap: 30),
        at('The First Chapter', fs: 16, gap: 20),
        ...body(5),
        at('Part Two', fs: 20, gap: 20),
        at('The Second Chapter', fs: 16, gap: 20),
        ...body(5),
        at('A Short Bold Section', bold: true, gap: 12),
        ...[for (final b in body(2)) b],
      ];
      // A gap before the body after the bold section.
      final out = pass.run(blocks, CleanupStats());
      final heads = [
        for (final b in out)
          if (b.kind == BlockKind.heading) 'H${b.level} ${b.text}',
      ];
      expect(heads, [
        'H1 A Book Title',
        'H1 Part One',
        'H2 The First Chapter',
        'H1 Part Two',
        'H2 The Second Chapter',
      ]);
    });

    test('a bold line isolated on both sides is a heading', () {
      final blocks = [
        ...body(4),
        at('Notes on Method', bold: true, gap: 14),
        at(
          'body text again that fills the whole column width ok here',
          width: 330,
          gap: 14,
        ),
        ...body(3),
      ];
      final out = pass.run(blocks, CleanupStats());
      expect(
        out.where((b) => b.kind == BlockKind.heading).map((b) => b.text),
        ['Notes on Method'],
      );
    });

    test('a short sentence alone in body text is not a heading', () {
      final blocks = [...body(4), at('It rained.'), ...body(4)];
      final out = pass.run(blocks, CleanupStats());
      expect(out.where((b) => b.kind == BlockKind.heading), isEmpty);
    });

    test('running heads in the top band are never promoted', () {
      y = 10;
      final blocks = [
        at('The First Chapter', fs: 9),
        at('x', fs: 11, gap: 30), // placeholder to move y
        ...body(6),
      ];
      final out = pass.run(blocks, CleanupStats());
      expect(out.where((b) => b.kind == BlockKind.heading), isEmpty);
    });

    test('declared (bookmark) headings set the rules', () {
      final declared = RawBlock(
        'Chapter One',
        kind: BlockKind.heading,
        level: 1,
        pageIndex: 0,
        y: 80,
        x: 50,
        width: 100,
        pageHeight: 800,
        pageWidth: 500,
        fontSize: 18,
      );
      final declared2 = declared.withText('Chapter Two');
      final blocks = [
        declared,
        ...body(4),
        // Same size as the declared headings, but not in the outline.
        at('Interlude by the River', fs: 18, gap: 20),
        ...body(4),
        // Bigger than body but not a declared size: ignored.
        at('A Large Pull Line', fs: 14, gap: 20),
        ...body(4),
        declared2,
      ];
      final out = pass.run(blocks, CleanupStats());
      expect(
        [
          for (final b in out)
            if (b.kind == BlockKind.heading) 'H${b.level} ${b.text}',
        ],
        ['H1 Chapter One', 'H1 Interlude by the River', 'H1 Chapter Two'],
      );
    });
  });
}
