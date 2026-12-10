import 'dart:convert';
import 'dart:typed_data';

import 'cjk_codecs.dart';
import 'code_pages.dart';

export 'cjk_codecs.dart'
    show
        CjkEncoding,
        cjkBytesNeeded,
        cjkEncodingForLabel,
        cjkEncodingForRtfCharset,
        decodeCjk,
        detectCjkEncoding;

/// Byte → text decoding shared by every text-bearing extractor (TXT, MD,
/// FB2, RTF, MOBI, the XML of DOCX/ODT).
///
/// Real-world ebook files are a museum of encodings: UTF-8 with and without
/// a BOM, UTF-16 from Windows Notepad, Windows code pages from Word-era
/// tools (1252 Western, 1250 Central European, 1251 Cyrillic, 1254
/// Turkish), KOI8-R and CP866 from old Russian archives, Mac OS Roman from
/// classic Mac exports, and the multi-byte East Asian code pages
/// (Shift_JIS, EUC-JP, GBK/GB18030, Big5, EUC-KR — `cjk_codecs.dart`).
/// Declared encodings (an XML prolog, RTF's
/// `\ansicpg`, a MOBI header) are honoured first; undeclared bytes go
/// through [decodeTextBytes]'s detector.

/// Decodes text bytes whose encoding is not declared.
///
/// Order of evidence:
///  1. a byte-order mark (UTF-8, UTF-16 LE/BE);
///  2. BOM-less UTF-16, recognised by the zero bytes ASCII leaves in every
///     other position;
///  3. UTF-8 — strictly valid, or valid apart from a few stray bytes in an
///     otherwise multi-byte-rich file (a single cp1252 "é" pasted into a
///     UTF-8 file must not turn every other accent into mojibake);
///  4. a multi-byte CJK code page, when the bytes pair up cleanly and the
///     decoding reads like Japanese, Chinese or Korean (see
///     [detectCjkEncoding]);
///  5. the single-byte code page whose decoding reads most like natural
///     text (see [detectLegacyCodePage]).
String decodeTextBytes(Uint8List bytes) {
  var data = bytes;
  if (data.length >= 3 &&
      data[0] == 0xEF &&
      data[1] == 0xBB &&
      data[2] == 0xBF) {
    data = Uint8List.sublistView(data, 3);
  } else if (data.length >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
    return decodeUtf16(Uint8List.sublistView(data, 2), Endian.little);
  } else if (data.length >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
    return decodeUtf16(Uint8List.sublistView(data, 2), Endian.big);
  } else {
    final utf16 = _sniffUtf16(data);
    if (utf16 != null) return decodeUtf16(data, utf16);
  }

  final (:valid, :invalid) = _utf8Stats(data);
  if (invalid == 0) return utf8.decode(data, allowMalformed: true);
  if (valid >= 8 && valid >= invalid * 10) {
    return utf8.decode(data, allowMalformed: true);
  }
  final cjk = detectCjkEncoding(data);
  if (cjk != null) return decodeCjk(data, cjk);
  return decodeSingleByte(data, detectLegacyCodePage(data));
}

/// Decodes [bytes] in the named [charset] (any spelling seen in XML
/// prologs, HTML meta tags or MIME headers), single-byte or CJK. Returns
/// null for a charset we cannot decode, so the caller can fall back to
/// detection.
String? decodeWithCharset(Uint8List bytes, String charset) {
  final cjk = cjkEncodingForLabel(charset);
  if (cjk != null) return decodeCjk(bytes, cjk);
  final name = normalizeCharsetName(charset);
  if (name == null) return null;
  switch (name) {
    case 'utf8':
      var data = bytes;
      if (data.length >= 3 &&
          data[0] == 0xEF &&
          data[1] == 0xBB &&
          data[2] == 0xBF) {
        data = Uint8List.sublistView(data, 3);
      }
      return utf8.decode(data, allowMalformed: true);
    case 'utf16le':
    case 'utf16be':
    case 'utf16':
      var endian = name == 'utf16be' ? Endian.big : Endian.little;
      var data = bytes;
      if (data.length >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
        endian = Endian.little;
        data = Uint8List.sublistView(data, 2);
      } else if (data.length >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
        endian = Endian.big;
        data = Uint8List.sublistView(data, 2);
      } else if (name == 'utf16') {
        endian = _sniffUtf16(data) ?? Endian.little;
      }
      return decodeUtf16(data, endian);
    case 'latin1':
      return String.fromCharCodes(bytes);
    case 'ascii':
      return decodeSingleByte(bytes, 'cp1252');
    default:
      return decodeSingleByte(bytes, name);
  }
}

