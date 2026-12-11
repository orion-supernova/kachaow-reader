import '../../models/book_figure.dart';
import '../../models/token.dart';
import '../enrichment/frequency_set.dart';
import '../enrichment/orp_calculator.dart';
import '../extractors/raw_block.dart';
import 'abbreviations.dart';

/// Turns cleaned blocks into enriched RSVP tokens: word segmentation,
/// sentence-boundary detection with abbreviation vetoes, and per-token
/// classification (number, proper noun, frequency, style, ORP, bionic).
///
/// CJK segmentation is deliberately out of scope — scripts without word
/// spaces would need a dictionary segmenter; such text passes through as
/// whitespace-delimited chunks.
class Tokenizer {
  Tokenizer(this.frequencySet);

  final FrequencySet frequencySet;

  static final RegExp _word = RegExp(r'\S+');
  static final RegExp _closers = RegExp(r'''["'”’)\]»›]+$''');
  static final RegExp _terminal = RegExp(r'[.!?…]$');
  static final RegExp _clause = RegExp(r'[,;:]$');
  static final RegExp _digit = RegExp(r'\d');
  static final RegExp _upperStart = RegExp(
    r'''^["'“‘(\[«‹]*[\p{Lu}\p{N}]''',
    unicode: true,
  );
  static final RegExp _emDashSplit = RegExp('(?<=—)(?=.)');

  List<Token> tokenize(List<RawBlock> blocks) => tokenizeBook(blocks).$1;

  /// Tokens plus the book's figures, each anchored at the index of the
  /// first token after it. Figure blocks add no tokens, so the token
  /// stream is identical to the same blocks without their pictures.
  /// Figures without image bytes are dropped; so are back-to-back
  /// duplicates of one picture.
  (List<Token>, List<IngestedFigure>) tokenizeBook(List<RawBlock> blocks) {
    final tokens = <Token>[];
    final figures = <IngestedFigure>[];
    for (final block in blocks) {
      if (block.isFigure) {
        final f = block.figure;
        final bytes = f?.bytes;
        if (f == null || bytes == null || f.width <= 0 || f.height <= 0) {
          continue;
        }
        final last = figures.lastOrNull;
        if (last != null &&
            last.anchor == tokens.length &&
            identical(last.bytes, bytes)) {
          continue;
        }
        figures.add(
          IngestedFigure(
            anchor: tokens.length,
            bytes: bytes,
            width: f.width,
            height: f.height,
            caption: f.caption,
            alt: f.alt,
          ),
        );
        continue;
      }
      _tokenizeBlock(block, tokens);
    }
    return (_finalize(tokens), figures);
  }

  void _tokenizeBlock(RawBlock block, List<Token> out) {
    // Word candidates with source offsets (offsets drive style lookup).
    final words = <(String, int)>[]; // (text, startOffset)
    for (final match in _word.allMatches(block.text)) {
      final raw = match.group(0)!;
      var offset = match.start;
      // "word—word" reads as two beats: split after the dash.
      for (final part in raw.split(_emDashSplit)) {
        if (part.isNotEmpty) {
          words.add((part, offset));
          offset += part.length;
        }
      }
    }
    if (words.isEmpty) return;

    for (var i = 0; i < words.length; i++) {
      final (text, start) = words[i];
      var flags = 0;

      if (i == 0) {
        flags |= TokenFlags.paragraphStart;
        if (block.breakBefore) flags |= TokenFlags.sectionBreakBefore;
      } else if (block.text.lastIndexOf('\n', start) >
          words[i - 1].$2 + words[i - 1].$1.length - 1) {
        // A source line break between this word and the previous one.
        flags |= TokenFlags.lineBreakBefore;
      }
      if (block.kind == BlockKind.heading) {
        flags |=
            TokenFlags.heading | TokenFlags.headingLevelBits(block.level ?? 1);
      }
      if (block.quote) flags |= TokenFlags.blockquote;
      if (block.centered) flags |= TokenFlags.centered;
      if (_digit.hasMatch(text)) flags |= TokenFlags.number;
      if (block.rangeItalic(start, start + text.length)) {
        flags |= TokenFlags.italic;
      }
      if (block.rangeBold(start, start + text.length)) {
        flags |= TokenFlags.bold;
      }

      final isLast = i == words.length - 1;
      if (_isSentenceEnd(text, isLast ? null : words[i + 1].$1) || isLast) {
        flags |= TokenFlags.sentenceEnd;
      } else if (_clause.hasMatch(text.replaceFirst(_closers, ''))) {
        flags |= TokenFlags.clauseEnd;
      }

      if (frequencySet.containsToken(text)) flags |= TokenFlags.frequent;

      out.add(
        Token(
          text: text,
          flags: flags,
          orpIndex: orpIndexFor(text),
          bionicBoldEnd: bionicBoldEndFor(
            text,
            isFrequent: flags & TokenFlags.frequent != 0,
          ),
        ),
      );
    }
  }

  /// Sentence-boundary decision for a token, given the following token
  /// (null = last in paragraph).
  bool _isSentenceEnd(String text, String? next) {
    final stripped = text.replaceFirst(_closers, '');
    if (stripped.isEmpty || !_terminal.hasMatch(stripped)) return false;

    if (stripped.endsWith('.') && !stripped.endsWith('..')) {
      final word = stripped.substring(0, stripped.length - 1);
      if (isAbbreviation(word)) return false;
    }
    if (next == null) return true;
    // Continuation unless the next token opens like a sentence
    // (uppercase, digit, or an opening quote/bracket then uppercase).
    return _upperStart.hasMatch(next);
  }

  /// Second pass: paragraph/sentence indices, sentence lengths, and the
  /// position-dependent proper-noun flag.
  List<Token> _finalize(List<Token> tokens) {
    final result = List<Token>.filled(
      tokens.length,
      tokens.isEmpty
          ? const Token(text: '', flags: 0, orpIndex: 0, bionicBoldEnd: 0)
          : tokens.first,
      growable: false,
    );
    var paragraphIndex = -1;
    var sentenceIndex = 0;
    var indexInSentence = 0;
    var sentenceStart = 0;
    var prevSentenceEnd = false;

    void backfill(int start, int endExclusive) {
      final length = endExclusive - start;
      for (var i = start; i < endExclusive; i++) {
        result[i] = result[i].copyWith(sentenceLength: length);
      }
    }

    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (prevSentenceEnd || token.isParagraphStart) {
        if (i > sentenceStart) backfill(sentenceStart, i);
        if (i > 0) sentenceIndex++;
        indexInSentence = 0;
        sentenceStart = i;
      }
      if (token.isParagraphStart) paragraphIndex++;
      if (paragraphIndex < 0) paragraphIndex = 0;

      var flags = token.flags;
      // Proper noun: capitalized, but not because it opens the sentence.
      if (indexInSentence > 0 && !token.isHeading && _startsUpper(token.text)) {
        flags |= TokenFlags.properNoun;
      }

      result[i] = token.copyWith(
        flags: flags,
        paragraphIndex: paragraphIndex,
        sentenceIndex: sentenceIndex,
        indexInSentence: indexInSentence,
      );
      indexInSentence++;
      prevSentenceEnd = token.isSentenceEnd;
    }
    if (tokens.length > sentenceStart) backfill(sentenceStart, tokens.length);
    return result;
  }

  static final RegExp _leadingPunct = RegExp(r'''^["'“‘(\[«‹]+''');

  bool _startsUpper(String text) {
    final core = text.replaceFirst(_leadingPunct, '');
    if (core.isEmpty) return false;
    final first = core[0];
    return first.toUpperCase() == first && first.toLowerCase() != first;
  }
}
