import 'raw_block.dart';

/// Accumulates one block's styled text from a markup tree (DOCX runs, ODT
/// spans, FB2 inline elements, RTF groups) and normalises whitespace only
/// at [build] time, remapping span offsets — so callers can write text
/// exactly as the source has it.
///
/// Whitespace rules (one linear pass): every whitespace character except
/// `\n` becomes a space; runs of spaces collapse; spaces next to a `\n`
/// vanish; repeated `\n` collapse to one; the ends are trimmed. A `\n`
/// that survives is a line break the source meant (`<w:br/>`,
/// `<text:line-break/>`, a verse line, `\line`).
class BlockBuilder {
  final StringBuffer _buffer = StringBuffer();
  final List<StyleSpan> _spans = [];

  bool get isEmpty => _buffer.isEmpty;

  /// The raw (un-normalised) text so far.
  String get rawText => _buffer.toString();

  /// Appends source text. Newlines in it are markup whitespace (XML
  /// source formatting), not line breaks — use [lineBreak] for those.
  void write(String text, {bool italic = false, bool bold = false}) {
    if (text.isEmpty) return;
    if (text.contains('\n') || text.contains('\r')) {
      text = text.replaceAll(RegExp(r'[\r\n]'), ' ');
    }
    final start = _buffer.length;
    _buffer.write(text);
    if (italic || bold) {
      _spans.add(StyleSpan(start, _buffer.length, italic: italic, bold: bold));
    }
  }

  void lineBreak() => _buffer.write('\n');

  void clear() {
    _buffer.clear();
    _spans.clear();
  }

  /// The normalised text and remapped spans, or null when nothing but
  /// whitespace was written.
  (String, List<StyleSpan>)? normalized() {
    final raw = _buffer.toString();
    final n = raw.length;
    // keptBefore[i] = number of output characters produced before raw[i].
    final keptBefore = List<int>.filled(n + 1, 0);
    final out = StringBuffer();
    var pendingSpace = false;
    var pendingBreak = false;
    for (var i = 0; i < n; i++) {
      keptBefore[i] = out.length;
      final c = raw.codeUnitAt(i);
      if (c == 0x0A || c == 0x2028 || c == 0x2029) {
        // \n, or a Unicode line/paragraph separator (RTF writers emit \u8232).
        pendingBreak = true;
        pendingSpace = false;
        continue;
      }
      if (_isSpace(c)) {
        if (!pendingBreak) pendingSpace = true;
        continue;
      }
      if (out.isNotEmpty) {
        if (pendingBreak) {
          out.write('\n');
        } else if (pendingSpace) {
          out.write(' ');
        }
      }
      pendingBreak = false;
      pendingSpace = false;
      // Point this character at its own position (after any separator).
      keptBefore[i] = out.length;
      out.writeCharCode(c);
    }
    keptBefore[n] = out.length;
    if (out.isEmpty) return null;
    final text = out.toString();
    final spans = <StyleSpan>[];
    for (final s in _spans) {
      final start = keptBefore[s.start];
      final end = keptBefore[s.end];
      if (end > start) {
        spans.add(StyleSpan(start, end, italic: s.italic, bold: s.bold));
      }
    }
    return (text, spans);
  }

  /// Builds the block, or null if it would be empty. [prefix] (a list
  /// label) is prepended unstyled.
  RawBlock? build({
    BlockKind kind = BlockKind.paragraph,
    int? level,
    bool quote = false,
    bool centered = false,
    bool breakBefore = false,
    String prefix = '',
  }) {
    final normalized = this.normalized();
    if (normalized == null) return null;
    var (text, spans) = normalized;
    if (prefix.isNotEmpty) {
      text = '$prefix$text';
      spans = [for (final s in spans) s.shift(prefix.length)];
    }
    return RawBlock(
      text,
      kind: kind,
      spans: spans,
      level: kind == BlockKind.heading ? level : null,
      quote: quote,
      centered: centered,
      breakBefore: breakBefore,
    );
  }

  static bool _isSpace(int c) =>
      c == 0x20 ||
      c == 0x09 ||
      c == 0x0D ||
      c == 0x0B ||
      c == 0x0C ||
      c == 0xA0 ||
      (c >= 0x2000 && c <= 0x200A) ||
      c == 0x202F ||
      c == 0x205F ||
      c == 0x3000;
}

/// [block] with [text] (and its [spans]) glued in front — a drop cap
/// rejoining the rest of its word. The block keeps its own structure.
RawBlock prependText(RawBlock block, String text, List<StyleSpan> spans) {
  return block.withText(
    '$text${block.text}',
    newSpans: [...spans, for (final s in block.spans) s.shift(text.length)],
  );
}

/// A paragraph that is only a scene-break ornament: "* * *", "#", "⁂",
/// "~", "§", "***". Such paragraphs become [RawBlock.breakBefore] on the
/// next block rather than text.
final RegExp sceneBreakOrnament = RegExp(
  r'^\s*(?:[*#~⁂•·∗✻✶✦❦❧§◆◇○●❖✠†]\s*)+$|^\s*(?:[-_=—–]\s*){3,}$',
);

/// List-label formatting shared by DOCX numbering and ODT list styles.
String formatListNumber(int n, String format) {
  switch (format) {
    case 'lowerLetter' || 'a':
      return _letters(n).toLowerCase();
    case 'upperLetter' || 'A':
      return _letters(n);
    case 'lowerRoman' || 'i':
      return _roman(n).toLowerCase();
    case 'upperRoman' || 'I':
      return _roman(n);
    case 'decimalZero':
      return n < 10 ? '0$n' : '$n';
    case 'ordinal':
      final mod100 = n % 100;
      final suffix = mod100 >= 11 && mod100 <= 13
          ? 'th'
          : switch (n % 10) {
              1 => 'st',
              2 => 'nd',
              3 => 'rd',
              _ => 'th',
            };
      return '$n$suffix';
    default:
      return '$n';
  }
}

/// 1 → A, 26 → Z, 27 → AA (Word repeats the letter: AA, BB…).
String _letters(int n) {
  if (n <= 0) return '$n';
  final letter = String.fromCharCode(0x41 + (n - 1) % 26);
  return letter * ((n - 1) ~/ 26 + 1);
}

String _roman(int n) {
  if (n <= 0 || n >= 4000) return '$n';
  const values = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const numerals = [
    'M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I', //
  ];
  final buffer = StringBuffer();
  var rest = n;
  for (var i = 0; i < values.length; i++) {
    while (rest >= values[i]) {
      buffer.write(numerals[i]);
      rest -= values[i];
    }
  }
  return buffer.toString();
}