/// Canonical key for a charset label: `utf8`, `utf16`/`utf16le`/`utf16be`,
/// `latin1`, `ascii`, or a key of [kCodePageHighHalves]. Null when the
/// charset is unknown or multi-byte (for those see [cjkEncodingForLabel]).
String? normalizeCharsetName(String label) {
  var s = label.trim().toLowerCase().replaceAll(RegExp(r'[\s_\-.:]'), '');
  if (s.isEmpty) return null;
  const aliases = {
    'utf8': 'utf8',
    'unicode11utf8': 'utf8',
    'unicode20utf8': 'utf8',
    'xunicode20utf8': 'utf8',
    'utf16': 'utf16',
    'unicode': 'utf16',
    'ucs2': 'utf16le',
    'utf16le': 'utf16le',
    'utf16be': 'utf16be',
    'usascii': 'ascii',
    'ascii': 'ascii',
    'iso646us': 'ascii',
    'iso88591': 'cp1252', // browsers treat Latin-1 labels as cp1252 too
    'latin1': 'cp1252',
    'l1': 'cp1252',
    'iso885915': 'iso885915',
    'latin9': 'iso885915',
    'iso88592': 'iso88592',
    'latin2': 'iso88592',
    'iso88595': 'iso88595',
    'iso88597': 'iso88597',
    'greek': 'iso88597',
    'iso88599': 'iso88599',
    'latin5': 'iso88599',
    'iso885913': 'iso885913',
    'koi8r': 'koi8r',
    'koi8': 'koi8r',
    'koi8u': 'koi8u',
    'cp866': 'cp866',
    'ibm866': 'cp866',
    '866': 'cp866',
    'cp437': 'cp437',
    'ibm437': 'cp437',
    '437': 'cp437',
    'cp850': 'cp850',
    'ibm850': 'cp850',
    '850': 'cp850',
    'macintosh': 'macroman',
    'macroman': 'macroman',
    'mac': 'macroman',
    'xmacroman': 'macroman',
    'maccyrillic': 'maccyrillic',
    'xmaccyrillic': 'maccyrillic',
    'maccentraleurope': 'maclatin2',
    'xmacce': 'maclatin2',
    'maclatin2': 'maclatin2',
    'tis620': 'cp874',
    'windows874': 'cp874',
    'cp874': 'cp874',
  };
  final alias = aliases[s];
  if (alias != null) return alias;
  // windows-125x / cp125x / x-cp125x / ms-ansi variants.
  s = s.replaceFirst(RegExp(r'^(x)?(windows|cp|ms|win)'), 'cp');
  if (RegExp(r'^125\d$').hasMatch(s)) s = 'cp$s';
  if (kCodePageHighHalves.containsKey(s)) return s;
  return null;
}

/// The code page for a Windows code-page number, as RTF (`\ansicpg1251`)
/// and MOBI headers (`1252`, `65001`) state it. CJK code pages (932, 936,
/// 949, 950…) come back as a [CjkEncoding.key], which [decodeWithCharset]
/// understands.
String? charsetForCodePageNumber(int codePage) =>
    cjkEncodingForCodePage(codePage)?.key ?? _singleByteCodePage(codePage);

