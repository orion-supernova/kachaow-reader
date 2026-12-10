import '../../models/token.dart';

/// Helpers for pulling human-readable structure out of the token stream.
abstract final class ReaderContext {
  /// The paragraph containing [tokenIndex], by binary search over the
  /// ascending slices (0 when there are none). Called per advance by the
  /// guided view, so it must not scan the whole book.
  static int paragraphIndexFor(
    List<ParagraphSlice> paragraphs,
    int tokenIndex,
  ) {
    if (paragraphs.isEmpty) return 0;
    var lo = 0, hi = paragraphs.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (paragraphs[mid].startToken <= tokenIndex) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// The one character written between tokens [previous] and [next] of the
  /// same paragraph: a newline where the source broke the line (verse,
  /// addresses), else a space. Always exactly one character, so a token's
  /// offset in paragraph text is the same whichever separator it follows.
  static String separatorBefore(Token next) =>
      next.breaksLineBefore ? '\n' : ' ';

  /// Splits the stream into paragraphs with the token index each begins
  /// at — used by cruise mode to render and to seek back.
  static List<ParagraphSlice> paragraphs(List<Token> tokens) {
    final result = <ParagraphSlice>[];
    final buffer = StringBuffer();
    var startIndex = 0;
    var current = tokens.isEmpty ? 0 : tokens.first.paragraphIndex;
    var breaks = false;

    void close(int end) {
      final first = tokens[startIndex];
      result.add(
        ParagraphSlice(
          text: buffer.toString(),
          startToken: startIndex,
          endToken: end,
          isHeading: first.isHeading,
          headingLevel: first.isHeading ? first.headingLevel : 0,
          isBlockquote: first.isBlockquote,
          isCentered: first.isCentered,
          sectionBreakBefore: first.hasSectionBreakBefore,
          hasLineBreaks: breaks,
        ),
      );
    }

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.paragraphIndex != current) {
        close(i);
        buffer.clear();
        startIndex = i;
        current = token.paragraphIndex;
        breaks = false;
      }
      if (buffer.isNotEmpty) {
        final sep = separatorBefore(token);
        if (sep == '\n') breaks = true;
        buffer.write(sep);
      }
      buffer.write(token.text);
    }
    if (buffer.isNotEmpty) close(tokens.length);
    return result;
  }
}

/// One paragraph of the book: its text and the structure it carries.
///
/// [text] is the paragraph's tokens joined by exactly one character each —
/// a space, or `\n` before a token that [Token.breaksLineBefore] — so a
/// character offset maps to a token by counting whitespace.
class ParagraphSlice {
  const ParagraphSlice({
    required this.text,
    required this.startToken,
    required this.endToken,
    required this.isHeading,
    this.headingLevel = 0,
    this.isBlockquote = false,
    this.isCentered = false,
    this.sectionBreakBefore = false,
    this.hasLineBreaks = false,
  });

  final String text;
  final int startToken;
  final int endToken; // exclusive
  final bool isHeading;

  /// 1–6 for headings (1 = the biggest), 0 for body paragraphs.
  final int headingLevel;
  final bool isBlockquote;
  final bool isCentered;

  /// A scene break (ornament / extra space) comes before this paragraph.
  final bool sectionBreakBefore;

  /// The text holds at least one `\n` (verse, an address).
  final bool hasLineBreaks;

  bool contains(int tokenIndex) =>
      tokenIndex >= startToken && tokenIndex < endToken;
}
