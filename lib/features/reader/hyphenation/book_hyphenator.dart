import 'dart:collection';

import '../../../models/token.dart';
import 'liang_hyphenator.dart';

/// The soft hyphen: invisible unless the layout breaks the line there, in
/// which case a hyphen is drawn at the end of the line.
const String kSoftHyphen = '­';
const int kSoftHyphenUnit = 0x00AD;

/// Words shorter than this many letters are never hyphenated: the saving is
/// tiny and a two-and-three split of a five-letter word reads badly.
const int kMinHyphenatedLetters = 6;

/// A token's display text with soft hyphens, and where they went.
class HyphenatedToken {
  const HyphenatedToken(this.text, this.inserted);

  /// The token text with a [kSoftHyphen] at every permitted break.
  final String text;

  /// Offsets in [text] of the inserted soft hyphens, ascending.
  final List<int> inserted;
}

/// Hyphenation for one book: the language's [LiangHyphenator] plus the
/// typographic rules of what may be broken.
///
/// Never touches the token stream; [hyphenate] returns display text for a
/// token, and the layout keeps a [DisplayOffsetMap] of what it inserted.
///
/// Rules: headings, verse, centred lines are excluded by the caller (they
/// are paragraph-level); here a word is left alone when it is shorter than
/// [kMinHyphenatedLetters] letters, a proper noun (capitalized mid-sentence,
/// as the tokenizer flags it), an acronym (all capitals), a number or
/// contains digits, or a URL / e-mail / path.
class BookHyphenator {
  BookHyphenator(this.patterns);

  final LiangHyphenator patterns;

  String get language => patterns.language;

  /// Per-word memo: books repeat words endlessly, and layout runs again on
  /// every resize. Bounded; cleared wholesale when full.
  final Map<String, List<int>> _memo = HashMap();
  static const int _memoLimit = 20000;

  static final Expando<_Detected> _byBook = Expando('hyphenator');

  /// The hyphenator for the book whose token stream is [tokens], detecting
  /// its language from the text once (cached per token list). Null when the
  /// language is unknown or has no bundled patterns.
  ///
  /// [language] (a declared language tag) wins over detection when it has
  /// patterns.
  static BookHyphenator? forTokens(List<Token> tokens, {String? language}) {
    final cached = _byBook[tokens];
    if (cached != null && cached.declared == language) return cached.value;
    BookHyphenator? value;
    final declared = language == null
        ? null
        : LiangHyphenator.bundled(language);
    if (declared != null) {
      value = _shared(declared.language);
    } else {
      final detected = detectBookLanguage(tokens);
      value = detected == null ? null : _shared(detected);
    }
    _byBook[tokens] = _Detected(language, value);
    return value;
  }

  static final Map<String, BookHyphenator> _instances = {};

  static BookHyphenator? _shared(String tag) {
    final hit = _instances[tag];
    if (hit != null) return hit;
    final patterns = LiangHyphenator.bundled(tag);
    if (patterns == null) return null;
    return _instances[tag] = BookHyphenator(patterns);
  }

  /// Shared hyphenator for a bundled language tag (tests, the settings
  /// sample).
  static BookHyphenator? forLanguage(String tag) => _shared(tag);

  /// [token]'s display text with soft hyphens, or null when it is left as
  /// is.
  HyphenatedToken? hyphenate(Token token) {
    if (token.isProperNoun || token.isNumber || token.isHeading) return null;
    return hyphenateWord(token.text);
  }

  /// Hyphenates a bare word (with any surrounding punctuation), applying
  /// every word-level rule except the proper-noun flag (which needs the
  /// token's sentence position). [sentenceStart] false treats a capitalized
  /// word as a proper noun.
  HyphenatedToken? hyphenateWord(String text, {bool sentenceStart = true}) {
    if (text.length < kMinHyphenatedLetters || _looksLikeAddress(text)) {
      return null;
    }
    List<int>? breaks;
    var i = 0;
    final n = text.length;
    while (i < n) {
      if (!_isLetter(text.codeUnitAt(i))) {
        // Digits anywhere: a code, a model number, a date — leave it.
        final u = text.codeUnitAt(i);
        if (u >= 0x30 && u <= 0x39) return null;
        i++;
        continue;
      }
      var j = i;
      while (j < n && _isLetter(text.codeUnitAt(j))) {
        j++;
      }
      // A run of letters followed by a combining mark or a surrogate is
      // outside what the patterns cover.
      if (j < n && _isMarkOrSurrogate(text.codeUnitAt(j))) return null;
      final run = text.substring(i, j);
      for (final b in _runBreaks(run, sentenceStart: sentenceStart && i == 0)) {
        (breaks ??= []).add(i + b);
      }
      i = j;
    }
    if (breaks == null || breaks.isEmpty) return null;
    final out = StringBuffer();
    final inserted = <int>[];
    var from = 0;
    for (final b in breaks) {
      out.write(text.substring(from, b));
      inserted.add(out.length);
      out.write(kSoftHyphen);
      from = b;
    }
    out.write(text.substring(from));
    return HyphenatedToken(out.toString(), inserted);
  }