String? _singleByteCodePage(int codePage) => switch (codePage) {
  65001 => 'utf8',
  1200 => 'utf16le',
  1201 => 'utf16be',
  10000 => 'macroman',
  10007 => 'maccyrillic',
  10029 => 'maclatin2',
  20866 => 'koi8r',
  21866 => 'koi8u',
  28591 => 'cp1252',
  28592 => 'iso88592',
  28595 => 'iso88595',
  28597 => 'iso88597',
  28599 => 'iso88599',
  28605 => 'iso885915',
  437 => 'cp437',
  850 => 'cp850',
  866 => 'cp866',
  874 => 'cp874',
  _ when codePage >= 1250 && codePage <= 1258 => 'cp$codePage',
  _ => null,
};

/// Decodes [bytes] in a single-byte [codePage] (a [kCodePageHighHalves]
/// key; unknown keys decode as cp1252). Linear, allocation-light.
String decodeSingleByte(List<int> bytes, String codePage) {
  final high = kCodePageHighHalves[codePage] ?? kCodePageHighHalves['cp1252']!;
  final units = Uint16List(bytes.length);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    units[i] = b < 0x80 ? b : high[b - 0x80];
  }
  return String.fromCharCodes(units);
}

/// Decodes UTF-16 code units in [endian] order. Dart strings are UTF-16,
/// so surrogate pairs carry straight through.
String decodeUtf16(Uint8List data, Endian endian) {
  final units = Uint16List(data.length ~/ 2);
  final view = ByteData.sublistView(data);
  for (var i = 0; i < units.length; i++) {
    units[i] = view.getUint16(i * 2, endian);
  }
  return String.fromCharCodes(units);
}

/// Decodes an XML document's bytes: BOM, then the prolog's declared
/// `encoding="…"` (FB2 is very often `windows-1251`), then detection.
String decodeXmlBytes(Uint8List bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
    return decodeTextBytes(bytes);
  }
  final utf16 = _sniffUtf16(bytes);
  if (utf16 != null) return decodeUtf16(bytes, utf16);
  final head = String.fromCharCodes(
    bytes.length > 300 ? Uint8List.sublistView(bytes, 0, 300) : bytes,
  );
  final declared = RegExp(
    r'''<\?xml[^>]*encoding\s*=\s*["']([^"']+)["']''',
  ).firstMatch(head)?.group(1);
  if (declared != null) {
    final name = normalizeCharsetName(declared);
    // A declared UTF-8 is still verified: mislabeled cp1251 files exist.
    if ((name != null && name != 'utf8') ||
        cjkEncodingForLabel(declared) != null) {
      final decoded = decodeWithCharset(bytes, declared);
      if (decoded != null) return decoded;
    }
  }
  return decodeTextBytes(bytes);
}

/// Decodes a standalone HTML page's bytes: BOM, then a `<meta charset>` /
/// `<meta http-equiv="Content-Type" content="…; charset=…">` or XML
/// prolog declaration within the first 1024 bytes, then detection.
///
/// Declarations are trusted when they name a CJK code page or a
/// non-Western single-byte one. "UTF-8" is verified (pages re-saved by an
/// editor keep their old meta tag), and the Latin-1/Windows-1252 family —
/// the default many tools write regardless of the content — goes through
/// detection, which still picks Windows-1252 for Western text but
/// recognises Turkish or Central European bytes mislabeled as Latin-1.
/// Valid multi-byte UTF-8 always wins over a legacy declaration.
String decodeHtmlBytes(Uint8List bytes) {
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
          (bytes[0] == 0xFE && bytes[1] == 0xFF) ||
          (bytes.length >= 3 &&
              bytes[0] == 0xEF &&
              bytes[1] == 0xBB &&
              bytes[2] == 0xBF))) {
    return decodeTextBytes(bytes);
  }
  final head = String.fromCharCodes(
    bytes.length > 1024 ? Uint8List.sublistView(bytes, 0, 1024) : bytes,
  );
  final declared =
      _metaCharset.firstMatch(head)?.group(1) ??
      _xmlEncoding.firstMatch(head)?.group(1);
  if (declared != null) {
    final cjk = cjkEncodingForLabel(declared);
    final name = normalizeCharsetName(declared);
    final trusted =
        cjk != null ||
        (name != null &&
            name != 'utf8' &&
            name != 'cp1252' &&
            name != 'ascii' &&
            name != 'latin1' &&
            !name.startsWith('utf16'));
    if (trusted) {
      final (:valid, :invalid) = _utf8Stats(bytes);
      if (valid > 0 && invalid == 0) {
        return utf8.decode(bytes, allowMalformed: true);
      }
      final decoded = decodeWithCharset(bytes, declared);
      if (decoded != null) return decoded;
    }
  }
  return decodeTextBytes(bytes);
}

