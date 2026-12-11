/// Text normalization for the on-device neural voices (Piper, Kokoro,
/// Supertonic). Book text is written for the eye: typographic quotes,
/// dialogue dashes, footnote markers, ALL-CAPS headings, Roman chapter
/// numbers and abbreviations all trip a voice model up (spelled-out
/// capitals, "dash", a read-out footnote number, a clipped "Dr.").
///
/// Normalization is done word by word so the highlight keeps working: every
/// spoken word knows which word of the original utterance it came from
/// ([SpeechText.sourceWordOf]), and the engine maps its timings back to the
/// original character offsets. A source word may expand into several spoken
/// words ("vb." → "ve benzeri") or vanish ("[12]", a lone "—").
library;

/// One utterance as the voice should read it.
class SpeechText {
  SpeechText._(
    this.source,
    this.spoken,
    this._spokenToSource,
    this.sourceWords,
  );

  /// The text as written (what the narrator's offsets refer to).
  final String source;

  /// The text handed to the model.
  final String spoken;

  /// The `\S+` words of [source], as (start, end) offsets.
  final List<({int start, int end})> sourceWords;

  /// For each `\S+` word of [spoken], the index into [sourceWords] it reads.
  final List<int> _spokenToSource;

  /// The source word index the [spokenWord]-th word of [spoken] belongs to.
  int sourceWordOf(int spokenWord) => _spokenToSource[spokenWord];

  int get spokenWordCount => _spokenToSource.length;

  /// Source-text offsets (start, end) of the word spoken as the
  /// [spokenWord]-th word of [spoken].
  ({int start, int end}) sourceRangeOf(int spokenWord) =>
      sourceWords[_spokenToSource[spokenWord]];
}

/// Context the narrator knows about an utterance (affects normalization).
enum SpeechTextKind {
  /// Ordinary running text.
  prose,

  /// A heading / chapter title: Roman numerals read as numbers.
  heading,
}

/// Normalizes [text] for a neural voice speaking language [lang] (a bare
/// code: 'en', 'tr', ...).
SpeechText normalizeForSpeech(
  String text, {
  required String lang,
  SpeechTextKind kind = SpeechTextKind.prose,
}) {
  final words = [
    for (final m in RegExp(r'\S+').allMatches(text))
      (start: m.start, end: m.end),
  ];
  final out = StringBuffer();
  final map = <int>[];
  final language = lang.toLowerCase();
  final raw = [for (final w in words) text.substring(w.start, w.end)];
  // Runs of ALL-CAPS words with a long one in them ("KARANLIK ODA") are a
  // shouted or title phrase: even their short words read as words.
  final capsPhrase = _capsPhraseMask(raw, language);

  for (var i = 0; i < raw.length; i++) {
    final parts = _normalizeWord(
      raw[i],
      lang: language,
      kind: kind,
      isFirst: i == 0,
      inCapsPhrase: capsPhrase[i],
      previous: i > 0 ? raw[i - 1] : null,
      next: i + 1 < raw.length ? raw[i + 1] : null,
      wordCount: raw.length,
    );
    for (final part in parts.expand((p) => p.split(' '))) {
      if (part.isEmpty) continue;
      // Pure punctuation (a dash turned pause, a stray "?") glues to the
      // previous spoken word: it shapes the pause, it isn't a word.
      if (_isPunctuationOnly(part)) {
        if (map.isNotEmpty) {
          final current = out.toString();
          // Don't stack a comma on a word that already ends in punctuation.
          if (!RegExp(r'[.,;:!?…]$').hasMatch(current)) out.write(part);
        }
        continue;
      }
      if (map.isNotEmpty) out.write(' ');
      out.write(part);
      map.add(i);
    }
  }
  var spoken = out.toString();
  // Nothing sayable left (a heading of symbols): read the text as is.
  if (map.isEmpty) {
    return SpeechText._(text, text, [
      for (var i = 0; i < words.length; i++) i,
    ], words);
  }
  // A clean ending helps intonation land: models end flat on a bare word
  // and hang on a comma (a trailing dash became one).
  if (RegExp(r'[,;]$').hasMatch(spoken)) {
    spoken = '${spoken.substring(0, spoken.length - 1)}.';
  } else if (!RegExp(r'[.!?…:]$').hasMatch(spoken)) {
    spoken = '$spoken.';
  }
  return SpeechText._(text, spoken, map, words);
}

