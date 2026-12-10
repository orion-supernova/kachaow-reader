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

  /// Splits the stream into paragraphs with the token index each begins
  /// at — used by cruise mode to render and to seek back.
  static List<ParagraphSlice> paragraphs(List<Token> tokens) {
    final result = <ParagraphSlice>[];
    final buffer = StringBuffer();
    var startIndex = 0;
    var current = tokens.isEmpty ? 0 : tokens.first.paragraphIndex;
    var heading = tokens.isNotEmpty && tokens.first.isHeading;

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.paragraphIndex != current) {
        result.add(
          ParagraphSlice(
            text: buffer.toString(),
            startToken: startIndex,
            endToken: i,
            isHeading: heading,
          ),
        );
        buffer.clear();
        startIndex = i;
        current = token.paragraphIndex;
        heading = token.isHeading;
      }
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(token.text);
    }
    if (buffer.isNotEmpty) {
      result.add(
        ParagraphSlice(
          text: buffer.toString(),
          startToken: startIndex,
          endToken: tokens.length,
          isHeading: heading,
        ),
      );
    }
    return result;
  }
}

class ParagraphSlice {
  const ParagraphSlice({
    required this.text,
    required this.startToken,
    required this.endToken,
    required this.isHeading,
  });

  final String text;
  final int startToken;
  final int endToken; // exclusive
  final bool isHeading;

  bool contains(int tokenIndex) =>
      tokenIndex >= startToken && tokenIndex < endToken;
}
