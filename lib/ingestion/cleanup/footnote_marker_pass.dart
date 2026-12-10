import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Strips inline footnote/citation markers so they don't become spoken
/// tokens: bracketed numbers ("[12]"), Unicode superscript digits, and
/// bare digits glued to sentence-final punctuation ("end.3"). Applied
/// segment-wise so style spans stay aligned.
class FootnoteMarkerPass implements CleanupPass {
  const FootnoteMarkerPass();

  static final RegExp _bracketed = RegExp(r'\[\d{1,3}\]');
  static final RegExp _superscript = RegExp(r'[¹²³⁰-⁹]+');
  // A digit (or two) stuck right after a word's end punctuation and before
  // a space or end-of-string: "word.12 " -> "word. ". The letter before
  // the punctuation is required so numbers that carry their own
  // punctuation ("1,000", "$4.99", "10:30") are left intact.
  static final RegExp _gluedToPunct = RegExp(
    r'(?<=\p{L}[.!?,;:])\d{1,3}(?=\s|$)',
    unicode: true,
  );

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    var stripped = 0;
    final result = [
      for (final block in blocks)
        block.mapSegments((segment) {
          var s = segment;
          s = s.replaceAllMapped(_bracketed, (m) {
            stripped++;
            return '';
          });
          s = s.replaceAllMapped(_superscript, (m) {
            stripped++;
            return '';
          });
          s = s.replaceAllMapped(_gluedToPunct, (m) {
            stripped++;
            return '';
          });
          return s;
        }),
    ];
    stats.footnoteMarkersStripped += stripped;
    return result;
  }
}
