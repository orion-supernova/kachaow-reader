import '../enrichment/frequency_set.dart';
import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Repairs words broken across physical lines with a trailing hyphen
/// ("under-\nstand" → "understand"). Only applies to [BlockKind.line]
/// blocks — paragraph sources never contain layout hyphenation.
///
/// The hyphen is *kept* (as a real compound) when the joined form isn't a
/// plausible word but the hyphenated form is — checked against the
/// frequency list plus a lowercase-shape heuristic.
class DehyphenationPass implements CleanupPass {
  const DehyphenationPass(this.frequencySet);

  final FrequencySet frequencySet;

  static final RegExp _trailingHyphen = RegExp(r'(\S+)-$');
  // Any lowercase letter, not just Latin-1: Turkish (ş ğ ı), Central
  // European (ł ő č) and the rest of extended Latin continue words too.
  static final RegExp _leadingWord = RegExp(r'^(\p{Ll}+)', unicode: true);
  static final RegExp _nonLetter = RegExp(r'[^\p{L}]', unicode: true);

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = <RawBlock>[];
    var i = 0;
    while (i < blocks.length) {
      var block = blocks[i];
      // Chained repair: a paragraph's last line can end hyphenated too.
      while (block.kind == BlockKind.line && i + 1 < blocks.length) {
        final match = _trailingHyphen.firstMatch(block.text.trimRight());
        if (match == null) break;
        final next = blocks[i + 1];
        if (next.kind != BlockKind.line) break;
        final nextMatch = _leadingWord.firstMatch(next.text.trimLeft());
        if (nextMatch == null) break;

        final head = match.group(1)!;
        final tail = nextMatch.group(1)!;
        final joinedKeepsHyphen = _shouldKeepHyphen(head, tail);

        // Merge the two lines; drop or keep the hyphen at the seam.
        final trimmed = block.text.trimRight();
        final seamText = joinedKeepsHyphen
            ? trimmed
            : trimmed.substring(0, trimmed.length - 1);
        block = block
            .withText(
              seamText,
              newSpans: block.spans
                  .map(
                    (s) => StyleSpan(
                      s.start.clamp(0, seamText.length),
                      s.end.clamp(0, seamText.length),
                      italic: s.italic,
                      bold: s.bold,
                    ),
                  )
                  .toList(),
            )
            .join(
              next.withText(next.text.trimLeft(), newSpans: next.spans),
              '',
            );
        stats.hyphensRepaired++;
        i++;
      }
      result.add(block);
      i++;
    }
    return result;
  }

  /// Keep the hyphen when the fused word looks wrong but both halves look
  /// like real words (a genuine compound split at its own hyphen).
  bool _shouldKeepHyphen(String head, String tail) {
    final headCore = head.toLowerCase().replaceAll(_nonLetter, '');
    final fused = '$headCore${tail.toLowerCase()}';
    if (frequencySet.contains(fused)) return false;
    // If the fused form is unknown but both halves are common words,
    // treat it as a deliberate compound: "well-known", "self-evident".
    if (frequencySet.contains(headCore) && frequencySet.contains(tail)) {
      return true;
    }
    // Unknown either way — joining is the safer default for layout
    // hyphenation, which is far more common than compounds at EOL.
    return false;
  }
}
