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
/// "A", "I" and "O" are words themselves, so "A long" may be "Along" or
/// the article. [resolveInitial] weighs that: a remainder that is no word
/// ("A lthough", "I t") joins; a joined form that is no word ("A small")
/// stays apart; when both read, a few bigram rules on the next word
/// decide ("A long time" / "Along the river", "A way of" / "Away from").
/// Layout evidence from the PDF analyzer ([RawBlock.leadInitial]) breaks
/// the remaining ties: an enlarged initial or a layout-wide gap joins, a
/// body-size initial with an ordinary space stays a word. Without either,
/// a true tie is left as it is.
///
/// After a merge, a capitals lead-in ("T" + "HE QUICK BROWN fox") is the
/// small-caps convention for a chapter's first words, not shouting: the
/// run is lower-cased, keeping words the rest of the book capitalises
/// (names) and "I".
/// How a lone "A"/"I"/"O" and the word after it read; see
/// [DropCapPass.resolveInitial].
enum InitialVerdict {
  /// The remainder is no word but the joined form is ("A lthough").
  strongJoin,

  /// Both are words and the context favours one word ("Along the").
  join,

  /// Both are words and the context favours two ("A long time").
  split,

  /// The joined form is no word ("A small").
  strongSplit,

  /// Neither the remainder nor the joined form is a known word.
  nonWord,

  /// Both are words and nothing tips the balance.
  unknown,
}

class DropCapPass implements CleanupPass {
  const DropCapPass(this.dictionary);

  final FrequencySet dictionary;