/// For each word, whether it sits in a run of two or more ALL-CAPS words
/// one of which has four letters or more.
List<bool> _capsPhraseMask(List<String> raw, String lang) {
  bool caps(String w) {
    final letters = w.replaceAll(RegExp(r"[^\p{L}]", unicode: true), '');
    return letters.length >= 2 &&
        letters == upperFor(letters, lang) &&
        letters != lowerFor(letters, lang);
  }

  int letterCount(String w) =>
      w.replaceAll(RegExp(r"[^\p{L}]", unicode: true), '').length;
  final mask = List<bool>.filled(raw.length, false);
  var i = 0;
  while (i < raw.length) {
    if (!caps(raw[i])) {
      i++;
      continue;
    }
    var j = i;
    var long = false;
    while (j < raw.length && caps(raw[j])) {
      if (letterCount(raw[j]) >= 4) long = true;
      j++;
    }
    if (j - i >= 2 && long) {
      for (var k = i; k < j; k++) {
        mask[k] = true;
      }
    }
    i = j;
  }
  return mask;
}

bool _isPunctuationOnly(String s) => RegExp(r'^[.,;:!?…]+$').hasMatch(s);

// ---------------------------------------------------------------------------
// Per-word rules
// ---------------------------------------------------------------------------

const _openQuotes = '"“„«‹‘‚「『';
const _closeQuotes = '"”»›’‘」』';
final _dashes = RegExp('[—–―‒]');
final _superscripts = RegExp('[⁰¹²³⁴⁵⁶⁷⁸⁹]+');
final _footnoteBracket = RegExp(r'\[(\d{1,3}|[a-z]|\*+|†|‡)\]');
final _strayInWord = RegExp(r'[*†‡•¶§#~|_^<>{}\\=+@]');

List<String> _normalizeWord(
  String word, {
  required String lang,
  required SpeechTextKind kind,
  required bool isFirst,
  required bool inCapsPhrase,
  required String? previous,
  required String? next,
  required int wordCount,
}) {
  var w = word;

  // Footnote markers: superscript digits and bracketed refs ("word[12]").
  w = w.replaceAll(_superscripts, '').replaceAll(_footnoteBracket, '');

  // A word of dashes only: a leading dialogue dash is silent; elsewhere it
  // is a pause.
  if (w.isNotEmpty && RegExp(r'^[—–―‒-]+$').hasMatch(w)) {
    return isFirst ? const [] : const [','];
  }

  // Typographic quotes and brackets around a word are for the eye.
  w = _stripEdges(w);

  // Apostrophes inside a word ("Ankara’da", "don’t") stay, as a plain one.
  w = w.replaceAll(RegExp('[’‘`´]'), "'");

  // Stray symbols ("*", "§", "•") are never read out.
  w = w.replaceAll(_strayInWord, '');

  // Ellipsis in plain ASCII: every model's front end knows "...".
  w = w.replaceAll('…', '...').replaceAll(RegExp(r'\.{4,}'), '...');

  // A dash inside a word ("word—another", "evet–hayır") is a pause.
  final dashed = w.split(_dashes).where((p) => p.isNotEmpty).toList();
  if (dashed.length > 1) {
    return [
      for (var i = 0; i < dashed.length; i++) ...[
        ..._expandToken(
          dashed[i],
          lang: lang,
          kind: kind,
          isFirst: isFirst && i == 0,
          inCapsPhrase: inCapsPhrase,
          previous: i == 0 ? previous : dashed[i - 1],
          next: i == dashed.length - 1 ? next : dashed[i + 1],
          wordCount: wordCount,
        ),
        if (i < dashed.length - 1) ',',
      ],
    ];
  }
  w = w.replaceAll(_dashes, '');
  if (w.isEmpty) return const [];
  return _expandToken(
    w,
    lang: lang,
    kind: kind,
    isFirst: isFirst,
    inCapsPhrase: inCapsPhrase,
    previous: previous,
    next: next,
    wordCount: wordCount,
  );
}

String _stripEdges(String w) {
  var start = 0;
  var end = w.length;
  bool isEdge(String c) =>
      _openQuotes.contains(c) || _closeQuotes.contains(c) || '()[]'.contains(c);
  while (start < end && isEdge(w[start])) {
    start++;
  }
  // Trailing: quotes/brackets may sit after punctuation ('dedi.”'); keep
  // the punctuation, drop the marks.
  final tail = StringBuffer();
  var e = end;
  while (e > start) {
    final c = w[e - 1];
    if (isEdge(c)) {
      e--;
    } else if ('.,;:!?…'.contains(c)) {
      tail.write(c);
      e--;
    } else {
      break;
    }
  }
  final core = w.substring(start, e);
  final punct = tail.toString().split('').reversed.join();
  return core + punct;
}

