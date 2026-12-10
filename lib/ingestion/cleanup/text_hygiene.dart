import '../enrichment/frequency_set.dart';
import 'unicode_compositions.dart';

/// Character-level repairs shared by the cleanup passes and the PDF
/// extractor (which runs some of them before the passes see the text,
/// because it still has glyph geometry to disambiguate with).
///
/// Everything here is pure string → string so it is trivially testable and
/// safe inside the ingestion isolate.
abstract final class TextHygiene {
  // ---------------------------------------------------------------------
  // Unicode composition (NFC subset)
  // ---------------------------------------------------------------------

  static bool _isCombining(int cp) =>
      (cp >= 0x0300 && cp <= 0x036F) || (cp >= 0x1DC0 && cp <= 0x1DFF);

  /// Canonical composition for Latin, Greek and Cyrillic: "e" + U+0301
  /// becomes "é". Dart has no built-in normalizer, and decomposed text is
  /// common in PDFs (TeX output, macOS file names) — left alone it splits
  /// words in the RSVP stream and defeats dictionary checks. Marks that
  /// don't compose with their base are kept, so nothing is lost.
  static String composeNfc(String input) {
    if (!input.runes.any(_isCombining)) return input;
    final out = <int>[];
    for (final cp in input.runes) {
      if (_isCombining(cp) && out.isNotEmpty) {
        final composed = kCanonicalCompositions[(out.last << 16) | cp];
        if (composed != null) {
          out[out.length - 1] = composed;
          continue;
        }
      }
      out.add(cp);
    }
    return String.fromCharCodes(out);
  }

  /// Spacing (non-combining) accents some PDF producers emit as separate
  /// glyphs next to the base letter: "s¸" for ş, "g˘" for ğ, "u¨" for ü.
  /// Only marks that never double as punctuation are handled at text
  /// level — the acute and grave accents are also used as apostrophes
  /// ("don´t"), so those are left for the PDF extractor, which can check
  /// that the accent glyph actually overlaps a letter.
  static const Map<int, int> spacingToCombining = {
    0x00A8: 0x0308, // ¨ diaeresis
    0x02D8: 0x0306, // ˘ breve
    0x00B8: 0x0327, // ¸ cedilla
    0x02C7: 0x030C, // ˇ caron
    0x02DB: 0x0328, // ˛ ogonek
    0x02DD: 0x030B, // ˝ double acute
    0x02DA: 0x030A, // ˚ ring
    0x02D9: 0x0307, // ˙ dot above
  };

  /// The ambiguous spacing accents (also apostrophes / backticks).
  static const Map<int, int> ambiguousSpacingToCombining = {
    0x00B4: 0x0301, // ´ acute
    0x0060: 0x0300, // ` grave
    0x02C6: 0x0302, // ˆ circumflex
    0x02DC: 0x0303, // ˜ tilde
    0x00AF: 0x0304, // ¯ macron
  };

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// Folds a spacing accent into the letter before it (or, failing that,
  /// the letter after it) when the pair composes to a real precomposed
  /// character. An optional single space between them is absorbed ("s ¸"
  /// happens when the accent glyph was positioned separately).
  static String composeSpacingAccents(String input, {bool ambiguous = false}) {
    bool isAccent(int cp) =>
        spacingToCombining.containsKey(cp) ||
        (ambiguous && ambiguousSpacingToCombining.containsKey(cp));
    if (!input.runes.any(isAccent)) return input;
    int? markOf(int cp) =>
        spacingToCombining[cp] ??
        (ambiguous ? ambiguousSpacingToCombining[cp] : null);

    final cps = input.runes.toList();
    final out = <int>[];
    var i = 0;
    while (i < cps.length) {
      final cp = cps[i];
      final mark = markOf(cp);
      if (mark != null) {
        // Prefer the preceding letter (TeX order: base, then accent).
        if (out.isNotEmpty) {
          final composed = kCanonicalCompositions[(out.last << 16) | mark];
          if (composed != null) {
            out[out.length - 1] = composed;
            i++;
            continue;
          }
        }
        // Accent before its base ("¨u").
        if (i + 1 < cps.length) {
          final composed = kCanonicalCompositions[(cps[i + 1] << 16) | mark];
          if (composed != null) {
            out.add(composed);
            i += 2;
            continue;
          }
        }
      }
      out.add(cp);
      i++;
    }
    return String.fromCharCodes(out);
  }

