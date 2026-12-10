import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/models/token_codec.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token.dart';

void main() {
  final freq = FrequencySet([
    'the',
    'of',
    'and',
    'was',
    'said',
    'well',
    'known',
    'to',
    'a',
    'he',
    'she',
    'it',
  ]);
  final tokenizer = Tokenizer(freq);

  List<Token> tok(String text, {BlockKind kind = BlockKind.paragraph}) =>
      tokenizer.tokenize([RawBlock(text, kind: kind)]);

  group('sentence boundaries', () {
    test('simple sentences split on periods', () {
      final tokens = tok('It was dark. The dog barked.');
      expect(tokens.map((t) => t.sentenceIndex).toList(), [0, 0, 0, 1, 1, 1]);
      expect(tokens[2].isSentenceEnd, isTrue);
      expect(tokens[5].isSentenceEnd, isTrue);
    });

    test('abbreviations do not end sentences', () {
      final tokens = tok('Mr. Smith met Dr. Jones at the corner.');
      expect(
        tokens.every((t) => t.sentenceIndex == 0),
        isTrue,
        reason: 'Mr. and Dr. must not split the sentence',
      );
    });

    test('initials do not end sentences', () {
      final tokens = tok('J. K. Rowling wrote it.');
      expect(tokens.every((t) => t.sentenceIndex == 0), isTrue);
    });

    test('e.g. and i.e. do not end sentences', () {
      final tokens = tok('Fruits, e.g. apples, are good.');
      expect(tokens.every((t) => t.sentenceIndex == 0), isTrue);
    });

    test('decimals survive', () {
      final tokens = tok('Pi is 3.14 approximately. Next sentence here.');
      expect(tokens[2].text, '3.14');
      expect(tokens[2].sentenceIndex, 0);
      expect(tokens[4].sentenceIndex, 1);
    });

    test('question and exclamation end sentences', () {
      final tokens = tok('Really? Yes! Fine.');
      expect(tokens.map((t) => t.sentenceIndex).toList(), [0, 1, 2]);
    });

    test('quote after terminal punctuation stays attached', () {
      final tokens = tok('“Stop.” He ran away.');
      expect(tokens[0].isSentenceEnd, isTrue);
      expect(tokens[1].sentenceIndex, 1);
    });

    test('lowercase continuation vetoes a boundary', () {
      final tokens = tok('He paused... then continued walking.');
      expect(tokens.every((t) => t.sentenceIndex == 0), isTrue);
    });

    test('paragraph break always starts a new sentence', () {
      final tokens = tokenizer.tokenize([
        RawBlock('First paragraph without terminal punctuation'),
        RawBlock('Second paragraph here.'),
      ]);
      final first = tokens.where((t) => t.paragraphIndex == 0);
      final second = tokens.where((t) => t.paragraphIndex == 1);
      expect(
        first.last.isSentenceEnd,
        isTrue,
        reason: 'last token of a paragraph closes its sentence',
      );
      expect(second.first.sentenceIndex, first.last.sentenceIndex + 1);
      expect(second.first.isParagraphStart, isTrue);
    });
  });

  group('token classification', () {
    test('clause-end flag on commas, semicolons, colons', () {
      final tokens = tok('First, second; third: fourth.');
      expect(tokens[0].isClauseEnd, isTrue);
      expect(tokens[1].isClauseEnd, isTrue);
      expect(tokens[2].isClauseEnd, isTrue);
      expect(tokens[3].isClauseEnd, isFalse);
      expect(tokens[3].isSentenceEnd, isTrue);
    });

    test('numbers flagged', () {
      final tokens = tok('There were 42 cats.');
      expect(tokens[2].isNumber, isTrue);
      expect(tokens[3].isNumber, isFalse);
    });

    test('proper nouns are capitalized mid-sentence words', () {
      final tokens = tok('Then Alice smiled.');
      expect(
        tokens[0].isProperNoun,
        isFalse,
        reason: 'sentence-initial capital is not a proper-noun signal',
      );
      expect(tokens[1].isProperNoun, isTrue);
    });

    test('frequent words flagged from the set', () {
      final tokens = tok('The zephyr blew.');
      expect(tokens[0].isFrequent, isTrue);
      expect(tokens[1].isFrequent, isFalse);
    });

    test('sentence lengths backfilled', () {
      final tokens = tok('One two three. Four five.');
      expect(tokens[0].sentenceLength, 3);
      expect(tokens[2].sentenceLength, 3);
      expect(tokens[3].sentenceLength, 2);
      expect(tokens[3].indexInSentence, 0);
      expect(tokens[4].indexInSentence, 1);
    });

    test('em-dash splits into two beats', () {
      final tokens = tok('wait—no really');
      expect(tokens[0].text, 'wait—');
      expect(tokens[1].text, 'no');
    });

    test('style spans mark tokens italic', () {
      final block = RawBlock(
        'plain styled plain',
        spans: const [StyleSpan(6, 12, italic: true)],
      );
      final tokens = tokenizer.tokenize([block]);
      expect(tokens[0].isItalic, isFalse);
      expect(tokens[1].isItalic, isTrue);
      expect(tokens[2].isItalic, isFalse);
    });

    test('headings flagged', () {
      final tokens = tok('Chapter One', kind: BlockKind.heading);
      expect(tokens.every((t) => t.isHeading), isTrue);
    });
  });

  group('ORP and bionic enrichment', () {
    test('ORP lands ~35% into the letter core', () {
      Token t(String s) => tok(s).first;
      // 1-3 letters → first letter; longer words shift right.
      expect(t('of.').orpIndex, 0);
      expect(t('the').orpIndex, 1); // round((3-1)*.35)=1
      expect(t('reading').orpIndex, 2);
      expect(
        t('“quoted”').orpIndex,
        greaterThanOrEqualTo(1),
        reason: 'pivot must skip leading punctuation',
      );
    });

    test('bionic bold end is within the word', () {
      final t = tok('reading').first;
      expect(t.bionicBoldEnd, greaterThan(0));
      expect(t.bionicBoldEnd, lessThan('reading'.length));
    });
  });

  group('structure flags', () {
    final t = Tokenizer(FrequencySet(const []));

    test('heading levels, quotes, centring and section breaks', () {
      final tokens = t.tokenize([
        RawBlock('Part One', kind: BlockKind.heading, level: 1),
        RawBlock('The Storm', kind: BlockKind.heading, level: 2),
        RawBlock('A quoted epigraph.', quote: true, centered: true),
        RawBlock('After the break.', breakBefore: true),
      ]);
      expect(tokens.first.headingLevel, 1);
      expect(tokens.firstWhere((x) => x.text == 'Storm').headingLevel, 2);
      final quote = tokens.firstWhere((x) => x.text == 'quoted');
      expect(quote.isBlockquote, isTrue);
      expect(quote.isCentered, isTrue);
      final after = tokens.firstWhere((x) => x.text == 'After');
      expect(after.hasSectionBreakBefore, isTrue);
      expect(after.isBlockquote, isFalse);
    });

    test('source line breaks inside a paragraph survive as flags', () {
      final tokens = t.tokenize([
        RawBlock('Tyger Tyger, burning bright,\nIn the forests of the night;'),
      ]);
      expect(tokens.firstWhere((x) => x.text == 'In').breaksLineBefore, isTrue);
      expect(
        tokens.where((x) => x.breaksLineBefore).map((x) => x.text),
        ['In'],
      );
      // Still one paragraph.
      expect(tokens.map((x) => x.paragraphIndex).toSet(), {0});
    });

    test('flags round-trip through the cache codec unchanged', () {
      final tokens = t.tokenize([
        RawBlock('Title', kind: BlockKind.heading, level: 3),
        RawBlock('Line one\nline two', quote: true, breakBefore: true),
      ]);
      final back = TokenCodec.decode(TokenCodec.encode(tokens));
      expect(back.map((x) => x.flags), tokens.map((x) => x.flags));
      expect(back.first.headingLevel, 3);
    });

    test('a pre-level heading reads as level 1', () {
      const legacy = Token(
        text: 'Old',
        flags: TokenFlags.heading,
        orpIndex: 0,
        bionicBoldEnd: 1,
      );
      expect(legacy.headingLevel, 1);
    });
  });
}
