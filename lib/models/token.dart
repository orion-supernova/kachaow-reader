/// Bit flags carried by every [Token]. Pacing multipliers are *not* stored
/// on tokens — they are derived from these flags plus the live settings, so
/// changing pacing weights never requires re-ingesting a book.
abstract final class TokenFlags {
  /// Token ends a sentence (., !, ?, …).
  static const int sentenceEnd = 1 << 0;

  /// Token ends a clause (,, ;, :).
  static const int clauseEnd = 1 << 1;

  /// Token contains digits.
  static const int number = 1 << 2;

  /// Capitalized mid-sentence — treated as a proper noun.
  static const int properNoun = 1 << 3;

  /// Token (lowercased, stripped) is in the top-2000 frequency list.
  static const int frequent = 1 << 4;

  /// Source styling.
  static const int italic = 1 << 5;
  static const int bold = 1 << 6;

  /// Token is the first of a new paragraph.
  static const int paragraphStart = 1 << 7;

  /// Token belongs to a heading block.
  static const int heading = 1 << 8;

  /// Bits 9–11: heading level 1–6 (0 = a heading from before levels were
  /// recorded; read it as level 1). Only meaningful with [heading].
  static const int headingLevelShift = 9;
  static const int headingLevelMask = 0x7 << headingLevelShift;

  /// The token starts a new visual line inside its paragraph — verse,
  /// addresses, letters: line breaks the source meant, not wrapping.
  static const int lineBreakBefore = 1 << 12;

  /// The token's paragraph is a block quotation.
  static const int blockquote = 1 << 13;

  /// A scene/section break (`* * *`, an `<hr>`, extra space) precedes the
  /// token's paragraph. Set on the paragraph's first token.
  static const int sectionBreakBefore = 1 << 14;

  /// The token's paragraph is centred in the source (epigraphs, title
  /// pages, dedications).
  static const int centered = 1 << 15;

  /// Packs a heading level (clamped to 1–6) into flag bits.
  static int headingLevelBits(int level) =>
      (level.clamp(1, 6) << headingLevelShift) & headingLevelMask;
}

/// One displayable RSVP token: a word plus its attached punctuation.
///
/// [text], [flags], [orpIndex] and [bionicBoldEnd] are persisted in the
/// binary cache; the positional indices are reconstructed on load.
class Token {
  const Token({
    required this.text,
    required this.flags,
    required this.orpIndex,
    required this.bionicBoldEnd,
    this.paragraphIndex = 0,
    this.sentenceIndex = 0,
    this.indexInSentence = 0,
    this.sentenceLength = 1,
  });

  final String text;
  final int flags;

  /// Index (in [text] code units) of the ORP pivot character.
  final int orpIndex;

  /// Exclusive end index of the bionic-bold prefix.
  final int bionicBoldEnd;

  final int paragraphIndex;
  final int sentenceIndex;
  final int indexInSentence;
  final int sentenceLength;

  bool get isSentenceEnd => flags & TokenFlags.sentenceEnd != 0;
  bool get isClauseEnd => flags & TokenFlags.clauseEnd != 0;
  bool get isNumber => flags & TokenFlags.number != 0;
  bool get isProperNoun => flags & TokenFlags.properNoun != 0;
  bool get isFrequent => flags & TokenFlags.frequent != 0;
  bool get isItalic => flags & TokenFlags.italic != 0;
  bool get isBold => flags & TokenFlags.bold != 0;
  bool get isParagraphStart => flags & TokenFlags.paragraphStart != 0;
  bool get isHeading => flags & TokenFlags.heading != 0;

  /// Heading level 1–6 (1 for headings recorded before levels existed).
  int get headingLevel {
    final l =
        (flags & TokenFlags.headingLevelMask) >> TokenFlags.headingLevelShift;
    return l == 0 ? 1 : l;
  }

  bool get breaksLineBefore => flags & TokenFlags.lineBreakBefore != 0;
  bool get isBlockquote => flags & TokenFlags.blockquote != 0;
  bool get hasSectionBreakBefore => flags & TokenFlags.sectionBreakBefore != 0;
  bool get isCentered => flags & TokenFlags.centered != 0;

  Token copyWith({
    String? text,
    int? flags,
    int? orpIndex,
    int? bionicBoldEnd,
    int? paragraphIndex,
    int? sentenceIndex,
    int? indexInSentence,
    int? sentenceLength,
  }) {
    return Token(
      text: text ?? this.text,
      flags: flags ?? this.flags,
      orpIndex: orpIndex ?? this.orpIndex,
      bionicBoldEnd: bionicBoldEnd ?? this.bionicBoldEnd,
      paragraphIndex: paragraphIndex ?? this.paragraphIndex,
      sentenceIndex: sentenceIndex ?? this.sentenceIndex,
      indexInSentence: indexInSentence ?? this.indexInSentence,
      sentenceLength: sentenceLength ?? this.sentenceLength,
    );
  }

  @override
  String toString() => 'Token("$text", s$sentenceIndex:$indexInSentence)';
}

/// The fully tokenized content of a book.
class TokenizedBook {
  const TokenizedBook({required this.tokens});

  final List<Token> tokens;

  int get tokenCount => tokens.length;
  int get sentenceCount => tokens.isEmpty ? 0 : tokens.last.sentenceIndex + 1;
  int get paragraphCount => tokens.isEmpty ? 0 : tokens.last.paragraphIndex + 1;
}