  // ---------------------------------------------------------------------
  // Broken encodings
  // ---------------------------------------------------------------------

  /// pdfminer-style "(cid:123)" placeholders for glyphs with no Unicode.
  static final RegExp cidPlaceholder = RegExp(r'\(cid:\d+\)');

  static bool isPrivateUse(int cp) =>
      (cp >= 0xE000 && cp <= 0xF8FF) ||
      (cp >= 0xF0000 && cp <= 0xFFFFD) ||
      (cp >= 0x100000 && cp <= 0x10FFFD);

  /// A code point that can't be real text: private-use glyph IDs, the
  /// replacement character, C0/C1 controls (fonts without a ToUnicode
  /// map often surface raw glyph indices as control characters).
  static bool isGarbageCodePoint(int cp) =>
      isPrivateUse(cp) ||
      cp == 0xFFFD ||
      (cp < 0x20 && cp != 0x09 && cp != 0x0A && cp != 0x0D) ||
      (cp >= 0x7F && cp <= 0x9F);

  /// Removes placeholders and garbage code points. [onRemoved] receives
  /// how many units were dropped (for the quality report).
  static String stripGarbage(String input, {void Function(int)? onRemoved}) {
    var removed = 0;
    var s = input.replaceAllMapped(cidPlaceholder, (m) {
      removed++;
      return '';
    });
    if (s.runes.any(isGarbageCodePoint)) {
      final kept = <int>[];
      for (final cp in s.runes) {
        if (isGarbageCodePoint(cp)) {
          removed++;
        } else {
          kept.add(cp);
        }
      }
      s = String.fromCharCodes(kept);
    }
    if (removed > 0) onRemoved?.call(removed);
    return s;
  }

  static final RegExp _vowel = RegExp(
    r'[aeiouyàáâãäåæèéêëìíîïòóôõöøùúûüýÿıœāăąēĕėęěīĭįōŏőūŭůűųаеёиоуыэюяіїєαεηιουω]',
    caseSensitive: false,
  );
  static final RegExp _latinLetter = RegExp(r'[A-Za-z]');
  static final RegExp _wordSplit = RegExp(r'\s+');
  static final RegExp _lettersOnly = RegExp(r'^\p{L}+$', unicode: true);
  static final RegExp _edgePunct = RegExp(
    r'''^[\s"'“”‘’(\[{«»<.,;:!?…—–-]+|[\s"'“”‘’)\]}«»>.,;:!?…—–-]+$''',
  );

  /// Fraction (0–1) of a page's non-space characters that are garbage:
  /// unmappable code points and cid placeholders, plus — for Latin
  /// text — words with no vowel at all, the signature of a font whose
  /// glyphs were mapped to the wrong letters ("Wkh tx1fn eurzq").
  static double garbageRatio(String text) {
    var nonSpace = 0;
    var bad = 0;
    for (final m in cidPlaceholder.allMatches(text)) {
      bad += m.end - m.start;
    }
    for (final cp in text.runes) {
      if (cp == 0x20 || cp == 0x0A || cp == 0x09 || cp == 0x0D) continue;
      nonSpace++;
      if (isGarbageCodePoint(cp)) bad++;
    }
    if (nonSpace == 0) return 0;
    var ratio = bad / nonSpace;

    // Vowel-less Latin words: only meaningful with enough words.
    final words = text
        .split(_wordSplit)
        .map((w) => w.replaceAll(_edgePunct, ''))
        .where((w) => w.length >= 3 && _lettersOnly.hasMatch(w))
        .where((w) => _latinLetter.hasMatch(w))
        .toList();
    if (words.length >= 20) {
      final vowelless = words.where((w) => !_vowel.hasMatch(w)).length;
      final f = vowelless / words.length;
      // Real prose has a few ("rhythm", "nth", abbreviations); a broken
      // font mapping makes a large share of words unpronounceable.
      if (f > 0.35) ratio = ratio < f ? f : ratio;
    }
    return ratio.clamp(0.0, 1.0);
  }