/// Splits trailing punctuation off, rewrites the core, puts it back.
List<String> _expandToken(
  String token, {
  required String lang,
  required SpeechTextKind kind,
  required bool isFirst,
  bool inCapsPhrase = false,
  required String? previous,
  required String? next,
  required int wordCount,
}) {
  // Abbreviations first: their dot belongs to the word.
  final abbr = _expandAbbreviation(token, lang, next);
  if (abbr != null) return abbr;

  final m = RegExp(r'^(.*?)([.,;:!?…]*)$').firstMatch(token)!;
  var core = m.group(1)!;
  final punct = m.group(2)!;
  if (core.isEmpty) return punct.isEmpty ? const [] : [punct];

  // Roman numerals in a heading ("Bölüm IV", "IV.", "Chapter XII").
  final roman = _romanInHeading(
    core,
    punct: punct,
    lang: lang,
    kind: kind,
    isFirst: isFirst,
    previous: previous,
    wordCount: wordCount,
  );
  if (roman != null) return [roman];

  // Turkish thousands separators ("1.250.000") read as one number.
  if (lang == 'tr' && RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(core)) {
    core = core.replaceAll('.', '');
  }
  // "%25" is "yüzde 25" in Turkish (the sign comes first).
  if (lang == 'tr') {
    final pct = RegExp(r'^%(\d+([.,]\d+)?)$').firstMatch(core);
    if (pct != null) return ['yüzde', '${pct.group(1)}$punct'];
  }

  core = _decapitalize(core, lang, minLetters: inCapsPhrase ? 2 : 4);
  return ['$core$punct'];
}

/// ALL-CAPS words of four or more letters read as words ("KARANLIK" →
/// "Karanlık"); short ones and vowel-less ones stay (acronyms: "ABD",
/// "NATO" reads fine either way, "TBMM" must be spelled).
String _decapitalize(String core, String lang, {int minLetters = 4}) {
  final letters = core.replaceAll(RegExp(r"[^\p{L}]", unicode: true), '');
  if (letters.length < minLetters) return core;
  if (letters != upperFor(letters, lang)) return core;
  if (letters == lowerFor(letters, lang)) return core; // no case (digits, CJK)
  if (!RegExp('[AEIOUYÂÎÛÄÖÜIİÁÉÍÓÚÀÈÌÒÙ]').hasMatch(letters.toUpperCase())) {
    return core;
  }
  // Keep a suffix after an apostrophe in step: "ANKARA'DA" → "Ankara'da".
  final lower = lowerFor(core, lang);
  final firstLetter = RegExp(r'\p{L}', unicode: true).firstMatch(lower);
  if (firstLetter == null) return lower;
  final i = firstLetter.start;
  return lower.substring(0, i) +
      upperFor(lower[i], lang) +
      lower.substring(i + 1);
}

/// Locale-aware lowercase: Turkish and Azerbaijani dotted/dotless I.
String lowerFor(String s, String lang) {
  if (lang == 'tr' || lang == 'az') {
    s = s.replaceAll('I', 'ı').replaceAll('İ', 'i');
  }
  return s.toLowerCase();
}

/// Locale-aware uppercase: Turkish and Azerbaijani dotted/dotless I.
String upperFor(String s, String lang) {
  if (lang == 'tr' || lang == 'az') {
    s = s.replaceAll('i', 'İ').replaceAll('ı', 'I');
  }
  return s.toUpperCase();
}

// ---------------------------------------------------------------------------
// Abbreviations
// ---------------------------------------------------------------------------

/// Lowercase abbreviation (with its dots) → spoken words.
const Map<String, List<String>> _abbreviationsEn = {
  'dr.': ['Doctor'],
  'mr.': ['Mister'],
  'mrs.': ['Missus'],
  'ms.': ['Miz'],
  'prof.': ['Professor'],
  'jr.': ['Junior'],
  'sr.': ['Senior'],
  'st.': ['Saint'],
  'e.g.': ['for', 'example'],
  'i.e.': ['that', 'is'],
  'etc.': ['et', 'cetera'],
  'vs.': ['versus'],
  'cf.': ['compare'],
  'approx.': ['approximately'],
  'fig.': ['figure'],
  'ch.': ['chapter'],
  'vol.': ['volume'],
  'no.': ['number'],
};

const Map<String, List<String>> _abbreviationsTr = {
  'dr.': ['Doktor'],
  'prof.': ['Profesör'],
  'doç.': ['Doçent'],
  'yrd.': ['Yardımcı'],
  'av.': ['Avukat'],
  'sn.': ['Sayın'],
  'vb.': ['ve', 'benzeri'],
  'vs.': ['vesaire'],
  'vd.': ['ve', 'diğerleri'],
  'bkz.': ['bakınız'],
  'örn.': ['örneğin'],
  'yy.': ['yüzyıl'],
  'm.ö.': ['milattan', 'önce'],
  'm.s.': ['milattan', 'sonra'],
  'no.': ['numara'],
};

