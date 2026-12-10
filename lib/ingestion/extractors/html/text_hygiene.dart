/// Character- and markup-level repair applied while (X)HTML is read, before
/// any text reaches a [RawBlock]. Everything here is a single linear pass.
library;

/// Elements that never have content; a `<br/>` must stay a single element.
const Set<String> _voidElements = {
  'area', 'base', 'basefont', 'bgsound', 'br', 'col', 'command', 'embed', //
  'frame', 'hr', 'img', 'image', 'input', 'keygen', 'link', 'meta', 'param',
  'source', 'track', 'wbr',
};

final RegExp _selfClosing = RegExp(
  r'''<([A-Za-z][A-Za-z0-9:_\-]*)((?:\s+[^\s/>"'=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s"'>]+))?)*)\s*/>''',
);
final RegExp _cdata = RegExp(r'<!\[CDATA\[([\s\S]*?)\]\]>');

/// Makes XHTML safe for the lenient HTML5 parser.
///
/// Ebook content is XHTML, but real files are frequently not well-formed
/// XML (raw `&`, undeclared `&nbsp;`, unclosed tags), so a strict XML
/// parser fails on a large share of them. The HTML5 parser never fails —
/// but it ignores the XML self-closing syntax, so `<div class="x"/>` or
/// `<a id="p12"/>` would swallow everything after them and an empty
/// `<title/>` would swallow the whole document. Rewriting those as
/// explicit open/close pairs (void elements excepted) gives one parser
/// that reads both strict XHTML and tag soup the way a browser would.
///
/// CDATA sections, which HTML5 treats as bogus comments, become escaped
/// text.
String prepareMarkup(String source) {
  var s = source;
  if (s.contains('<![CDATA[')) {
    s = s.replaceAllMapped(
      _cdata,
      (m) => m.group(1)!.replaceAll('&', '&amp;').replaceAll('<', '&lt;'),
    );
  }
  if (s.contains('/>')) {
    s = s.replaceAllMapped(_selfClosing, (m) {
      final tag = m.group(1)!;
      if (_voidElements.contains(tag.toLowerCase())) return m.group(0)!;
      return '<$tag${m.group(2)}></$tag>';
    });
  }
  return s;
}

/// Entities that survive a parse because the source escaped them twice
/// (`&amp;nbsp;` → the literal text `&nbsp;`), a common conversion bug.
/// Kept to the ones that occur in practice: decoding *every* entity name
/// in prose risks mangling a book that discusses HTML.
const Map<String, String> _namedEntities = {
  'nbsp': ' ',
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'mdash': '—',
  'ndash': '–',
  'hellip': '…',
  'lsquo': '‘',
  'rsquo': '’',
  'ldquo': '“',
  'rdquo': '”',
  'laquo': '«',
  'raquo': '»',
  'shy': '',
  'thinsp': ' ',
  'ensp': ' ',
  'emsp': ' ',
  'zwnj': '‌',
  'zwj': '‍',
  'copy': '©',
  'eacute': 'é',
};

final RegExp _entity = RegExp(
  r'&(#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,15});',
);

/// Decodes the double-escaped entities named in [_namedEntities] plus any
/// numeric reference. Unknown names are left as written.
String decodeLeftoverEntities(String s) {
  if (!s.contains('&')) return s;
  return s.replaceAllMapped(_entity, (m) {
    final body = m.group(1)!;
    if (body.startsWith('#')) {
      final hex = body.length > 1 && (body[1] == 'x' || body[1] == 'X');
      final code = int.tryParse(
        hex ? body.substring(2) : body.substring(1),
        radix: hex ? 16 : 10,
      );
      if (code == null || code <= 0 || code > 0x10FFFF) return m.group(0)!;
      if (code >= 0xD800 && code <= 0xDFFF) return m.group(0)!;
      return String.fromCharCode(code);
    }
    return _namedEntities[body] ?? m.group(0)!;
  });
}

/// Characters that need per-character attention. Anything else takes the
/// fast path (no allocation).
final RegExp _special = RegExp(
  '[ ­ ᠎ -‍    ⁠'
  '　﻿ﬀ-ﬆ]',
);

const Map<int, String> _ligatures = {
  0xFB00: 'ff',
  0xFB01: 'fi',
  0xFB02: 'fl',
  0xFB03: 'ffi',
  0xFB04: 'ffl',
  0xFB05: 'st',
  0xFB06: 'st',
};

final RegExp _letter = RegExp(r'[\p{L}\p{M}]', unicode: true);

/// Text-node hygiene:
///
///  * soft hyphens (U+00AD) removed — they mark *possible* breaks only
///  * NBSP and the other fixed-width spaces become plain spaces
///  * zero-width space / BOM / word joiner / Mongolian vowel separator
///    removed
///  * ZWJ / ZWNJ kept when they sit between letters (Persian, Indic and
///    emoji sequences depend on them), removed otherwise
///  * presentation-form ligatures (ﬁ ﬂ ﬀ ﬃ ﬄ) expanded, so "ﬁnd" is a
///    searchable, speakable "find"
///  * double-escaped entities decoded
///
/// Smart quotes and dashes are left exactly as the book has them.
String cleanTextNode(String raw) {
  var s = decodeLeftoverEntities(raw);
  if (!_special.hasMatch(s)) return s;
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x00AD:
      case 0x200B:
      case 0x2060:
      case 0xFEFF:
      case 0x180E:
        continue;
      case 0x200C:
      case 0x200D:
        final before = i > 0 && _letter.hasMatch(s[i - 1]);
        final after = i + 1 < s.length && _letter.hasMatch(s[i + 1]);
        // Emoji ZWJ sequences join surrogate pairs, not letters.
        final emojiJoin =
            c == 0x200D &&
            i > 0 &&
            i + 1 < s.length &&
            _isSurrogate(s.codeUnitAt(i - 1)) &&
            _isSurrogate(s.codeUnitAt(i + 1));
        if ((before && after) || emojiJoin) out.writeCharCode(c);
        continue;
    }
    final ligature = _ligatures[c];
    if (ligature != null) {
      out.write(ligature);
    } else if (c == 0x00A0 ||
        c == 0x1680 ||
        (c >= 0x2000 && c <= 0x200A) ||
        c == 0x2028 ||
        c == 0x2029 ||
        c == 0x202F ||
        c == 0x205F ||
        c == 0x3000) {
      out.write(' ');
    } else {
      out.writeCharCode(c);
    }
  }
  s = out.toString();
  return s;
}

bool _isSurrogate(int c) => c >= 0xD800 && c <= 0xDFFF;
