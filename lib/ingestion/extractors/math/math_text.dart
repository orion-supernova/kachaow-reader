/// Shared pieces for reading mathematics (Word's OMML, MathML) as linear
/// text a reader can follow and a TTS voice can speak: "x² + y² = r²",
/// "(a + b)/(c − d)", "√(x + 1)", "∑_(i=1)^n i".
///
/// Conventions:
///  * binary operators and relations get a space on each side at the top
///    level ("a + b = c"); inside scripts and limits everything is compact
///    ("x^(n+1)", "∑_(i=1)^n", "lim_(x→0)");
///  * a sub/superscript uses Unicode script characters when *every*
///    character has one ("x²", "aᵢⱼ"), else `^`/`_` with parentheses
///    around anything longer than one character;
///  * fractions are linear ("a/b"), with multi-term parts parenthesised.
library;

/// Binary operators and relations, spaced at the top level.
const Set<String> mathBinaryOps = {
  '=', '≠', '<', '>', '≤', '≥', '≦', '≧', '≈', '≡', '≅', '∼', '≃', '∝', //
  '≪', '≫', '+', '−', '±', '∓', '×', '÷', '·', '⋅', '∙', '∗', '→', '←',
  '↔', '⇒', '⇐', '⇔', '⟹', '⟸', '⟺', '↦', '∈', '∉', '∋', '⊂', '⊃', '⊆',
  '⊇', '⊊', '⊋', '∪', '∩', '∧', '∨', '⊕', '⊗', '∖', '≔', '≝', '≜', '⊥',
  '∣', '≺', '≻', '⪯', '⪰', '≲', '≳', ':', '⊢', '⊨', '∘',
};

/// Operators that may be prefixes ("−x", "±1").
const Set<String> _unaryOps = {'−', '+', '±', '∓', '¬'};

const Map<String, String> _brackets = {
  '(': ')', '[': ']', '{': '}', '⟨': '⟩', '⌊': '⌋', '⌈': '⌉', '⟦': '⟧', //
  '〈': '〉', '⦃': '⦄',
};
final Set<String> _closers = _brackets.values.toSet();

bool _isSpace(String c) => c.trim().isEmpty;

enum _Last { none, operand, op, prefix }

/// Builds one linear expression from text and pre-rendered operands,
/// spacing operators as it goes.
class MathLine {
  MathLine({this.compact = false});

  /// Inside a script or limit: no spaces around operators.
  final bool compact;

  final StringBuffer _out = StringBuffer();
  _Last _last = _Last.none;

  /// 0 none, 1 soft (dropped when compact), 2 hard (kept when compact).
  int _space = 0;
  bool _lastWord = false;

  bool get isEmpty => _out.isEmpty;

  /// Whether the expression so far ends with an opening bracket.
  bool get endsWithOpen => _last == _Last.prefix && _endsWithBracket();

  bool _endsWithBracket() {
    final s = _out.toString();
    if (s.isEmpty) return false;
    return _brackets.containsKey(String.fromCharCode(s.runes.last));
  }

  void _put(String s) {
    if (_out.isNotEmpty && (_space == 2 || (_space == 1 && !compact))) {
      _out.write(' ');
    }
    _space = 0;
    _out.write(s);
  }