  static final RegExp _capBlock = RegExp(
    r'''^(["“‘'«(]?)\s*(\p{Lu})$''',
    unicode: true,
  );
  static final RegExp _firstWord = RegExp(r'^(\p{L}+)', unicode: true);
  static final RegExp _inParagraph = RegExp(
    r'''^(["“‘'«(]?)(\p{Lu}) (\p{Ll}+)(?!\p{L})''',
    unicode: true,
  );
  static final RegExp _nextWord = RegExp(r'^\s+(\p{L}+)', unicode: true);
  static final RegExp _closingPunct = RegExp(r'^[,.;:!?]');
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
            final separate = _keepsSpace(block, next, letter);
            final prefix = '${capMatch.group(1)!}$letter${separate ? ' ' : ''}';
            final body = next.text.trimLeft();
            final offset = next.text.length - body.length;
            final merged = next.withText(
              '$prefix$body',
              newSpans: [
                for (final s in next.spans) s.shift(prefix.length - offset),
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
          final letter = m.group(2)!;
          final fragment = m.group(3)!;
          if (_joinsInParagraph(block, letter, fragment, m.end)) {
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

    final startsLower = _lower.hasMatch(word[0]);
    final isOneLetterWord = _oneLetterWords.contains(letter);
    if (startsLower && !isOneLetterWord) return true;
    // "I" + "t was" (fragment isn't a word) or "A" + "nd" → merge;
    // "A" + "small dog" → leave.
    return !_isRemainderWord(word.toLowerCase()) ||
        _isKnownWord(letter, word.toLowerCase());
  }

  /// Whether a merged cap block keeps a space before [next]'s first word
  /// ("A" + "small dog" → "A small dog").
  bool _keepsSpace(RawBlock cap, RawBlock next, String letter) {
    if (!_oneLetterWords.contains(letter)) return false;
    final body = next.text.trimLeft();
    final m = _firstWord.firstMatch(body)!;
    final word = m.group(1)!;
    if (!_lower.hasMatch(word[0])) {
      // "A" + "HE…" small caps: only the dictionary can tell.
      return _isRemainderWord(word.toLowerCase()) &&
          !_isKnownWord(letter, word.toLowerCase());
    }
    final verdict = resolveInitial(letter, word, body.substring(m.end));
    final capSize = cap.fontSize;
    final nextSize = next.fontSize;
    final enlarged =
        capSize != null &&
        nextSize != null &&
        nextSize > 0 &&
        capSize >= nextSize * 1.6;
    return switch (verdict) {
      InitialVerdict.strongJoin || InitialVerdict.join => false,
      InitialVerdict.strongSplit || InitialVerdict.split => true,
      // A remainder that is no word: the cap is its first letter.
      InitialVerdict.nonWord => false,
      // A real drop cap is decorative: the space between it and the text
      // is layout, so a tie reads as one word.
      InitialVerdict.unknown => !enlarged,
    };
  }

  /// Whether a paragraph opening "[letter] [fragment]…" is a spaced drop
  /// cap to close up. [end] is where the fragment ends in the text.
  bool _joinsInParagraph(
    RawBlock block,
    String letter,
    String fragment,
    int end,
  ) {
    if (!_oneLetterWords.contains(letter)) {
      return _isKnownWord(letter, fragment);
    }
    final verdict = resolveInitial(letter, fragment, block.text.substring(end));
    final lead = block.leadInitial;
    final enlarged = lead != null && (lead.scale >= 1.3 || lead.wideGap);
    final bodySize = lead != null && lead.scale < 1.15 && !lead.wideGap;
    switch (verdict) {
      case InitialVerdict.strongJoin:
        return true;
      case InitialVerdict.nonWord:
        // "A priori", "O sole mio": not ours to join without evidence.
        return enlarged;
      case InitialVerdict.strongSplit || InitialVerdict.split:
        return false;
      case InitialVerdict.join:
        return !bodySize;
      case InitialVerdict.unknown:
        return enlarged;
    }
  }

  /// How "[letter] [fragment][rest]" reads, where [letter] is "A", "I" or
  /// "O", [fragment] the lower-case word after it and [rest] the text
  /// after the fragment.
  InitialVerdict resolveInitial(String letter, String fragment, String rest) {
    final f = fragment.toLowerCase();
    final remainderIsWord = _isRemainderWord(f);
    final joinedIsWord = _isKnownWord(letter, f);
    if (!remainderIsWord) {
      return joinedIsWord ? InitialVerdict.strongJoin : InitialVerdict.nonWord;
    }
    if (!joinedIsWord) return InitialVerdict.strongSplit; // "A small dog"

    // Both readings are words: "A long" / "Along".
    // The article "a" never comes before a vowel ("A nother", "A ugust").
    if (letter == 'A' && 'aeio'.contains(f[0])) return InitialVerdict.join;
    // "Again," / "Away." — a bare noun or adjective after the article
    // can't end the phrase.
    if (_closingPunct.hasMatch(rest)) return InitialVerdict.join;
    final next = _nextWord.firstMatch(rest)?.group(1)?.toLowerCase();
    if (next == null) return InitialVerdict.unknown;
    final joined = '${letter.toLowerCase()}$f';
    if (next == 'of') {
      // "A way of", "A part of" — but "Ahead of" is just as likely.
      return joined == 'ahead' ? InitialVerdict.unknown : InitialVerdict.split;
    }
    if (_joinFollowers.contains(next)) return InitialVerdict.join;
    if (_verbs.contains(next)) {
      // "Along came…" (an adjective needs its noun) vs "A part was…".
      if (_adjectives.contains(f)) return InitialVerdict.join;
      if (_nouns.contains(f)) return InitialVerdict.split;
      return InitialVerdict.unknown;
    }
    // "A long time", "A round table", "A new day": article + adjective +
    // noun.
    if (_adjectives.contains(f) && !_functionWords.contains(next)) {
      return InitialVerdict.split;
    }
    return InitialVerdict.unknown;
  }

  /// A word that can stand on its own after the initial. Single letters
  /// and rare two-letter entries of the frequency list ("ma", "th") don't.
  bool _isRemainderWord(String f) {
    if (f.length < 2) return false;
    if (f.length == 2) return _twoLetterWords.contains(f);
    return dictionary.contains(f) || _extraRemainders.contains(f);
  }

  /// Whether [letter] + [f] spells a known word.
  bool _isKnownWord(String letter, String f) {
    final joined = '${letter.toLowerCase()}$f';
    if (dictionary.contains(joined) || _initialWords.contains(joined)) {
      return true;
    }
    // Turkish dotless capital: "I" + "şık" is "ışık".
    return letter == 'I' && _initialWords.contains('ı$f');
  }

  static const Set<String> _oneLetterWords = {'A', 'I', 'O'};

  /// Words a drop cap may open that the top-2000 list lacks or that need
  /// to be known for certain: A-/I-/O- words, plus common Turkish ones.
  static const Set<String> _initialWords = {
    // English
    'aboard', 'abroad', 'across', 'afar', 'again', 'ago', 'ah', 'ahead', //
    'alike', 'alight', 'alone', 'aloud', 'amid', 'amidst', 'anew', 'apart',
    'aside', 'ashore', 'asleep', 'awake', 'aware', 'awhile', 'around',
    'along', 'away', 'another', 'although', 'among', 'amongst', 'oh', 'ours',
    'itself', 'into', 'once', 'over', 'onto', 'only', 'open', 'owing',
    'idea', 'ideal', 'item', 'its', 'instead', 'indeed',
    // Turkish
    'ama', 'ancak', 'artık', 'aslında', 'ayrıca', 'acaba', 'adam', 'akşam',
    'anne', 'oda', 'okul', 'onun', 'onlar', 'orada', 'oysa', 'olarak',
    'ışık', 'için', 'ile', 'iki', 'ilk', 'işte', 'bir', 'bu', 'ben', 'sen',
    'sonra', 'şimdi',
  };

  /// Remainders that are words but may be missing from the top-2000 list.
  static const Set<String> _extraRemainders = {
    'gain', 'lone', 'broad', 'shore', 'sleep', 'wake', 'bout', 'part', //
    'round', 'way', 'long', 'head', 'side', 'light', 'new', 'cross',
  };

  static const Set<String> _twoLetterWords = {
    'am', 'an', 'as', 'at', 'be', 'by', 'da', 'do', 'go', 'he', 'if', 'in', //
    'is', 'it', 'me', 'my', 'no', 'of', 'oh', 'on', 'or', 'so', 'to', 'up',
    'us', 'we',
  };

  /// After these the adverb/preposition reading wins: "Along the river",
  /// "Away from", "Around him", "Again a…".
  static const Set<String> _joinFollowers = {
    'the', 'a', 'an', 'his', 'her', 'its', 'their', 'my', 'your', 'our', //
    'this', 'these', 'those', 'every', 'each', 'him', 'them', 'me', 'us',
    'from', 'and', 'he', 'she', 'it', 'they', 'we', 'i', 'you',
  };

  static const Set<String> _verbs = {
    'came', 'went', 'was', 'were', 'is', 'are', 'had', 'has', 'have', //
    'comes', 'goes', 'ran', 'walked', 'stood', 'lay', 'seemed', 'will',
    'would', 'could', 'should', 'must', 'can', 'did',
  };

  static const Set<String> _adjectives = {
    'long',
    'new',
    'light',
    'broad',
    'round',
    'lone',
  };

  static const Set<String> _nouns = {
    'way', 'part', 'gain', 'head', 'side', 'bout', 'cross', 'shore', //
    'while',
  };

  static const Set<String> _functionWords = {
    'to', 'in', 'on', 'at', 'by', 'for', 'with', 'as', 'or', 'but', 'if', //
    'than', 'that', 'not', 'so', 'into', 'upon', 'off', 'up', 'down', 'out',
    'over', 'under', 'through',
  };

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
    final first = _letters
        .allMatches(matches.first.group(0)!)
        .map((x) => x.group(0));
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
