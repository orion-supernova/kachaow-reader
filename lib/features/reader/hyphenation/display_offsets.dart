/// Maps offsets between a paragraph's *source* text and the *display* text
/// handed to the text layout.
///
/// The source text is the paragraph as the token stream defines it: tokens
/// joined by one separator each (see `ReaderContext.paragraphs`). Search,
/// stored positions and the TTS cursor all speak source offsets (or
/// tokens). The display text is the source plus characters that exist only
/// for layout:
///
///  * soft hyphens (U+00AD) inside words, where hyphenation allows a break;
///  * U+FFFC placeholders — a first-line indent at the start, a verse
///    line's hanging indent after a wrap.
///
/// Every display character is either a source character, in order, or an
/// inserted one; nothing is removed or replaced. So the map is just the
/// sorted display offsets of the inserted characters.
class DisplayOffsetMap {
  DisplayOffsetMap(List<int> inserted)
    : inserted = List.unmodifiable(inserted),
      _sourceAt = [for (var k = 0; k < inserted.length; k++) inserted[k] - k];

  const DisplayOffsetMap._identity()
    : inserted = const [],
      _sourceAt = const [];

  /// No inserted characters: display offsets are source offsets.
  static const identity = DisplayOffsetMap._identity();

  /// Display offsets of the inserted characters, ascending.
  final List<int> inserted;

  /// For each inserted character, the source offset of the real character
  /// it precedes (non-decreasing: several may precede the same one).
  final List<int> _sourceAt;

  bool get isIdentity => inserted.isEmpty;

  /// Number of entries of [sorted] that are `< value` (or `<= value` when
  /// [inclusive]).
  static int _count(List<int> sorted, int value, {bool inclusive = false}) {
    var lo = 0, hi = sorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      final v = sorted[mid];
      if (v < value || (inclusive && v == value)) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Whether the display character at [display] is an inserted one.
  bool isInserted(int display) {
    final i = _count(inserted, display);
    return i < inserted.length && inserted[i] == display;
  }

  /// The source offset of display offset [display]. An inserted character
  /// maps to the source character after it, so a caret placed on a soft
  /// hyphen or an indent lands on the next real character.
  int toSource(int display) => display - _count(inserted, display);

  /// The display offset of source offset [source] as a range *start*: past
  /// any inserted characters in front of it (a match starting a word that
  /// follows a verse wrap starts after the indent placeholder).
  int toDisplayStart(int source) =>
      source + _count(_sourceAt, source, inclusive: true);

  /// The display offset of source offset [source] as an exclusive range
  /// *end*: before any inserted characters at that point (a match ending
  /// at a hyphenation point stops before the soft hyphen).
  int toDisplayEnd(int source) => source + _count(_sourceAt, source);

  /// The source text recovered from [display] (the inserted characters
  /// dropped).
  String sourceText(String display) {
    if (inserted.isEmpty) return display;
    final out = StringBuffer();
    var from = 0;
    for (final i in inserted) {
      if (i > display.length) break;
      out.write(display.substring(from, i));
      from = i + 1;
    }
    if (from < display.length) out.write(display.substring(from));
    return out.toString();
  }

  /// Display ranges covering source range `[start, end)`, split around
  /// inserted placeholders (U+FFFC in [display]) so a highlight never
  /// washes a hanging indent. Soft hyphens stay inside: a word broken
  /// across lines is still one run whose boxes cover both halves.
  List<(int, int)> displayRanges(String display, int start, int end) {
    final a = toDisplayStart(start);
    final b = toDisplayEnd(end);
    if (b <= a) return const [];
    final out = <(int, int)>[];
    var from = a;
    for (var k = _count(inserted, a); k < inserted.length; k++) {
      final i = inserted[k];
      if (i >= b) break;
      if (i < display.length && display.codeUnitAt(i) == 0xFFFC) {
        if (i > from) out.add((from, i));
        from = i + 1;
      }
    }
    if (b > from) out.add((from, b));
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is DisplayOffsetMap && _sameInts(other.inserted, inserted);

  @override
  int get hashCode => Object.hashAll(inserted);

  static bool _sameInts(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
