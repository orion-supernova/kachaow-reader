import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/txt_extractor.dart';
import 'package:kachaow_reader/ingestion/ingestion_service.dart';

void main() {
  // A frequency list large enough for the dehyphenation heuristic.
  const frequencyText =
      'the\nof\nand\nto\na\nin\nunderstand\nreading\n'
      'sentence\nwrapped\nlines\nparagraph';

  test('messy hard-wrapped TXT becomes clean paragraphs and tokens', () async {
    const raw = '''
This is the first paragraph, which the reader can under-
stand once its wrapped lines are merged the way a lot
of plain text files in the wild actually are.

The second paragraph begins here. It contains two
sentences that should be detected separately.
''';
    final bytes = Uint8List.fromList(utf8.encode(raw));

    final result = await runIngestionPipeline(
      extractor: const TxtExtractor(),
      format: 'txt',
      fileName: 'sample.txt',
      bytes: bytes,
      frequencyText: frequencyText,
    );

    // Two paragraphs recovered from the blank-line boundary.
    expect(result.book.paragraphCount, 2);
    // "under-\nstand" rejoined to a known word by the dehyphenation pass.
    final joined = result.tokens.map((t) => t.text).join(' ');
    expect(joined, contains('understand'));
    expect(result.quality.hyphensRepaired, greaterThanOrEqualTo(1));
    expect(result.quality.linesMerged, greaterThan(0));
    // Second paragraph has two sentences.
    final p2 = result.tokens.where((t) => t.paragraphIndex == 1);
    expect(p2.last.sentenceIndex - p2.first.sentenceIndex, 1);
    expect(result.title, 'sample');
  });
}