final RegExp _metaCharset = RegExp(
  r'''<meta\b[^>]*?charset\s*=\s*["']?\s*([A-Za-z0-9_.:\-]+)''',
  caseSensitive: false,
);

final RegExp _xmlEncoding = RegExp(
  r'''<\?xml[^>]*encoding\s*=\s*["']([^"']+)["']''',
);

/// Counts well-formed UTF-8 multi-byte sequences and invalid bytes.
({int valid, int invalid}) _utf8Stats(Uint8List data) {
  var valid = 0;
  var invalid = 0;
  var i = 0;
  final n = data.length;
  while (i < n) {
    final b = data[i];
    if (b < 0x80) {
      i++;
      continue;
    }
    int need;
    int min;
    if (b >= 0xC2 && b <= 0xDF) {
      need = 1;
      min = 0x80;
    } else if (b >= 0xE0 && b <= 0xEF) {
      need = 2;
      min = 0x800;
    } else if (b >= 0xF0 && b <= 0xF4) {
      need = 3;
      min = 0x10000;
    } else {
      invalid++;
      i++;
      continue;
    }
    if (i + need >= n) {
      // Cut off by the end of the file: neither evidence for nor against.
      break;
    }
    var cp = b & (0x3F >> need);
    var ok = true;
    for (var k = 1; k <= need; k++) {
      final c = data[i + k];
      if (c & 0xC0 != 0x80) {
        ok = false;
        break;
      }
      cp = (cp << 6) | (c & 0x3F);
    }
    if (ok && cp >= min && cp <= 0x10FFFF && (cp < 0xD800 || cp > 0xDFFF)) {
      valid++;
      i += need + 1;
    } else {
      invalid++;
      i++;
    }
  }
  return (valid: valid, invalid: invalid);
}

/// BOM-less UTF-16: ASCII-heavy text leaves a zero byte in every other
/// position. Returns the byte order, or null when the bytes don't look
/// like UTF-16.
Endian? _sniffUtf16(Uint8List data) {
  final n = data.length < 4096 ? data.length & ~1 : 4096;
  if (n < 8) return null;
  var evenZero = 0;
  var oddZero = 0;
  for (var i = 0; i < n; i += 2) {
    if (data[i] == 0) evenZero++;
    if (data[i + 1] == 0) oddZero++;
  }
  final pairs = n ~/ 2;
  if (oddZero > pairs * 0.4 && evenZero < pairs * 0.05) return Endian.little;
  if (evenZero > pairs * 0.4 && oddZero < pairs * 0.05) return Endian.big;
  return null;
}

/// Code pages the detector weighs, in tie-break order (Western first, as
/// the most common legacy encoding by far).
const List<String> _detectCandidates = [
  'cp1252',
  'cp1254',
  'cp1250',
  'iso88592',
  'macroman',
  'cp1251',
  'koi8r',
  'cp866',
  'cp1253',
];

const Set<String> _latinCandidates = {
  'cp1252',
  'cp1254',
  'cp1250',
  'iso88592',
  'macroman',
};

/// Accented lowercase letters that are frequent somewhere in Europe. A
/// decoding that produces them scores higher than one producing rarities.
const String _commonAccented =
    'éèàçüöäñáíóúãõâêôßışğąęłśżźćńčřšžěůýőűœîûëïòìùåøæðþ';