  /// How many words in [text] look like real words: in the frequency
  /// dictionary, or letters-only with a vowel and no garbage. Used to
  /// choose between two text engines for the same page.
  static int plausibleWordCount(String text, FrequencySet dictionary) {
    var n = 0;
    for (final raw in text.split(_wordSplit)) {
      final w = raw.replaceAll(_edgePunct, '');
      if (w.isEmpty) continue;
      if (w.runes.any(isGarbageCodePoint) || w.contains('(cid:')) continue;
      if (dictionary.contains(w.toLowerCase())) {
        n += 2; // dictionary hits count double: strongest evidence
        continue;
      }
      if (!_lettersOnly.hasMatch(w)) continue;
      if (!_letter.hasMatch(w)) continue;
      if (_latinLetter.hasMatch(w) && !_vowel.hasMatch(w)) continue;
      n++;
    }
    return n;
  }

  // ---------------------------------------------------------------------
  // Letter-spaced text
  // ---------------------------------------------------------------------

  static final RegExp _singleLetter = RegExp(r'^\p{L}$', unicode: true);
  static final RegExp _spaceRun = RegExp(r' +');

  /// Collapses letter-spaced display type back into words:
  /// "C h a p t e r" → "Chapter", "T H E  E N D" → "THE END" (a wider gap
  /// — two or more spaces — between letters is the word boundary).
  ///
  /// A run needs at least four single letters, or three when they are all
  /// capitals, so ordinary prose containing "a" or "I" never matches.
  static String collapseLetterSpacing(String input) {
    if (!input.contains(' ') || input.trim().isEmpty) return input;
    // Tokens and the space-run lengths between them.
    final tokens = <String>[];
    final gaps = <int>[]; // gaps[i] = spaces between tokens[i] and [i+1]
    var cursor = 0;
    final leading = input.length - input.trimLeft().length;
    final trailing = input.length - input.trimRight().length;
    final core = input.substring(leading, input.length - trailing);
    for (final m in _spaceRun.allMatches(core)) {
      tokens.add(core.substring(cursor, m.start));
      gaps.add(m.end - m.start);
      cursor = m.end;
    }
    tokens.add(core.substring(cursor));
    if (tokens.length < 3) return input;

    final out = StringBuffer(input.substring(0, leading));
    var i = 0;
    var changed = false;
    while (i < tokens.length) {
      // Find a maximal run of single letters starting at i.
      var j = i;
      while (j < tokens.length && _singleLetter.hasMatch(tokens[j])) {
        if (j > i && gaps[j - 1] > 3) break;
        j++;
      }
      final runLength = j - i;
      final run = tokens.sublist(i, j);
      final allCaps = run.every((t) => t.toUpperCase() == t);
      if (runLength >= 4 || (runLength >= 3 && allCaps)) {
        final minGap = [
          for (var k = i; k < j - 1; k++) gaps[k],
        ].reduce((a, b) => a < b ? a : b);
        final buf = StringBuffer();
        for (var k = i; k < j; k++) {
          buf.write(tokens[k]);
          if (k < j - 1 && gaps[k] > minGap) buf.write(' ');
        }
        out.write(buf);
        changed = true;
      } else {
        for (var k = i; k < j; k++) {
          out.write(tokens[k]);
          if (k < j - 1) out.write(' ' * gaps[k]);
        }
        if (runLength == 0) {
          out.write(tokens[i]);
          j = i + 1;
        }
      }
      if (j < tokens.length) out.write(' ' * gaps[j - 1]);
      i = j;
    }
    out.write(input.substring(input.length - trailing));
    return changed ? out.toString() : input;
  }
}