  /// A rendered piece (a fraction, a script, a name). [word] marks a
  /// multi-letter name ("sin", "lim"): an operand right after it is set
  /// off by a space. [spaceAfter] separates what follows (a big operator
  /// from its body).
  void operand(String s, {bool word = false, bool spaceAfter = false}) {
    if (s.isEmpty) return;
    if (s.contains('\n')) s = s.replaceAll('\n', '; ');
    if (_lastWord && _space == 0 && _last == _Last.operand) {
      final first = String.fromCharCode(s.runes.first);
      if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(first)) _space = 2;
    }
    _put(s);
    _last = _Last.operand;
    _lastWord = word;
    if (spaceAfter) _space = 2;
  }

  /// A multi-letter operator word ("mod", "lim" as an `<mo>`): spaced on
  /// both sides.
  void word(String s) {
    if (s.isEmpty) return;
    if (_last != _Last.none && _last != _Last.prefix) _space = 2;
    _put(s);
    _last = _Last.operand;
    _lastWord = true;
  }

  void op(String o) {
    _lastWord = false;
    if (_unaryOps.contains(o) &&
        (_last == _Last.none || _last == _Last.op || _last == _Last.prefix)) {
      _put(o);
      _last = _Last.prefix;
      return;
    }
    if (compact) {
      _space = 0;
      _out.write(o);
    } else {
      _space = 0;
      if (_out.isNotEmpty) _out.write(' ');
      _out.write(o);
      _space = 1;
    }
    _last = _Last.op;
  }

  void separator(String c) {
    _lastWord = false;
    _space = 0;
    _out.write(c);
    _space = 1;
    _last = _Last.op;
  }

  void open(String c) {
    _lastWord = false;
    _put(c);
    _last = _Last.prefix;
  }

  void close(String c) {
    _lastWord = false;
    _space = 0;
    _out.write(c);
    _last = _Last.operand;
  }

  /// Whitespace in the source: a soft space unless [hard].
  void space({bool hard = false}) {
    if (_last == _Last.none || _last == _Last.prefix) return;
    final want = hard ? 2 : 1;
    if (_space < want) _space = want;
  }

  /// Source text, split into operators, brackets and operand runs.
  /// [literal] text (Word's "normal text", `<mtext>`) keeps its words and
  /// spaces as written. [dropAmpersand] strips alignment marks (`&`).
  void text(String raw, {bool literal = false, bool dropAmpersand = false}) {
    if (raw.isEmpty) return;
    final s = normalizeMathChars(raw);
    if (literal) {
      final lead = s.isNotEmpty && _isSpace(s[0]);
      final trail = s.isNotEmpty && _isSpace(s[s.length - 1]);
      final core = s.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (lead) space(hard: true);
      if (core.isNotEmpty) {
        operand(core);
        _lastWord = RegExp(r'\p{L}$', unicode: true).hasMatch(core);
      }
      if (trail) space(hard: true);
      return;
    }
    final run = StringBuffer();
    void flush() {
      if (run.isEmpty) return;
      operand(run.toString());
      run.clear();
    }

    for (final rune in s.runes) {
      var c = String.fromCharCode(rune);
      if (c == '-' || c == '‐' || c == '‑' || c == '–') c = '−';
      if (c == '&' && dropAmpersand) continue;
      if (rune == 0x2061) {
        // Function application: "sin x".
        flush();
        if (!isEmpty) _space = 2;
        continue;
      }
      if (rune == 0x2062 || rune == 0x2063 || rune == 0x2064) continue;
      if (rune == 0x200B || rune == 0xFEFF) continue;
      if (_isSpace(c)) {
        flush();
        space();
      } else if (mathBinaryOps.contains(c) || _unaryOps.contains(c)) {
        flush();
        op(c);
      } else if (c == ',' || c == ';') {
        flush();
        separator(c);
      } else if (_brackets.containsKey(c)) {
        flush();
        open(c);
      } else if (_closers.contains(c)) {
        flush();
        close(c);
      } else {
        run.write(c);
      }
    }
    flush();
  }

  /// The expression, trimmed, single-spaced.
  String build() {
    var s = _out.toString();
    if (s.contains('  ')) s = s.replaceAll(RegExp(' {2,}'), ' ');
    return s.trim();
  }
}

