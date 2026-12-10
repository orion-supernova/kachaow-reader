import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';
import 'text_hygiene.dart';

/// Character-level repair: ligature expansion, soft hyphens, zero-width
/// characters, exotic spaces, canonical dashes, broken-encoding garbage
/// (cid placeholders, private-use glyphs), decomposed accents (NFC),
/// letter-spaced display type and whitespace runs. Applied segment-wise so
/// style spans stay aligned.
class UnicodeNormalizePass implements CleanupPass {
  const UnicodeNormalizePass();

  // All escapes are written as \uXXXX so this file stays free of
  // invisible characters.
  static const Map<String, String> _replacements = {
    // Ligatures (ff fi fl ffi ffl long-st st)
    'ﬀ': 'ff', 'ﬁ': 'fi', 'ﬂ': 'fl',
    'ﬃ': 'ffi', 'ﬄ': 'ffl', 'ﬅ': 'st', 'ﬆ': 'st',
    // Soft hyphen, zero-width chars, BOM, word joiner: removed
    '­': '', '​': '', '‌': '', '‍': '',
    '﻿': '', '⁠': '',
    // Space variants -> plain space
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', ' ': ' ',
    ' ': ' ', ' ': ' ', ' ': ' ', '　': ' ',
    // Broken quote forms -> canonical typographic quotes
    '‛': '‘', '‟': '“',
    // Hyphen variants -> ASCII hyphen; horizontal bar -> em dash
    '‐': '-', '‑': '-', '−': '-',
    '―': '—',
  };

  static final RegExp _replaceable = RegExp('[${_replacements.keys.join()}]');
  static final RegExp _whitespaceRuns = RegExp(r' {2,}');

  /// A physical line ending in a soft hyphen: the typesetter broke a word
  /// there. Turned into a visible hyphen so the dehyphenation pass rejoins
  /// the halves — deleting it outright would leave "under stand".
  static final RegExp _trailingSoftHyphen = RegExp('­\\s*\$');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    return [
      for (final block in blocks) _normalize(block, stats),
    ];
  }

  RawBlock _normalize(RawBlock block, CleanupStats stats) {
    var source = block;
    if (block.kind == BlockKind.line &&
        _trailingSoftHyphen.hasMatch(block.text)) {
      final cut = block.text.replaceFirst(_trailingSoftHyphen, '-');
      source = block.withText(
        cut,
        newSpans: [
          for (final s in block.spans)
            StyleSpan(
              s.start.clamp(0, cut.length),
              s.end.clamp(0, cut.length),
              italic: s.italic,
              bold: s.bold,
            ),
        ],
      );
    }
    return source.mapSegments((segment) {
      var s = TextHygiene.stripGarbage(
        segment,
        onRemoved: (n) => stats.garbledCharsRemoved += n,
      );
      s = s.replaceAllMapped(
        _replaceable,
        (m) => _replacements[m.group(0)!] ?? '',
      );
      s = TextHygiene.composeSpacingAccents(s);
      s = TextHygiene.composeNfc(s);
      // Before whitespace collapse: the double space between letter-spaced
      // words is the only word-boundary signal there is.
      s = TextHygiene.collapseLetterSpacing(s);
      return s.replaceAll(_whitespaceRuns, ' ');
    });
  }
}