/// Typographic punctuation: normal anywhere, including between letters
/// ("don’t", "l·l"), and a mild sign of a correct decoding.
const Set<int> _typographic = {
  0x2018, 0x2019, 0x201A, 0x201C, 0x201D, 0x201E, 0x2013, 0x2014, //
  0x2026, 0x00AB, 0x00BB, 0x00B7, 0x00AD, 0x2022, 0x2039, 0x203A, //
};

final RegExp _letterRe = RegExp(r'\p{L}', unicode: true);
final RegExp _lowerRe = RegExp(r'\p{Ll}', unicode: true);

// Byte classes used by the detector.
const int _other = 0;
const int _lower = 1;
const int _upper = 2;
const int _control = 3;
const int _punct = 4;

/// Per code page, for each high byte: its class, the score of the decoded
/// letter, and whether the letter is non-Latin (Cyrillic/Greek).
final Map<String, (Uint8List, Int8List, Uint8List)> _classCache = {};

(Uint8List, Int8List, Uint8List) _classes(String cp) =>
    _classCache.putIfAbsent(cp, () {
      final table = kCodePageHighHalves[cp]!;
      final cls = Uint8List(128);
      final weight = Int8List(128);
      final nonLatin = Uint8List(128);
      for (var i = 0; i < 128; i++) {
        final c = table[i];
        if (c >= 0x80 && c <= 0x9F) {
          cls[i] = _control;
          continue;
        }
        if (_typographic.contains(c)) {
          cls[i] = _punct;
          continue;
        }
        final s = String.fromCharCode(c);
        if (!_letterRe.hasMatch(s)) continue;
        nonLatin[i] = c >= 0x0370 ? 1 : 0;
        if (_lowerRe.hasMatch(s)) {
          cls[i] = _lower;
          if (_commonAccented.contains(s)) {
            weight[i] = 5;
          } else if ((c >= 0x0430 && c <= 0x045F) ||
              (c >= 0x03AC && c <= 0x03CE)) {
            weight[i] = 3; // Cyrillic / Greek lowercase
          } else {
            weight[i] = 1;
          }
        } else {
          cls[i] = _upper;
        }
      }
      return (cls, weight, nonLatin);
    });

bool _asciiLetterByte(int b) =>
    (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A);

int _asciiClass(int b) {
  if (b >= 0x61 && b <= 0x7A) return _lower;
  if (b >= 0x41 && b <= 0x5A) return _upper;
  if (b == 0x27) return _punct;
  return _other;
}

