import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/cleanup/cleanup_pass.dart';
import 'package:kachaow_reader/ingestion/cleanup/drop_cap_pass.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/page_analyzer.dart';
import 'package:kachaow_reader/ingestion/extractors/pdf/pdf_layout.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

/// Ambiguous one-letter drop caps: "A long" (article) vs "Along".
void main() {
  // The real top-2000 list, as the pipeline uses it.
  final dictionary = FrequencySet.fromAssetText(
    File('assets/data/top_2000_words.txt').readAsStringSync(),
  );
  final pass = DropCapPass(dictionary);

  String one(String text, {LeadInitial? lead}) {
    final out = pass.run([
      RawBlock(text, kind: BlockKind.line, leadInitial: lead),
    ], CleanupStats());
    return out.single.text;
  }

  List<String> blocks(List<RawBlock> input) => [
    for (final b in pass.run(input, CleanupStats())) b.text,
  ];

  group('remainder is no word → join', () {
    final cases = {
      'A nother day dawned.': 'Another day dawned.',
      'A lthough it rained, we went.': 'Although it rained, we went.',
      'I tself it was nothing.': 'Itself it was nothing.',
      'I t was late.': 'It was late.',
      'I nto the woods we went.': 'Into the woods we went.',
      'I n the beginning.': 'In the beginning.',
      'O nce upon a time.': 'Once upon a time.',
      'O ver the hills.': 'Over the hills.',
      'U pon the shore.': 'Upon the shore.',
      'A h, there you are.': 'Ah, there you are.',
      'A m I late?': 'Am I late?',
      'A n old man sat.': 'An old man sat.',
      'A s he said, so it was.': 'As he said, so it was.',
      'A t last the door opened.': 'At last the door opened.',
      'A nd so it began.': 'And so it began.',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(one(input), expected));
    });
  });

  group('both readings are words → context decides', () {
    final cases = {
      // Along / A long
      'A long the river bank.': 'Along the river bank.',
      'A long came a spider.': 'Along came a spider.',
      'A long time ago, in a land.': 'A long time ago, in a land.',
      // Away / A way
      'A way from home he wept.': 'Away from home he wept.',
      'A way of life ended.': 'A way of life ended.',
      'A way. Far away.': 'Away. Far away.',
      // Again / A gain
      'A gain, the bell rang.': 'Again, the bell rang.',
      'A gain the bell rang.': 'Again the bell rang.',
      'A gain of ten percent.': 'A gain of ten percent.',
      // Around / A round
      'A round the corner.': 'Around the corner.',
      'A round table stood there.': 'A round table stood there.',
      // Apart / A part
      'A part from that, nothing.': 'Apart from that, nothing.',
      'A part of me died.': 'A part of me died.',
      'A part was missing.': 'A part was missing.',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(one(input), expected));
    });
  });

  group('joined form is no word → keep split', () {
    for (final t in [
      'A small dog barked.',
      'A man walked in.',
      'I think so.',
      'I am here.',
      'O God, help us.',
    ]) {
      test(t, () => expect(one(t), t));
    }
  });

  group('truly ambiguous without evidence stays as is', () {
    test('closing punctuation favours the adverb', () {
      expect(one('A round.'), 'Around.');
    });
    for (final t in [
      'A way to go home.',
      'A head for heights.',
      'A long',
      'A part to play.',
      'O da geldi.', // Turkish: "o da" (he too) vs "oda" (room)
    ]) {
      test(t, () => expect(one(t), t));
    }
    test('"A priori" is not invented into a word', () {
      expect(one('A priori reasoning.'), 'A priori reasoning.');
    });
  });

  group('Turkish', () {
    final cases = {
      'A ma bu iş bitmedi.': 'Ama bu iş bitmedi.',
      'A ncak o gün gelmedi.': 'Ancak o gün gelmedi.',
      'A rtık kimse kalmadı.': 'Artık kimse kalmadı.',
      'B ir varmış, bir yokmuş.': 'Bir varmış, bir yokmuş.',
      'O nlar geldi.': 'Onlar geldi.',
      'O kul kapandı.': 'Okul kapandı.',
      'I şık söndü.': 'Işık söndü.',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(one(input), expected));
    });
  });

  group('layout evidence (PDF lead initial)', () {
    test('an enlarged initial joins an ambiguous pair', () {
      const big = LeadInitial(scale: 1.5);
      expect(one('A round the bend.', lead: big), 'Around the bend.');
      expect(one('A way to go home.', lead: big), 'Away to go home.');
      expect(one('O da geldi.', lead: big), 'Oda geldi.');
    });

    test('a layout-wide gap joins an ambiguous pair', () {
      const gap = LeadInitial(scale: 1.0, wideGap: true);
      expect(one('A way to go home.', lead: gap), 'Away to go home.');
    });

    test('an enlarged initial does not override the text', () {
      const big = LeadInitial(scale: 1.5);
      // Article + adjective + noun, and no-word joins, stay apart.
      expect(one('A long time ago.', lead: big), 'A long time ago.');
      expect(one('A small dog.', lead: big), 'A small dog.');
    });

    test('a body-size initial with a normal space stays a word', () {
      const body = LeadInitial(scale: 1.0);
      expect(one('A round the bend.', lead: body), 'A round the bend.');
      expect(one('A way to go home.', lead: body), 'A way to go home.');
      // A remainder that is no word still joins.
      expect(one('A lthough late.', lead: body), 'Although late.');
    });

    test('an enlarged initial joins a non-dictionary word', () {
      const big = LeadInitial(scale: 1.6);
      expect(one('A ugustus smiled.', lead: big), 'Augustus smiled.');
      expect(one('A ugustus smiled.'), 'A ugustus smiled.');
    });

    test('separate drop-cap block: size makes a tie one word', () {
      RawBlock line(String t, double fs) => RawBlock(
        t,
        kind: BlockKind.line,
        fontSize: fs,
        pageIndex: 0,
        y: 100,
        x: 50,
        width: 300,
      );
      expect(blocks([line('A', 40), line('round the bend.', 11)]), [
        'Around the bend.',
      ]);
      expect(blocks([line('A', 40), line('way to go home.', 11)]), [
        'Away to go home.',
      ]);
      expect(blocks([line('A', 40), line('long time ago.', 11)]), [
        'A long time ago.',
      ]);
      expect(blocks([line('A', 40), line('way of life.', 11)]), [
        'A way of life.',
      ]);
    });

    test('separate block without size evidence keeps a tie spaced', () {
      expect(blocks([RawBlock('A'), RawBlock('way to go home.')]), [
        'A way to go home.',
      ]);
      expect(blocks([RawBlock('A'), RawBlock('long the river.')]), [
        'Along the river.',
      ]);
    });

    test('the PDF analyzer measures an inline initial', () {
      const analyzer = PdfPageAnalyzer();
      PdfPageInput page(double capSize, double gap) {
        final words = <PdfWord>[];
        void lineAt(double top, List<String> ws, {double? firstSize}) {
          var x = 50.0;
          for (var k = 0; k < ws.length; k++) {
            final fs = k == 0 && firstSize != null ? firstSize : 11.0;
            final w = ws[k].length * fs * 0.5;
            words.add(
              PdfWord(
                ws[k],
                left: x,
                top: top + 11 - fs,
                right: x + w,
                bottom: top + 11,
                fontSize: fs,
              ),
            );
            x += w + (k == 0 && firstSize != null ? gap : 3);
          }
        }

        lineAt(100, [
          'A',
          'round',
          'the',
          'bend',
          'we',
          'went',
        ], firstSize: capSize);
        for (var r = 1; r < 8; r++) {
          lineAt(100 + r * 14.0, ['some', 'body', 'text', 'runs', 'here']);
        }
        return PdfPageInput(
          pageIndex: 0,
          width: 600,
          height: 800,
          words: words,
        );
      }

      final raised = analyzer.analyze(page(16, 4)).lines.first;
      expect(raised.text, startsWith('A round'));
      expect(raised.leadInitial, isNotNull);
      expect(raised.leadInitial!.scale, greaterThan(1.3));

      final plain = analyzer.analyze(page(11, 3)).lines.first;
      expect(plain.leadInitial!.scale, closeTo(1.0, 0.01));
      expect(plain.leadInitial!.wideGap, isFalse);

      final gapped = analyzer.analyze(page(11, 20)).lines.first;
      expect(gapped.leadInitial!.wideGap, isTrue);

      final other = analyzer.analyze(page(11, 3)).lines[1];
      expect(other.leadInitial, isNull);
    });
  });

  group('untouched', () {
    test('lower-case and non-letter openings', () {
      expect(one('a long time ago.'), 'a long time ago.');
      expect(one('A 1 grade.'), 'A 1 grade.');
      expect(one('A — long pause.'), 'A — long pause.');
    });

    test('only the paragraph opening is examined', () {
      expect(one('He saw A long the way.'), 'He saw A long the way.');
      expect(one('Then I t was gone.'), 'Then I t was gone.');
      expect(
        blocks([
          RawBlock('Chapter 1', kind: BlockKind.heading, level: 1),
          RawBlock('It began. A nother day; I t rained.'),
        ]),
        ['Chapter 1', 'It began. A nother day; I t rained.'],
      );
    });

    test('headings are not touched', () {
      expect(blocks([RawBlock('A long the Way', kind: BlockKind.heading)]), [
        'A long the Way',
      ]);
    });

    test('an opening quote travels with the initial', () {
      expect(one('“A gain,” she said.'), '“Again,” she said.');
    });

    test('stats count only repairs', () {
      final stats = CleanupStats();
      pass.run([
        RawBlock('A long time ago.'),
        RawBlock('A long the river.'),
      ], stats);
      expect(stats.dropCapsRepaired, 1);
    });
  });

  test('resolveInitial verdicts', () {
    expect(pass.resolveInitial('A', 'lthough', ''), InitialVerdict.strongJoin);
    expect(
      pass.resolveInitial('A', 'small', ' dog'),
      InitialVerdict.strongSplit,
    );
    expect(pass.resolveInitial('A', 'long', ' time'), InitialVerdict.split);
    expect(pass.resolveInitial('A', 'long', ' the'), InitialVerdict.join);
    expect(pass.resolveInitial('A', 'way', ' to'), InitialVerdict.unknown);
    expect(pass.resolveInitial('A', 'priori', ''), InitialVerdict.nonWord);
  });
}