/// The spoken form of [token] if it is a known abbreviation, keeping any
/// punctuation after its own dot. Returns null otherwise.
List<String>? _expandAbbreviation(String token, String lang, String? next) {
  final table = lang == 'tr' ? _abbreviationsTr : _abbreviationsEn;
  final lower = lowerFor(token, lang);
  for (final entry in table.entries) {
    final key = entry.key;
    if (!lower.startsWith(key)) continue;
    final rest = token.substring(key.length);
    if (!RegExp(r'^[,;:!?…]*$').hasMatch(rest)) continue;
    // "No." is only "number" before a figure ("No. 5").
    if (key == 'no.' && (next == null || !RegExp(r'^\d').hasMatch(next))) {
      return null;
    }
    // English "St." before a lowercase word is a street, not a saint:
    // leave it to the model.
    if (lang != 'tr' &&
        key == 'st.' &&
        next != null &&
        next.isNotEmpty &&
        next[0] == next[0].toLowerCase()) {
      return null;
    }
    final words = [...entry.value];
    // Sentence-start capitalisation follows the source ("Vb." is rare, but
    // "Örn." opens sentences).
    if (token.isNotEmpty && token[0] != lowerFor(token[0], lang)) {
      final f = words.first;
      words[0] = upperFor(f[0], lang) + f.substring(1);
    }
    // An abbreviation that ends the utterance also ends the sentence.
    final last = words.removeLast();
    words.add(last + (next == null && rest.isEmpty ? '.' : rest));
    return words;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Roman numerals
// ---------------------------------------------------------------------------

const _chapterWords = {
  'chapter',
  'part',
  'book',
  'volume',
  'act',
  'scene',
  'section',
  'canto',
  'bölüm',
  'kısım',
  'kitap',
  'cilt',
  'perde',
  'sahne',
  'fasıl',
  'cüz',
};

final _romanRe = RegExp(
  r'^M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$',
);

int? romanToInt(String s) {
  if (s.isEmpty || !_romanRe.hasMatch(s)) return null;
  const values = {
    'I': 1,
    'V': 5,
    'X': 10,
    'L': 50,
    'C': 100,
    'D': 500,
    'M': 1000,
  };
  var total = 0;
  for (var i = 0; i < s.length; i++) {
    final v = values[s[i]]!;
    final nextV = i + 1 < s.length ? values[s[i + 1]]! : 0;
    total += v < nextV ? -v : v;
  }
  return total == 0 ? null : total;
}

String? _romanInHeading(
  String core, {
  required String punct,
  required String lang,
  required SpeechTextKind kind,
  required bool isFirst,
  required String? previous,
  required int wordCount,
}) {
  final n = romanToInt(core);
  if (n == null) return null;
  final prevWord = previous == null
      ? null
      : lowerFor(
          previous.replaceAll(RegExp(r"[^\p{L}]", unicode: true), ''),
          lang,
        );
  final afterChapterWord = prevWord != null && _chapterWords.contains(prevWord);
  final inHeading = kind == SpeechTextKind.heading;
  // Where a Roman numeral is surely a number: after "Chapter"/"Bölüm"
  // anywhere, and in a heading when it stands alone or opens it as a
  // label ("IV.", "XII -"). A single "I" opening an English heading ("I Was
  // There") stays a word.
  final isLabel = isFirst && (punct.isNotEmpty || wordCount == 1);
  final ok =
      afterChapterWord ||
      (inHeading &&
          (wordCount == 1 ||
              (isLabel && !(core == 'I' && lang == 'en' && punct.isEmpty))));
  if (!ok) return null;
  // Turkish "IV. Bölüm" is an ordinal: "Dördüncü Bölüm".
  if (lang == 'tr' && punct.startsWith('.') && isFirst && wordCount > 1) {
    final ordinal = turkishOrdinal(n);
    if (ordinal != null) {
      return upperFor(ordinal[0], lang) +
          ordinal.substring(1) +
          punct.substring(1);
    }
  }
  return '$n$punct';
}

/// Turkish ordinal words for 1–99 ("dördüncü", "yirmi birinci").
String? turkishOrdinal(int n) {
  if (n < 1 || n > 99) return null;
  const onesOrd = [
    '',
    'birinci',
    'ikinci',
    'üçüncü',
    'dördüncü',
    'beşinci',
    'altıncı',
    'yedinci',
    'sekizinci',
    'dokuzuncu',
  ];
  const tens = [
    '',
    'on',
    'yirmi',
    'otuz',
    'kırk',
    'elli',
    'altmış',
    'yetmiş',
    'seksen',
    'doksan',
  ];
  const tensOrd = [
    '',
    'onuncu',
    'yirminci',
    'otuzuncu',
    'kırkıncı',
    'ellinci',
    'altmışıncı',
    'yetmişinci',
    'sekseninci',
    'doksanıncı',
  ];
  final t = n ~/ 10;
  final o = n % 10;
  if (o == 0) return tensOrd[t];
  if (t == 0) return onesOrd[o];
  return '${tens[t]} ${onesOrd[o]}';
}