/// Picks the single-byte code page whose decoding of [data] reads most
/// like natural language. Each high byte is scored in context:
///
///  * frequent accented lowercase letters (é, ł, ş…) and Cyrillic/Greek
///    lowercase score up, rare letters a little — but only inside words:
///    a lone letter between spaces says little;
///  * typographic quotes, dashes and ellipses score up a little;
///  * a case flip inside a word ("cafŽ" — Mac Roman read as 1252; KOI8-R
///    read as 1251; "ìHi") scores down;
///  * a symbol or C1 control between two letters ("pa³ac" — Polish 1250
///    read as 1252) scores well down;
///  * a Cyrillic/Greek letter glued to a Latin one ("Iώύk") scores down;
///  * for Latin code pages, a word made mostly of accented letters (what
///    Cyrillic or Greek bytes look like through a Latin table) scores down.
///
/// Windows-1254 (Turkish) differs from 1252 only in letters that are
/// letters in both, so between those two [_looksTurkish] decides.
String detectLegacyCodePage(Uint8List data) {
  final limit = data.length < 1 << 18 ? data.length : 1 << 18;
  var best = 'cp1252';
  var bestScore = -1 << 30;
  for (final cp in _detectCandidates) {
    final (cls, weight, nonLatin) = _classes(cp);
    final latin = _latinCandidates.contains(cp);
    var score = 0;

    int classOf(int b) => b < 0x80 ? _asciiClass(b) : cls[b - 0x80];

    // Current word: length and number of high-byte letters in it.
    var wordLength = 0;
    var wordHigh = 0;
    var highWords = 0;
    var mixedWords = 0;
    void endWord() {
      if (wordHigh > 0) {
        highWords++;
        if (wordHigh < wordLength) mixedWords++;
      }
      // Latin text rarely has most of a word accented; Cyrillic or Greek
      // bytes read through a Latin table always do ("Âîéíà").
      if (latin && wordLength >= 2 && wordHigh * 10 > wordLength * 6) {
        score -= 4 * wordHigh;
      }
      wordLength = 0;
      wordHigh = 0;
    }

    for (var i = 0; i < limit; i++) {
      final b = data[i];
      if (b < 0x80) {
        if (_asciiLetterByte(b)) {
          wordLength++;
        } else if (wordLength > 0) {
          endWord();
        }
        continue;
      }
      final k = b - 0x80;
      final c = cls[k];
      final prevByte = i > 0 ? data[i - 1] : 0x20;
      final nextByte = i + 1 < limit ? data[i + 1] : 0x20;
      final prev = classOf(prevByte);
      final next = classOf(nextByte);
      final prevLetter = prev == _lower || prev == _upper;
      final nextLetter = next == _lower || next == _upper;
      switch (c) {
        case _control:
          score -= 10;
        case _punct:
          score += 2;
        case _lower:
          if (next == _upper && nextByte < 0x80) {
            score -= 5;
          } else if (prevLetter || nextLetter) {
            score += weight[k];
          }
        case _upper:
          score += prev == _lower ? -5 : 1;
        default:
          if (prevLetter && nextLetter) score -= 10;
      }
      if (c == _lower || c == _upper) {
        wordLength++;
        wordHigh++;
        // A Cyrillic/Greek letter glued to a Latin one.
        if (nonLatin[k] == 1 &&
            ((prevByte < 0x80 && prevLetter) ||
                (nextByte < 0x80 && nextLetter))) {
          score -= 5;
        }
      } else if (wordLength > 0) {
        endWord();
      }
    }
    endWord();
    // Cyrillic and Greek words are written wholly in their own script; if
    // many decoded words mix it with Latin letters, this is the wrong
    // table (Turkish or Icelandic bytes read as Greek, say).
    if (!latin && mixedWords * 4 >= highWords && highWords > 0) continue;
    if (score > bestScore) {
      bestScore = score;
      best = cp;
    }
  }
  if (best == 'cp1252' || best == 'cp1254') {
    return _looksTurkish(data) ? 'cp1254' : 'cp1252';
  }
  return best;
}

/// Bytes that are Turkish letters in 1254 but rare Icelandic/Latin-1
/// letters (ð Ý Þ ý þ Ð) in 1252.
const Set<int> _turkishBytes = {0xD0, 0xDD, 0xDE, 0xF0, 0xFD, 0xFE};

/// Acute vowels (á é í ó ú, upper and lower) — common in the languages
/// that do use ð/þ/ý (Icelandic, Faroese), essentially absent in Turkish.
const Set<int> _acuteVowelBytes = {
  0xC1, 0xC9, 0xCD, 0xD3, 0xDA, //
  0xE1, 0xE9, 0xED, 0xF3, 0xFA, //
};

bool _isLetterByte(int b) =>
    (b >= 0x41 && b <= 0x5A) ||
    (b >= 0x61 && b <= 0x7A) ||
    (b >= 0xC0 && b != 0xD7 && b != 0xF7);

/// Heuristic: the Turkish-only bytes appear inside words (next to other
/// letters) at least as often as Icelandic-style acute vowels do.
bool _looksTurkish(Uint8List data) {
  var turkish = 0;
  var acute = 0;
  for (var i = 0; i < data.length; i++) {
    final b = data[i];
    if (_acuteVowelBytes.contains(b)) {
      acute++;
    } else if (_turkishBytes.contains(b)) {
      final before = i > 0 && _isLetterByte(data[i - 1]);
      final after = i + 1 < data.length && _isLetterByte(data[i + 1]);
      if (before || after) turkish++;
    }
  }
  return turkish > 0 && turkish >= acute;
}
