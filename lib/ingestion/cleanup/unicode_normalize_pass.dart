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
    '\uFB00': 'ff', '\uFB01': 'fi', '\uFB02': 'fl',
    '\uFB03': 'ffi', '\uFB04': 'ffl', '\uFB05': 'st', '\uFB06': 'st',
    // Soft hyphen, zero-width space, BOM, word joiner: removed. ZWNJ and
    // ZWJ are handled separately (they carry meaning between letters).
    '\u00AD': '', '\u200B': '', '\uFEFF': '', '\u2060': '',
    // Space variants -> plain space
    '\u00A0': ' ', '\u1680': ' ', '\u2000': ' ', '\u2001': ' ',
    '\u2002': ' ', '\u2003': ' ', '\u2004': ' ', '\u2005': ' ',
    '\u2006': ' ', '\u2007': ' ', '\u2008': ' ', '\u2009': ' ',
    '\u200A': ' ', '\u202F': ' ', '\u205F': ' ', '\u3000': ' ',
    // Broken quote forms -> canonical typographic quotes
    '\u201B': '\u2018', '\u201F': '\u201C',
    // Hyphen variants -> ASCII hyphen; horizontal bar -> em dash
    '\u2010': '-', '\u2011': '-', '\u2212': '-',
    '\u2015': '\u2014',
  };

  static final RegExp _replaceable = RegExp('[${_replacements.keys.join()}]');

  /// Runs of spaces/tabs (converted MOBI text doubles them around <br>
  /// breaks: "PRIDE.  and  PREJUDICE"), and trailing spaces before a kept
  /// line break — '\n' itself survives (a verse/address line), and so does
  /// the indentation after it (code blocks, indented verse).
  static final RegExp _whitespaceRuns = RegExp(r'[ \t]{2,}|\t');
  static final RegExp _spacesAroundBreak = RegExp(r'[ \t]+\n');

  /// ZWNJ/ZWJ that are *not* between two letters, marks or emoji parts.
  /// Between them they are meaningful — Persian prefixes (ZWNJ keeps
  /// letters unjoined), Indic conjunct control, emoji ZWJ sequences
  /// (family, profession emoji) — and must survive; at a word edge they
  /// are invisible junk.
  static final RegExp _strayJoiner = RegExp(
    r'(?<![\p{L}\p{M}\p{So}\p{Sk}])[\u200C\u200D]|'
    r'[\u200C\u200D](?![\p{L}\p{M}\p{So}\p{Sk}])',
    unicode: true,
  );

  /// A physical line ending in a soft hyphen: the typesetter broke a word
  /// there. Turned into a visible hyphen so the dehyphenation pass rejoins
  /// the halves — deleting it outright would leave "under stand".
  static final RegExp _trailingSoftHyphen = RegExp('\u00AD\\s*\$');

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
      s = s.replaceAll(_strayJoiner, '');
      s = TextHygiene.composeSpacingAccents(s);
      s = TextHygiene.composeNfc(s);
      // Before whitespace collapse: the double space between letter-spaced
      // words is the only word-boundary signal there is.
      s = TextHygiene.collapseLetterSpacing(s);
      return s
          .replaceAll(_whitespaceRuns, ' ')
          .replaceAll(_spacesAroundBreak, '\n');
    });
  }
}
