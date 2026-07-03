import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/enrichment/frequency_set.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';
import 'package:kachaow_reader/ingestion/tokenizer/tokenizer.dart';
import 'package:kachaow_reader/models/token_codec.dart';

void main() {
  test('round-trip preserves text, flags and reconstructed indices', () {
    final tokenizer = Tokenizer(FrequencySet(['the', 'a', 'of']));
    final original = tokenizer.tokenize([
      RawBlock('The first sentence here. And a second one, with clauses.'),
      RawBlock('A new paragraph — with an em—dash and “quotes.”'),
      RawBlock('Chapter Two', kind: BlockKind.heading),
    ]);

    final decoded = TokenCodec.decode(TokenCodec.encode(original));

    expect(decoded.length, original.length);
    for (var i = 0; i < original.length; i++) {
      final a = original[i];
      final b = decoded[i];
      expect(b.text, a.text, reason: 'text @$i');
      expect(b.flags, a.flags, reason: 'flags @$i');
      expect(b.orpIndex, a.orpIndex, reason: 'orp @$i');
      expect(b.bionicBoldEnd, a.bionicBoldEnd, reason: 'bionic @$i');
      expect(b.paragraphIndex, a.paragraphIndex, reason: 'para @$i');
      expect(b.sentenceIndex, a.sentenceIndex, reason: 'sentence @$i');
      expect(b.indexInSentence, a.indexInSentence, reason: 'idx @$i');
      expect(b.sentenceLength, a.sentenceLength, reason: 'len @$i');
    }
  });

  test('unicode text survives round-trip', () {
    final tokenizer = Tokenizer(FrequencySet.empty());
    final original = tokenizer.tokenize([
      RawBlock('Curaçao naïve œuvre — 3.14 “fin.”'),
    ]);
    final decoded = TokenCodec.decode(TokenCodec.encode(original));
    expect(
      decoded.map((t) => t.text).toList(),
      original.map((t) => t.text).toList(),
    );
  });

  test('rejects garbage input', () {
    expect(
      () => TokenCodec.decode(TokenCodec.encode([]).sublist(0, 3)),
      throwsFormatException,
    );
  });
}
