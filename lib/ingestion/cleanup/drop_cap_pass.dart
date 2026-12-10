import '../enrichment/frequency_set.dart';
import '../extractors/raw_block.dart';
import 'cleanup_pass.dart';

/// Re-joins drop caps (and raised initials) to the rest of their word.
///
/// Typeset books open chapters with an oversized first letter. Every
/// layout-based extractor sees it as its own glyph run: PDF gives a lone
/// "T" line at 3× body size next to "he quick brown fox…", EPUB/HTML
/// sometimes gives `<span class="dropcap">T</span>` as a separate block,
/// OCR returns a separate line. Left alone, the RSVP stream flashes "T"
/// then "he". This pass is format-agnostic:
///
///  * **Size evidence** (coordinate sources): a block that is one letter
///    (optionally after an opening quote) set at ≥ 1.6× the size of the
///    next block always merges.
///  * **Text evidence** (no sizes): a lone capital followed by a block
///    that starts with a word fragment merges when the dictionary agrees —
///    "T"+"he" → "The", "I"+"t was" → "It was", but "A"+"small dog" stays
///    "A small dog" because "small" is a word and "asmall" is not.
///  * **In-paragraph split**: a paragraph that *starts* "T he …" (the
///    extractor kept the cap in the same block but spaced) merges only
///    when the joined form is a dictionary word.
///
/// After a merge, a capitals lead-in ("T" + "HE QUICK BROWN fox") is the
/// small-caps convention for a chapter's first words, not shouting: the
/// run is lower-cased, keeping words the rest of the book capitalises
/// (names) and "I".
class DropCapPass implements CleanupPass {
  const DropCapPass(this.dictionary);

  final FrequencySet dictionary;

  static final RegExp _capBlock = RegExp(
    r'''^(["“‘'«(]?)\s*(\p{Lu})$''',
    unicode: true,
  );
  static final RegExp _firstWord = RegExp(r'^(\p{L}+)', unicode: true);
  static final RegExp _inParagraph = RegExp(
    r'''^(["“‘'«(]?)(\p{Lu}) (\p{Ll}+)\b''',
    unicode: true,
  );
  static final RegExp _upper = RegExp(r'\p{Lu}', unicode: true);
  static final RegExp _lower = RegExp(r'\p{Ll}', unicode: true);
  static final RegExp _wordToken = RegExp(r'\S+');
  static final RegExp _letters = RegExp(r'\p{L}+', unicode: true);
  static final RegExp _sentenceEnd = RegExp(r'[.!?…]["”’)]*$');

  @override
  List<RawBlock> run(List<RawBlock> blocks, CleanupStats stats) {
    final result = <RawBlock>[];
    final leadIns = <int>[]; // result indices whose caps run needs casing
    var i = 0;
    while (i < blocks.length) {
      final block = blocks[i];
      final capMatch = block.kind == BlockKind.heading
          ? null
          : _capBlock.firstMatch(block.text.trim());
      if (capMatch != null) {
        // The body text may follow after blank TXT lines.
        var j = i + 1;
        while (j < blocks.length && blocks[j].text.trim().isEmpty) {
          j++;
        }
        if (j < blocks.length && blocks[j].kind != BlockKind.heading) {
          final next = blocks[j];
          final letter = capMatch.group(2)!;
          if (_shouldMerge(block, next, letter)) {
            // A drop-cap "A" (or "I", "O") may be a whole word: "A" +
            // "small dog" keeps its space.
            final word = _firstWord.firstMatch(next.text.trimLeft())!.group(1)!;
            final separate =
                const {'A', 'I', 'O'}.contains(letter) &&
                dictionary.contains(word.toLowerCase()) &&
                !dictionary.contains('${letter.toLowerCase()}${word.toLowerCase()}');
            final prefix =
                '${capMatch.group(1)!}$letter${separate ? ' ' : ''}';
            final body = next.text.trimLeft();
            final offset = next.text.length - body.length;
            final merged = next.withText(
              '$prefix$body',
              newSpans: [
                for (final s in next.spans)
                  s.shift(prefix.length - offset),
              ],
            );
            result.add(merged);
            leadIns.add(result.length - 1);
            stats.dropCapsRepaired++;
            i = j + 1;
            continue;
          }
        }
      }

      // "T he quick…" inside one paragraph.
      if (block.kind != BlockKind.heading) {
        final m = _inParagraph.firstMatch(block.text);
        if (m != null) {
          final joined = '${m.group(2)!}${m.group(3)!}'.toLowerCase();
          final letter = m.group(2)!;
          final fragment = m.group(3)!;
          final isOneLetterWord = const {'A', 'I', 'O'}.contains(letter);
          if (dictionary.contains(joined) &&
              !(isOneLetterWord && dictionary.contains(fragment))) {
            final cut = m.start + m.group(1)!.length + 1; // the space
            final text =
                block.text.substring(0, cut) + block.text.substring(cut + 1);
            result.add(
              block.withText(
                text,
                newSpans: [
                  for (final s in block.spans)
                    StyleSpan(
                      s.start > cut ? s.start - 1 : s.start,
                      s.end > cut ? s.end - 1 : s.end,
                      italic: s.italic,
                      bold: s.bold,
                    ),
                ],
              ),
            );
            stats.dropCapsRepaired++;
            i++;
            continue;
          }
        }
      }

      result.add(block);
      i++;
    }

    if (leadIns.isNotEmpty) {
      final proper = _properNouns(result);
      for (final index in leadIns) {
        result[index] = _decapitalizeLeadIn(result[index], proper);
      }
    }
    return result;
  }