/// Whether [s] is one bracketed group: "(a + b)", "[x]", "|x|".
bool isEnclosed(String s) {
  final runes = s.runes.toList();
  if (runes.length < 2) return false;
  final first = String.fromCharCode(runes.first);
  final last = String.fromCharCode(runes.last);
  if ((first == '|' || first == '‖') && last == first) {
    var count = 0;
    for (final r in runes) {
      if (String.fromCharCode(r) == first) count++;
    }
    return count == 2;
  }
  final close = _brackets[first];
  if (close == null || close != last) return false;
  var depth = 0;
  for (var i = 0; i < runes.length; i++) {
    final c = String.fromCharCode(runes[i]);
    if (_brackets.containsKey(c)) {
      depth++;
    } else if (_closers.contains(c)) {
      depth--;
      if (depth == 0 && i != runes.length - 1) return false;
    }
  }
  return depth == 0;
}

/// Whether [s] has more than one term at its top level (an operator,
/// space or slash outside brackets), so it needs parentheses as a
/// numerator, denominator or base.
bool needsParens(String s) {
  var t = s.trim();
  if (t.isEmpty || isEnclosed(t) || t.runes.length == 1) return false;
  if (t.startsWith('−') || t.startsWith('+') || t.startsWith('±')) {
    t = t.substring(1);
    if (t.isEmpty) return false;
  }
  var depth = 0;
  for (final rune in t.runes) {
    final c = String.fromCharCode(rune);
    if (_brackets.containsKey(c)) {
      depth++;
    } else if (_closers.contains(c)) {
      if (depth > 0) depth--;
    } else if (depth == 0 &&
        (_isSpace(c) ||
            mathBinaryOps.contains(c) ||
            c == '/' ||
            c == ',' ||
            c == ';')) {
      return true;
    }
  }
  return false;
}

String _paren(String s) => needsParens(s) ? '($s)' : s;

/// A script or limit after `^`/`_`: one character bare, else bracketed.
String wrapScript(String s) =>
    s.runes.length <= 1 || isEnclosed(s) ? s : '($s)';

/// A base that takes a script: "(a + b)²", "x²".
String scriptBase(String base) => _paren(base);

/// [s] as a superscript ([sup]) or subscript: Unicode script characters
/// when every character has one, else "^(…)" / "_(…)".
String scriptSuffix(String s, {required bool sup, bool unicode = true}) {
  if (s.isEmpty) return '';
  if (unicode) {
    final mapped = toScriptChars(s, sup: sup);
    if (mapped != null) return mapped;
  }
  return '${sup ? '^' : '_'}${wrapScript(s)}';
}

/// [s] in Unicode super/subscript characters, or null when one has none.
String? toScriptChars(String s, {required bool sup}) {
  final map = sup ? _superscripts : _subscripts;
  final out = StringBuffer();
  for (final rune in s.runes) {
    final m = map[String.fromCharCode(rune)];
    if (m == null) return null;
    out.write(m);
  }
  return out.isEmpty ? null : out.toString();
}

/// "a/b", "(a + b)/(c − d)".
String fraction(String num, String den) {
  if (num.isEmpty) return den;
  if (den.isEmpty) return num;
  return '${_paren(num)}/${_paren(den)}';
}

/// "√x", "√(x + 1)", "∛x", "ⁿ√x".
String radical(String body, String degree) {
  final d = degree.trim();
  final String sign;
  if (d.isEmpty || d == '2') {
    sign = '√';
  } else if (d == '3') {
    sign = '∛';
  } else if (d == '4') {
    sign = '∜';
  } else {
    sign = '${toScriptChars(d, sup: true) ?? '(${d.trim()})'}√';
  }
  if (body.isEmpty) return sign;
  final bare =
      body.runes.length == 1 ||
      RegExp(r'^[0-9.]+$').hasMatch(body) ||
      isEnclosed(body);
  return bare ? '$sign$body' : '$sign($body)';
}

/// Spacing accent characters → their combining forms.
const Map<String, String> _combining = {
  '^': '̂', 'ˆ': '̂', '̂': '̂', //
  '¯': '̄', '‾': '̅', '̄': '̄', '̅': '̅', //
  '_': '̲', '̲': '̲',
  '~': '̃', '˜': '̃', '̃': '̃', //
  '˙': '̇', '.': '̇', '̇': '̇', //
  '¨': '\u0308', '\u0308': '\u0308', '\u20DB': '\u20DB', //
  '→': '⃗', '⃗': '⃗', '←': '⃖', '⃖': '⃖', //
  '↔': '⃡', '⃡': '⃡',
  '´': '́', '́': '́', '`': '̀', '̀': '̀', //
  'ˇ': '̌', '̌': '̌', '˘': '̆', '̆': '̆', //
  '˚': '̊', '̊': '̊',
};

