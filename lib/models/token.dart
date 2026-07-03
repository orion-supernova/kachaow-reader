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
