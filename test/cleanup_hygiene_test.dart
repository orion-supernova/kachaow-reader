import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pipeline.dart';
import 'package:kachaow_reader/ingestion/cleanup/heading_inference_pass.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/cleanup/empty_block_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/header_footer_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/line_merge_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/scene_break_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/smart_quotes_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/text_hygiene.dart';
import 'package:kachaow_reader/ingestion/cleanup/unicode_normalize_pass.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

/// Invisible / combining characters built from code points so this file
/// stays readable.
final zwnj = String.fromCharCode(0x200C);
final zwj = String.fromCharCode(0x200D);
final acute = String.fromCharCode(0x0301);
final diaeresis = String.fromCharCode(0x0308);
final pua = String.fromCharCode(0xE012);
final softHyphen = String.fromCharCode(0x00AD);

void main() {
  String norm(String s, [CleanupStats? stats]) => const UnicodeNormalizePass()
      .run([RawBlock(s)], stats ?? CleanupStats())
      .single
      .text;

  group('UnicodeNormalizePass', () {
    test('keeps ZWNJ/ZWJ between letters and inside emoji sequences', () {
      // Persian "mi" + ZWNJ + "khaham".
      final persian = 'می${zwnj}خواهم';
      expect(norm(persian), persian);
      // Devanagari half-form request: KA + VIRAMA + ZWJ + SSA.
      final indic = 'क्${zwj}ष';
      expect(norm(indic), indic);
      // Family emoji: man ZWJ woman ZWJ girl.
      final family = '👨$zwj👩$zwj👧';
      expect(norm('a $family b'), 'a $family b');
    });

    test('drops stray ZWNJ/ZWJ at word edges', () {
      expect(norm('word$zwnj next'), 'word next');
      expect(norm('$zwj start'), ' start');
    });

    test('composes decomposed and spacing accents (NFC)', () {
      expect(norm('cafe$acute'), 'café');
      expect(norm('Mu${diaeresis}ller'), 'Müller');
      expect(norm('s¸ehir g˘u¨zel'), 'şehir ğüzel');
      // The acute/grave spacing marks double as apostrophes: untouched.
      expect(norm('don´t'), 'don´t');
    });

    test('strips cid placeholders and private-use glyphs, counting them', () {
      final stats = CleanupStats();
      expect(norm('Hel(cid:12)lo wo${pua}rld', stats), 'Hello world');
      expect(stats.garbledCharsRemoved, 2);
    });

    test('collapses letter-spaced words', () {
      expect(norm('C h a p t e r  O n e'), 'Chapter One');
      expect(norm('T H E  E N D'), 'THE END');
      expect(norm('I saw a cat'), 'I saw a cat');
      expect(TextHygiene.collapseLetterSpacing(' '), ' ');
      expect(TextHygiene.collapseLetterSpacing('  '), '  ');
    });

    test('a line-final soft hyphen becomes a real hyphen', () {
      final out = const UnicodeNormalizePass().run([
        RawBlock('under$softHyphen', kind: BlockKind.line),
      ], CleanupStats());
      expect(out.single.text, 'under-');
    });
  });

  group('TextHygiene', () {
    test('garbage ratio flags broken font mappings', () {
      expect(
        TextHygiene.garbageRatio(
          'The river ran dark and fast under the old stone bridge and '
          'nobody in the village could remember a spring like it.',
        ),
        lessThan(0.1),
      );
      expect(
        TextHygiene.garbageRatio(
          'Wkh ulyhu udq gdun dqg idvw xqghu wkh rog vwrqh eulgjh dqg '
          'qrergb lq wkh yloodjh frxog uhphpehu d vsulqj zkhq wkh zdwhu',
        ),
        greaterThan(0.3),
      );
      expect(TextHygiene.garbageRatio('$pua$pua$pua ab'), greaterThan(0.5));
    });
  });

  group('scene breaks', () {
    test('EmptyBlockPass turns ornaments into breakBefore (any format)', () {
      final out = const EmptyBlockPass().run([
        RawBlock('First scene.'),
        RawBlock('⁂'),
        RawBlock('Second scene.'),
        RawBlock('❧'),
        RawBlock('   '),
        RawBlock('Third scene.'),
        RawBlock('#'),
      ], CleanupStats());
      expect(out.map((b) => '${b.breakBefore ? '* ' : ''}${b.text}'), [
        'First scene.',
        '* Second scene.',
        '* Third scene.',
      ]);
    });

    test('a leading ornament (title flourish) is just dropped', () {
      final out = const EmptyBlockPass().run([
        RawBlock('~'),
        RawBlock('Opening.'),
      ], CleanupStats());
      expect(out.single.breakBefore, isFalse);
    });

    test('SceneBreakPass recognises the usual dinkuses', () {
      for (final s in ['* * *', '***', '⁂', '❦', '~ ~ ~', '#', '—', '. . .']) {
        expect(SceneBreakPass.isOrnament(s), isTrue, reason: s);
      }
      for (final s in ['-', '.', 'Note:', '3']) {
        expect(SceneBreakPass.isOrnament(s), isFalse, reason: s);
      }
    });
  });

  group('SmartQuotesPass', () {
    test('straight quotes become typographic quotes', () {
      expect(
        SmartQuotesPass.convert('"Don\'t," she said. \'Not in the \'90s.\''),
        '“Don’t,” she said. ‘Not in the ’90s.’',
      );
    });
  });

  group('LineMergePass (plain text)', () {
    test('a stanza of short lines keeps its line breaks', () {
      final prose =
          'The rain had fallen without pause since the night before and the';
      final blocks = [
        for (final l in [
          prose,
          'river was high by morning, so they walked down to look at it.',
          '',
          'The rain came down upon the town',
          'and filled the river to its brim,',
          'and no one slept',
          '',
          prose,
          'river was higher still, and the bridge was gone by the evening.',
        ])
          RawBlock(l, kind: BlockKind.line),
      ];
      final out = const LineMergePass().run(blocks, CleanupStats());
      expect(out[1].text,
          'The rain came down upon the town\nand filled the river to its brim,\nand no one slept');
      expect(out[0].text, isNot(contains('\n')));
    });
  });

  group('whitespace', () {
    test('collapses doubled spaces and tabs, keeps intended line breaks', () {
      expect(norm('PRIDE.  and  PREJUDICE'), 'PRIDE. and PREJUDICE');
      expect(norm('one\t\ttwo\tthree'), 'one two three');
      expect(
        norm('The rain came down  \n  upon the town \nand no one slept'),
        'The rain came down\n upon the town\nand no one slept',
      );
    });
  });

  group('HeadingInferencePass on paragraph sources (MOBI)', () {
    test('styled chapter lines become headings; prose stays', () {
      final bold = [const StyleSpan(0, 11, bold: true)];
      final out = const HeadingInferencePass().run([
        RawBlock('CHAPTER I.', centered: true),
        RawBlock('It is a truth universally acknowledged, that a single man.'),
        RawBlock('The Return', centered: true, spans: bold),
        RawBlock('He came back in the spring.'),
        RawBlock('THE END?', centered: true),
        RawBlock('Already a heading', kind: BlockKind.heading, level: 3),
        RawBlock('12'),
      ], CleanupStats());
      expect(
        [
          for (final b in out)
            b.kind == BlockKind.heading ? 'H${b.level} ${b.text}' : b.text,
        ],
        [
          'H1 CHAPTER I.',
          'It is a truth universally acknowledged, that a single man.',
          'H1 The Return',
          'He came back in the spring.',
          'THE END?',
          'H3 Already a heading',
          '12',
        ],
      );
    });

    test('runs for MOBI formats only, never merging lines', () {
      final mobi = CleanupPipeline.forFormat('azw3', FrequencySet.empty());
      expect(mobi.passes.whereType<HeadingInferencePass>(), hasLength(1));
      expect(mobi.passes.whereType<LineMergePass>(), isEmpty);
      final epub = CleanupPipeline.forFormat('epub', FrequencySet.empty());
      expect(epub.passes.whereType<HeadingInferencePass>(), isEmpty);
    });
  });

  group('HeaderFooterPass page numbers', () {
    test('recognises numbers in their usual dress', () {
      for (final s in ['12', 'xii', '- 12 -', '[12]', 'Page 3', 'Page 3 of 200', '3 / 200', 'p. 7']) {
        expect(HeaderFooterPass.isPageNumber(s), isTrue, reason: s);
      }
      for (final s in ['12 Angry Men', 'Page three was torn']) {
        expect(HeaderFooterPass.isPageNumber(s), isFalse, reason: s);
      }
    });
  });
}