/// Accent characters that `<mover>`/`m:acc` may carry.
bool isAccentChar(String c) => _combining.containsKey(c);

/// Stretchy braces and brackets over or under an expression: decoration.
const Set<String> groupingChars = {
  '⏞', '⏟', '⏜', '⏝', '⎴', '⎵', '︷', '︸', '⏠', '⏡', //
};

/// "x̂", "x̄", "AB⃗": [base] with [accent] as a combining mark (on every
/// character for bars, else after the last).
String accent(String base, String accent) {
  final mark = _combining[accent];
  if (mark == null) {
    if (base.isEmpty) return accent.trim();
    final r = accent.runes.isEmpty ? 0 : accent.runes.first;
    final combining =
        (r >= 0x0300 && r <= 0x036F) || (r >= 0x20D0 && r <= 0x20FF);
    return combining ? '$base$accent' : base;
  }
  if (base.isEmpty) return '';
  if (mark == '̄' || mark == '̅' || mark == '̲') {
    return overline(base, under: mark == '̲', mark: mark);
  }
  return '$base$mark';
}

/// [s] with a combining over/underline on each non-space character.
String overline(String s, {bool under = false, String? mark}) {
  final m = mark ?? (under ? '̲' : '̅');
  final out = StringBuffer();
  for (final rune in s.runes) {
    final c = String.fromCharCode(rune);
    out.write(c);
    if (!_isSpace(c)) out.write(m);
  }
  return out.toString();
}

/// A matrix: "[a b; c d]" (or without brackets when [bracketed] is false,
/// for a matrix already inside delimiters). Cells are comma-separated
/// when any of them has spaces.
String matrix(List<List<String>> rows, {bool bracketed = true}) {
  final kept = rows.where((r) => r.any((c) => c.isNotEmpty)).toList();
  if (kept.isEmpty) return '';
  final spaced = kept.any((r) => r.any((c) => c.contains(' ')));
  final body = kept.map((r) => r.join(spaced ? ', ' : ' ')).join('; ');
  return bracketed ? '[$body]' : body;
}

/// Mathematical alphanumeric symbols (𝑥, 𝐀, 𝔉, 𝟙) as their plain
/// letters and digits, and invisible operators removed — so a voice reads
/// "x", not "mathematical italic small x".
String normalizeMathChars(String s) {
  var needs = false;
  for (final r in s.runes) {
    if (r >= 0x1D400 || r == 0x210E) {
      needs = true;
      break;
    }
  }
  if (!needs) return s;
  final out = StringBuffer();
  for (final r in s.runes) {
    out.write(_plainMathChar(r));
  }
  return out.toString();
}

String _plainMathChar(int r) {
  if (r == 0x210E) return 'h';
  if (r >= 0x1D400 && r <= 0x1D6A3) {
    final i = (r - 0x1D400) % 52;
    return String.fromCharCode(i < 26 ? 0x41 + i : 0x61 + i - 26);
  }
  if (r == 0x1D6A4) return 'ı';
  if (r == 0x1D6A5) return 'ȷ';
  if (r >= 0x1D6A8 && r <= 0x1D7C9) {
    final i = (r - 0x1D6A8) % 58;
    if (i <= 16) return String.fromCharCode(0x391 + i);
    if (i == 17) return 'Θ';
    if (i <= 24) return String.fromCharCode(0x3A3 + i - 18);
    if (i == 25) return '∇';
    if (i <= 50) return String.fromCharCode(0x3B1 + i - 26);
    return const ['∂', 'ε', 'θ', 'κ', 'φ', 'ρ', 'π'][i - 51];
  }
  if (r == 0x1D7CA) return 'Ϝ';
  if (r == 0x1D7CB) return 'ϝ';
  if (r >= 0x1D7CE && r <= 0x1D7FF) {
    return String.fromCharCode(0x30 + (r - 0x1D7CE) % 10);
  }
  return String.fromCharCode(r);
}