  bool _shouldMerge(RawBlock cap, RawBlock next, String letter) {
    final body = next.text.trimLeft();
    final word = _firstWord.firstMatch(body)?.group(1);
    if (word == null) return false; // next starts with punctuation/digit

    // Size evidence: a real drop cap is far bigger than the text it
    // starts. Trust it whatever the dictionary says.
    final capSize = cap.fontSize;
    final nextSize = next.fontSize;
    if (capSize != null && nextSize != null && nextSize > 0) {
      if (capSize >= nextSize * 1.6) return true;
      // Same size: an ordinary one-letter line, never a drop cap.
      if (capSize < nextSize * 1.2) return false;
    }

    final fragment = word.toLowerCase();
    final joined = '${letter.toLowerCase()}$fragment';
    final startsLower = _lower.hasMatch(word[0]);
    final isOneLetterWord = const {'A', 'I', 'O'}.contains(letter);
    if (startsLower && !isOneLetterWord) return true;
    // "I" + "t was" (fragment isn't a word) or "A" + "nd" → merge;
    // "A" + "small dog" → leave.
    return !dictionary.contains(fragment) || dictionary.contains(joined);
  }

  /// Words capitalised mid-sentence somewhere and never seen lower-case:
  /// names, which must survive lower-casing a small-caps lead-in.
  Set<String> _properNouns(List<RawBlock> blocks) {
    final capitalized = <String>{};
    final lowercase = <String>{};
    for (final b in blocks) {
      final tokens = _wordToken.allMatches(b.text).map((m) => m.group(0)!);
      var sentenceStart = true;
      for (final t in tokens) {
        final core = _letters.firstMatch(t)?.group(0);
        if (core != null && core.length > 1) {
          final isTitle =
              _upper.hasMatch(core[0]) && _lower.hasMatch(core.substring(1));
          final isLower = _lower.hasMatch(core[0]);
          if (isLower) {
            lowercase.add(core.toLowerCase());
          } else if (isTitle && !sentenceStart) {
            capitalized.add(core.toLowerCase());
          }
        }
        sentenceStart = _sentenceEnd.hasMatch(t);
      }
    }
    return capitalized.difference(lowercase);
  }

  /// "THE QUICK BROWN fox" → "The quick brown fox". Only when lower-case
  /// text follows the capitals in the same block — an all-caps block is a
  /// heading or deliberate emphasis, not a lead-in.
  RawBlock _decapitalizeLeadIn(RawBlock block, Set<String> proper) {
    final matches = _wordToken.allMatches(block.text).toList();
    var runEnd = 0; // number of leading all-caps words
    for (final m in matches) {
      final letters = _letters.allMatches(m.group(0)!).map((x) => x.group(0));
      final joined = letters.join();
      if (joined.isEmpty) break;
      if (_lower.hasMatch(joined)) break;
      runEnd++;
    }
    if (runEnd == 0 || runEnd == matches.length) return block;
    // The first word is the drop cap + rest: needs at least one more
    // capital letter to count as a caps run ("THE", not "The").
    final first = _letters.allMatches(matches.first.group(0)!).map(
      (x) => x.group(0),
    );
    if (runEnd == 1 && first.join().length < 2) return block;

    // Case changes keep lengths (bar exotic letters), so spans still fit.
    return block.withText(_recase(block.text, matches, runEnd, proper));
  }

  String _recase(
    String text,
    List<RegExpMatch> matches,
    int runEnd,
    Set<String> proper,
  ) {
    final buf = StringBuffer();
    var cursor = 0;
    for (var w = 0; w < runEnd; w++) {
      final m = matches[w];
      buf.write(text.substring(cursor, m.start));
      final word = m.group(0)!;
      final core = _letters.firstMatch(word)?.group(0) ?? '';
      String recased;
      if (core == 'I' || proper.contains(core.toLowerCase())) {
        recased = _titleCase(word);
        if (core == 'I') recased = word;
      } else if (w == 0) {
        recased = _titleCase(word);
      } else {
        recased = word.toLowerCase();
      }
      buf.write(recased);
      cursor = m.end;
    }
    buf.write(text.substring(cursor));
    return buf.toString();
  }

  String _titleCase(String word) {
    final lower = word.toLowerCase();
    final idx = lower.indexOf(_letters);
    if (idx < 0) return lower;
    return lower.substring(0, idx) +
        lower[idx].toUpperCase() +
        lower.substring(idx + 1);
  }
}
