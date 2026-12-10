import 'package:flutter_test/flutter_test.dart';
import 'package:kachaow_reader/ingestion/extractors/html_blocks.dart';
import 'package:kachaow_reader/ingestion/extractors/raw_block.dart';

void main() {
  const converter = HtmlBlockConverter();
  List<String> texts(String body) => converter
      .convert('<html><body>$body</body></html>')
      .map((b) => b.text)
      .toList();

  group('HtmlBlockConverter', () {
    test('bare body text beside paragraphs is kept', () {
      expect(texts('Opening words.<p>First para.</p>Closing words.'), [
        'Opening words.',
        'First para.',
        'Closing words.',
      ]);
    });

    test('a div mixing text with child blocks keeps its own text', () {
      expect(texts('<div>Lead-in <em>text</em><p>Inner.</p>tail</div>'), [
        'Lead-in text',
        'Inner.',
        'tail',
      ]);
    });

    test('inline siblings of blocks keep their styles', () {
      final blocks = converter.convert(
        '<body><h2>Title</h2><span>Some <b>bold</b> words</span>'
        '<p>After.</p></body>',
      );
      expect(blocks.map((b) => b.text), ['Title', 'Some bold words', 'After.']);
      expect(blocks.first.kind, BlockKind.heading);
      final mixed = blocks[1];
      final start = mixed.text.indexOf('bold');
      expect(mixed.rangeBold(start, start + 4), isTrue);
    });

    test('wrapper spans around paragraphs still split into blocks', () {
      expect(texts('<div><span><p>One.</p><p>Two.</p></span></div>'), [
        'One.',
        'Two.',
      ]);
    });

    test('footnote reference links are dropped', () {
      expect(
        texts(
          '<p>A claim<sup><a href="#n1">12</a></sup> and another'
          '<a epub:type="noteref" href="#n2">3</a> and a third'
          '<a role="doc-noteref" href="#n3">4</a>.</p>',
        ),
        ['A claim and another and a third.'],
      );
    });

    test('ordinary links keep their text', () {
      expect(texts('<p>See <a href="x.html">the map</a>.</p>'), [
        'See the map.',
      ]);
    });
  });
}
