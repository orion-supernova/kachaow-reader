import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/data/repositories/token_cache_store.dart';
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

  test('a huge header count is rejected before allocating', () {
    final bytes = TokenCodec.encode([]);
    // Patch the u32 token count (after magic + version) to 0xFFFFFFFF.
    bytes.setRange(5, 9, [0xFF, 0xFF, 0xFF, 0xFF]);
    expect(() => TokenCodec.decode(bytes), throwsFormatException);
  });

  test('a truncated body throws FormatException, not RangeError', () {
    final tokenizer = Tokenizer(FrequencySet.empty());
    final bytes = TokenCodec.encode(
      tokenizer.tokenize([RawBlock('Several words in a short sentence here.')]),
    );
    expect(
      () => TokenCodec.decode(bytes.sublist(0, bytes.length - 3)),
      throwsFormatException,
    );
    expect(() => TokenCodec.decode(bytes.sublist(0, 6)), throwsFormatException);
  });

  group('TokenCacheStore', () {
    late Directory dir;
    late TokenCacheStore store;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('kachow_cache_test');
      store = TokenCacheStore(booksDir: dir);
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('writes atomically and reads back off the UI isolate', () async {
      final tokens = Tokenizer(
        FrequencySet.empty(),
      ).tokenize([RawBlock('One two three. Four five.')]);
      await store.write('b1', tokens);

      final names = dir.listSync().map((e) => e.uri.pathSegments.last);
      expect(names, ['b1.tokens']); // no leftover *.tmp

      final read = await store.read('b1');
      expect(read.map((t) => t.text), tokens.map((t) => t.text));

      await store.write('b1', tokens.take(2).toList());
      expect((await store.read('b1')).length, 2);
    });

    test('a corrupt cache surfaces as FormatException', () async {
      File('${dir.path}/bad.tokens').writeAsBytesSync([1, 2, 3, 4, 5, 6]);
      expect(store.read('bad'), throwsFormatException);
    });
  });
}