  /// Free text (a settings sample, not a book) with soft hyphens: words
  /// are split on spaces, a capitalized word counts as a proper noun
  /// unless it opens a sentence, and the last word is never broken.
  String hyphenateText(String text) {
    final out = StringBuffer();
    var sentenceStart = true;
    final words = text.split(' ');
    for (var i = 0; i < words.length; i++) {
      if (i > 0) out.write(' ');
      final w = words[i];
      // The last word stays whole, as in a book paragraph.
      final last = i == words.length - 1;
      out.write(
        (last ? null : hyphenateWord(w, sentenceStart: sentenceStart))?.text ??
            w,
      );
      if (w.isNotEmpty) {
        sentenceStart = RegExp(r'[.!?…]["”’»)]*$').hasMatch(w);
      }
    }
    return out.toString();
  }

  List<int> _runBreaks(String run, {required bool sentenceStart}) {
    if (run.length < kMinHyphenatedLetters) return const [];
    final first = run.codeUnitAt(0);
    if (_isUpper(first)) {
      // An acronym or shouted word: leave it.
      if (run.length > 1 && _isUpper(run.codeUnitAt(1))) return const [];
      // Capitalized after the sentence start: a proper noun.
      if (!sentenceStart) return const [];
    }
    final lower = _lower(run);
    if (lower == null) return const [];
    final hit = _memo[lower];
    if (hit != null) return hit;
    if (_memo.length >= _memoLimit) _memo.clear();
    return _memo[lower] = patterns.breaks(lower);
  }

  /// Lower-cases [run] one code unit for one code unit (so offsets hold),
  /// the Turkish way for Turkish (I → ı, İ → i). Null if some letter has
  /// no single-unit lower case.
  String? _lower(String run) {
    final tr = patterns.language == 'tr';
    final out = StringBuffer();
    for (final unit in run.codeUnits) {
      if (tr && unit == 0x49) {
        out.writeCharCode(0x131); // I → ı
      } else if (unit == 0x130) {
        out.writeCharCode(0x69); // İ → i
      } else {
        final c = String.fromCharCode(unit);
        final l = c.toLowerCase();
        if (l.length != 1) return null;
        out.write(l);
      }
    }
    return out.toString();
  }

  static bool _isLetter(int u) {
    if ((u >= 0x61 && u <= 0x7A) || (u >= 0x41 && u <= 0x5A)) return true;
    if (u < 0xC0) return false;
    if (u == 0xD7 || u == 0xF7) return false;
    if (_isMarkOrSurrogate(u)) return false;
    if (u == kSoftHyphenUnit) return false;
    // Cased letters (Latin, Greek, Cyrillic…) differ between cases.
    final c = String.fromCharCode(u);
    return c.toLowerCase() != c.toUpperCase() || u == 0xDF; // ß
  }

  static bool _isUpper(int u) {
    final c = String.fromCharCode(u);
    return c.toUpperCase() == c && c.toLowerCase() != c;
  }

  static bool _isMarkOrSurrogate(int u) =>
      (u >= 0x0300 && u <= 0x036F) || (u >= 0xD800 && u <= 0xDFFF);

  static final RegExp _domain = RegExp(
    r'[A-Za-z0-9-]\.(com|org|net|edu|gov|io|co|uk|de|fr|tr|info|html?|php)\b',
    caseSensitive: false,
  );

