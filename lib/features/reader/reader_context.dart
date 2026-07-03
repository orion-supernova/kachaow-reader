import '../../models/token.dart';

/// Helpers for pulling human-readable context out of the token stream for
/// the ghost lines, the sentence meter, and cruise mode.
abstract final class ReaderContext {
  /// Joins the tokens of the sentence [sentenceIndex] into display text.
  static String sentenceText(List<Token> tokens, int sentenceIndex) {
    if (sentenceIndex < 0) return '';
    final buffer = StringBuffer();
    var started = false;
    for (final token in tokens) {
      if (token.sentenceIndex == sentenceIndex) {
        if (started) buffer.write(' ');
        buffer.write(token.text);
        started = true;
      } else if (started) {
        break;
      }
    }
    return buffer.toString();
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
