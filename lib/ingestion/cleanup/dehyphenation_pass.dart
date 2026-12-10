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

  static final RegExp _firstToken = RegExp(r'^\S+');

  /// The rest of the broken word moves *up* to the hyphenated line
  /// ("Inspi-" / "rited by" → "Inspirited" / "by"), rather than the two
  /// lines being fused: both keep their own position, so the paragraph
  /// pass still sees the true line spacing and widths.
  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = [...blocks];
    for (var i = 0; i + 1 < result.length; i++) {
      final block = result[i];
      if (block.kind != BlockKind.line) continue;
      final trimmed = block.text.trimRight();
      final match = _trailingHyphen.firstMatch(trimmed);
      if (match == null) continue;
      final next = result[i + 1];
      if (next.kind != BlockKind.line) continue;
      final nextText = next.text.trimLeft();
      final lead = _leadingWord.firstMatch(nextText);
      if (lead == null) continue;
      final token = _firstToken.firstMatch(nextText)!.group(0)!;

      final keep = _shouldKeepHyphen(match.group(1)!, lead.group(1)!);
      final head = keep ? trimmed : trimmed.substring(0, trimmed.length - 1);
      result[i] = block.withText(
        '$head$token',
        newSpans: [
          for (final s in block.spans)
            StyleSpan(
              s.start.clamp(0, head.length),
              s.end.clamp(0, head.length),
              italic: s.italic,
              bold: s.bold,
            ),
        ],
      );
      final offset = next.text.length - nextText.length + token.length;
      final rest = next.text.substring(offset).trimLeft();
      final cut = next.text.length - rest.length;
      result[i + 1] = next.withText(rest, newSpans: [
        for (final s in next.spans)
          if (s.end > cut) StyleSpan(
            (s.start - cut).clamp(0, rest.length),
            s.end - cut,
            italic: s.italic,
            bold: s.bold,
          ),
      ]);
      stats.hyphensRepaired++;
    }
    // A line that held only the end of the word is now empty: drop it,
    // keeping real blank lines (TXT paragraph breaks) where they were.
    return [
      for (var i = 0; i < result.length; i++)
        if (result[i].text.trim().isNotEmpty || blocks[i].text.trim().isEmpty)
          result[i],
    ];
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