  /// URLs, e-mail addresses, paths, handles and code-ish identifiers.
  static bool _looksLikeAddress(String t) =>
      t.contains('://') ||
      t.startsWith('www.') ||
      t.contains('@') ||
      t.contains('/') ||
      t.contains(r'\') ||
      t.contains('_') ||
      _domain.hasMatch(t);
}

class _Detected {
  const _Detected(this.declared, this.value);
  final String? declared;
  final BookHyphenator? value;
}

/// Distinctive function words per bundled language. Short, frequent and
/// mostly unambiguous; a few overlaps are fine because only the clear
/// winner counts.
const Map<String, Set<String>> _stopwords = {
  'en': {
    'the',
    'and',
    'of',
    'to',
    'that',
    'was',
    'with',
    'his',
    'her',
    'you',
    'is',
    'it',
    'he',
    'she',
    'which',
    'were',
    'have',
    'this',
    'not',
    'for',
    'they',
    'had',
    'but',
    'from',
  },
  'tr': {
    've',
    'bir',
    'bu',
    'için',
    'ile',
    'çok',
    'ama',
    'gibi',
    'daha',
    'ne',
    'olan',
    'kadar',
    'sonra',
    'değil',
    'her',
    'şey',
    'ben',
    'sen',
    'onu',
    'diye',
    'da',
    'de',
    'mi',
    'o',
  },
  'de': {
    'der',
    'die',
    'und',
    'das',
    'nicht',
    'ist',
    'ich',
    'sie',
    'mit',
    'sich',
    'auf',
    'dem',
    'den',
    'ein',
    'eine',
    'zu',
    'es',
    'auch',
    'war',
    'wie',
  },
  'fr': {
    'le',
    'les',
    'et',
    'des',
    'est',
    'une',
    'que',
    'qui',
    'dans',
    'pour',
    'pas',
    'sur',
    'au',
    'du',
    'il',
    'elle',
    'ne',
    'se',
    'plus',
    'avec',
  },
  'es': {
    'el',
    'los',
    'las',
    'que',
    'y',
    'del',
    'por',
    'una',
    'con',
    'para',
    'es',
    'se',
    'su',
    'lo',
    'como',
    'pero',
    'más',
    'al',
    'fue',
    'sus',
  },
  'it': {
    'il',
    'di',
    'che',
    'e',
    'non',
    'per',
    'una',
    'sono',
    'della',
    'gli',
    'le',
    'mi',
    'si',
    'ma',
    'ha',
    'con',
    'del',
    'lo',
    'anche',
    'questo',
  },
  'pt': {
    'o',
    'os',
    'que',
    'não',
    'uma',
    'com',
    'para',
    'se',
    'do',
    'da',
    'em',
    'por',
    'mais',
    'mas',
    'como',
    'ao',
    'ele',
    'ela',
    'foi',
    'dos',
  },
  'nl': {
    'de',
    'het',
    'een',
    'en',
    'van',
    'ik',
    'niet',
    'dat',
    'is',
    'op',
    'te',
    'zijn',
    'er',
    'met',
    'voor',
    'maar',
    'hij',
    'ze',
    'wat',
    'aan',
  },
};

/// The bundled language [tokens] are written in, or null when no language
/// clearly dominates (or it has no patterns).
///
/// Counts distinctive function words over a sample of up to 4,000 words;
/// the winner needs at least 8 hits, 8% of the sample, and a lead of 1.4×
/// over the runner-up. Turkish letters (ğ ı ş İ) add weight to Turkish.
String? detectBookLanguage(List<Token> tokens) {
  if (tokens.isEmpty) return null;
  // Skip a little front matter (title page, contents) when the book is
  // long enough.
  final skip = tokens.length > 8000 ? tokens.length ~/ 20 : 0;
  final end = (skip + 4000).clamp(0, tokens.length);
  final scores = <String, double>{for (final k in _stopwords.keys) k: 0};
  var words = 0;
  for (var i = skip; i < end; i++) {
    final t = tokens[i];
    if (t.isHeading) continue;
    final bare = _bare(t.text);
    if (bare.isEmpty) continue;
    words++;
    final w = bare.toLowerCase();
    // Turkish capitals lower differently ("BİR" → "bir", "IŞIK" → "ışık").
    final wTr = bare.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();
    for (final e in _stopwords.entries) {
      if (e.value.contains(e.key == 'tr' ? wTr : w)) {
        scores[e.key] = scores[e.key]! + 1;
      }
    }
    for (final unit in w.codeUnits) {
      if (unit == 0x11F || unit == 0x131 || unit == 0x15F) {
        scores['tr'] = scores['tr']! + 0.5;
        break;
      }
    }
  }
  if (words == 0) return null;
  final ranked = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final best = ranked[0], second = ranked[1];
  if (best.value < 8 || best.value < words * 0.08) return null;
  if (best.value < second.value * 1.4) return null;
  return best.key;
}

/// The letters of [text] without surrounding punctuation, or '' if none.
String _bare(String text) {
  var a = 0, b = text.length;
  while (a < b && !BookHyphenator._isLetter(text.codeUnitAt(a))) {
    a++;
  }
  while (b > a && !BookHyphenator._isLetter(text.codeUnitAt(b - 1))) {
    b--;
  }
  return a >= b ? '' : text.substring(a, b);
}