const Map<String, String> _superscripts = {
  '0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', //
  '7': '⁷', '8': '⁸', '9': '⁹', '+': '⁺', '−': '⁻', '-': '⁻', '=': '⁼',
  '(': '⁽', ')': '⁾', 'a': 'ᵃ', 'b': 'ᵇ', 'c': 'ᶜ', 'd': 'ᵈ', 'e': 'ᵉ',
  'f': 'ᶠ', 'g': 'ᵍ', 'h': 'ʰ', 'i': 'ⁱ', 'j': 'ʲ', 'k': 'ᵏ', 'l': 'ˡ',
  'm': 'ᵐ', 'n': 'ⁿ', 'o': 'ᵒ', 'p': 'ᵖ', 'r': 'ʳ', 's': 'ˢ', 't': 'ᵗ',
  'u': 'ᵘ', 'v': 'ᵛ', 'w': 'ʷ', 'x': 'ˣ', 'y': 'ʸ', 'z': 'ᶻ', 'A': 'ᴬ',
  'B': 'ᴮ', 'D': 'ᴰ', 'E': 'ᴱ', 'G': 'ᴳ', 'H': 'ᴴ', 'I': 'ᴵ', 'J': 'ᴶ',
  'K': 'ᴷ', 'L': 'ᴸ', 'M': 'ᴹ', 'N': 'ᴺ', 'O': 'ᴼ', 'P': 'ᴾ', 'R': 'ᴿ',
  'T': 'ᵀ', 'U': 'ᵁ', 'V': 'ⱽ', 'W': 'ᵂ', 'α': 'ᵅ', 'β': 'ᵝ', 'γ': 'ᵞ',
  'δ': 'ᵟ', 'ε': 'ᵋ', 'θ': 'ᶿ', 'ι': 'ᶥ', 'φ': 'ᵠ', 'χ': 'ᵡ',
  '′': '′', '″': '″', '‴': '‴', "'": '′', '∘': '°', '°': '°', '∗': '*',
  '*': '*',
};

const Map<String, String> _subscripts = {
  '0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', //
  '7': '₇', '8': '₈', '9': '₉', '+': '₊', '−': '₋', '-': '₋', '=': '₌',
  '(': '₍', ')': '₎', 'a': 'ₐ', 'e': 'ₑ', 'h': 'ₕ', 'i': 'ᵢ', 'j': 'ⱼ',
  'k': 'ₖ', 'l': 'ₗ', 'm': 'ₘ', 'n': 'ₙ', 'o': 'ₒ', 'p': 'ₚ', 'r': 'ᵣ',
  's': 'ₛ', 't': 'ₜ', 'u': 'ᵤ', 'v': 'ᵥ', 'x': 'ₓ', 'β': 'ᵦ', 'γ': 'ᵧ',
  'ρ': 'ᵨ', 'φ': 'ᵩ', 'χ': 'ᵪ',
};

/// Big operators whose limits read as "∑_(i=1)^n".
const Set<String> bigOperators = {
  '∑', '∏', '∐', '∫', '∬', '∭', '⨌', '∮', '∯', '∰', '∱', '∲', '∳', '⋃', //
  '⋂', '⋁', '⋀', '⨁', '⨂', '⨀', '⨄', '⨆',
};

/// Operator names that take limits beneath ("lim_(x→0)").
const Set<String> limitWords = {
  'lim', 'liminf', 'limsup', 'max', 'min', 'sup', 'inf', 'argmax', //
  'argmin', 'det', 'gcd', 'Pr', 'lim inf', 'lim sup',
};
