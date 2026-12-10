import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Straight quotes → typographic quotes, the way a typesetter would have
/// set them: `"Hi," she said` → `“Hi,” she said`, `don't` → `don’t`,
/// `'90s` → `’90s`. Plain text and many PDFs (typewriter fonts, OCR) only
/// have the straight forms; curly ones read better and let the tokenizer
/// tell an opening quote from a closing one.
///
/// Runs after line merging so a quote opened on one physical line and
/// closed on the next is seen as one paragraph. Decisions use only the
/// neighbouring characters, so it is deterministic and length-preserving
/// (style spans stay aligned).
class SmartQuotesPass implements CleanupPass {
  const SmartQuotesPass();

  static final RegExp _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final RegExp _opener = RegExp(r'[\s(\[{<«—–\-/“‘]');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    return [
      for (final block in blocks)
        if (block.text.contains('"') || block.text.contains("'"))
          block.withText(convert(block.text))
        else
          block,
    ];
  }

  /// Converts one string (exposed for tests).
  static String convert(String text) {
    final out = StringBuffer();
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch != '"' && ch != "'") {
        out.write(ch);
        continue;
      }
      final prev = i > 0 ? text[i - 1] : null;
      final next = i + 1 < text.length ? text[i + 1] : null;
      final afterOpener = prev == null || _opener.hasMatch(prev);
      if (ch == '"') {
        out.write(afterOpener && next != null && next != ' ' ? '“' : '”');
        continue;
      }
      // Apostrophe inside a word or after one: closing/elision.
      if (prev != null && _wordChar.hasMatch(prev)) {
        out.write('’');
      } else if (afterOpener &&
          next != null &&
          RegExp(r'\d').hasMatch(next) &&
          i + 2 < text.length &&
          RegExp(r'\d').hasMatch(text[i + 2]) &&
          (i + 3 >= text.length || text[i + 3] == 's' || text[i + 3] == ' ')) {
        out.write('’'); // '90s, '23
      } else if (afterOpener && next != null && next != ' ') {
        out.write('‘');
      } else {
        out.write('’');
      }
    }
    return out.toString();
  }
}
