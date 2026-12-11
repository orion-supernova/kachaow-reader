import 'dart:math' as math;

import '../../models/token.dart';
import '../reader/paged/book_layout.dart';
import '../reader/reader_context.dart';

/// Pure range logic for on-device recaps: which tokens may be summarized
/// (never past what the reader has reached — no spoilers), and how that
/// text is cut to fit the model's context window.
///
/// Everything here works in token indices, end-exclusive, like the rest of
/// the reader.

/// Words "Previously in this book" looks back: about ten printed pages.
const int kPreviouslyWords = 2600;

/// Below this many words read there is nothing to catch up on.
const int kPreviouslyMinWords = 350;

/// A break this long (since the book was last opened) earns the card.
const Duration kPreviouslyBreak = Duration(days: 3);

/// A run of tokens `[start, end)`.
class TokenSpan {
  const TokenSpan(this.start, this.end) : assert(start <= end);

  final int start;
  final int end;

  int get length => end - start;
  bool get isEmpty => end <= start;

  @override
  bool operator ==(Object other) =>
      other is TokenSpan && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'TokenSpan($start, $end)';
}

/// What a chapter recap may cover, given how far the reader has got.
class ChapterRecapSpan {
  const ChapterRecapSpan(this.span, {required this.partial});

  final TokenSpan span;

  /// True when the reader is inside the chapter: the recap stops where
  /// they are ("so far").
  final bool partial;
}

/// Whether the "Previously in this book" card is due: a long enough break
/// since [lastOpenedAt], and enough read to recap.
bool previouslyDue({
  required DateTime? lastOpenedAt,
  required DateTime now,
  required int position,
  Duration minBreak = kPreviouslyBreak,
  int minWords = kPreviouslyMinWords,
}) {
  if (lastOpenedAt == null) return false;
  if (position < minWords) return false;
  return now.difference(lastOpenedAt) >= minBreak;
}

/// The last ~[words] tokens before [position], widened back to the start
/// of the paragraph it begins in (so the model never starts mid-sentence).
/// Never reaches past [position]. Null when less than [minWords] precede it.
TokenSpan? previouslySpan({
  required int position,
  required List<ParagraphSlice> paragraphs,
  int words = kPreviouslyWords,
  int minWords = kPreviouslyMinWords,
}) {
  if (position < minWords || paragraphs.isEmpty) return null;
  final end = position;
  var start = math.max(0, end - words);
  final p = ReaderContext.paragraphIndexFor(paragraphs, start);
  start = math.min(start, paragraphs[p].startToken);
  return TokenSpan(math.max(0, start), end);
}

/// What a recap of [chapter] may cover when the reader has reached
/// [reached] (the furthest token they have read up to, exclusive): the
/// whole chapter once they are past it, the part up to [reached] while they
/// are in it, and nothing for a chapter they have not started — no spoilers.
ChapterRecapSpan? chapterRecapSpan(
  BookChapter chapter, {
  required int reached,
  int minWords = 60,
}) {
  if (reached >= chapter.endToken) {
    return ChapterRecapSpan(
      TokenSpan(chapter.startToken, chapter.endToken),
      partial: false,
    );
  }
  if (reached - chapter.startToken < minWords) return null;
  return ChapterRecapSpan(
    TokenSpan(chapter.startToken, reached),
    partial: true,
  );
}

/// One piece of text sent to the model in a single request.
class RecapChunk {
  const RecapChunk(this.span, this.text);

  final TokenSpan span;
  final String text;
}

/// The text of [span]: paragraphs separated by blank lines, a paragraph cut
/// by the span's edges keeping only its tokens inside.
String spanText(
  List<Token> tokens,
  List<ParagraphSlice> paragraphs,
  TokenSpan span,
) {
  final out = StringBuffer();
  for (final piece in _pieces(tokens, paragraphs, span)) {
    if (out.isNotEmpty) out.write('\n\n');
    out.write(piece.text);
  }
  return out.toString();
}

/// Splits [span] into chunks of at most [maxChars] characters, at paragraph
/// boundaries where possible, then at sentence ends, then between words.
/// The chunks are contiguous, in order, cover [span] exactly and never
/// reach outside it.
List<RecapChunk> chunkSpan(
  List<Token> tokens,
  List<ParagraphSlice> paragraphs,
  TokenSpan span, {
  required int maxChars,
}) {
  assert(maxChars > 0);
  final chunks = <RecapChunk>[];
  var buffer = StringBuffer();
  var chunkStart = span.start;
  var chunkEnd = span.start;

  void flush() {
    if (buffer.isEmpty) return;
    chunks.add(RecapChunk(TokenSpan(chunkStart, chunkEnd), buffer.toString()));
    buffer = StringBuffer();
    chunkStart = chunkEnd;
  }

  for (final piece in _pieces(tokens, paragraphs, span)) {
    final sep = buffer.isEmpty ? 0 : 2;
    if (buffer.length + sep + piece.text.length <= maxChars) {
      if (sep > 0) buffer.write('\n\n');
      buffer.write(piece.text);
      chunkEnd = piece.span.end;
      continue;
    }
    flush();
    chunkStart = piece.span.start;
    if (piece.text.length <= maxChars) {
      buffer.write(piece.text);
      chunkEnd = piece.span.end;
      continue;
    }
    // A paragraph longer than a whole chunk: cut it at sentence ends.
    for (final part in _splitLong(tokens, piece.span, maxChars)) {
      chunkStart = part.span.start;
      buffer.write(part.text);
      chunkEnd = part.span.end;
      flush();
    }
  }
  flush();
  return chunks;
}

/// Groups consecutive partial summaries so each group's joined text fits in
/// [maxChars] (a summary longer than that sits alone). Joining is with a
/// blank line, as the combine prompt does.
List<List<String>> groupForCombine(List<String> summaries, int maxChars) {
  final groups = <List<String>>[];
  var current = <String>[];
  var size = 0;
  for (final s in summaries) {
    final add = current.isEmpty ? s.length : s.length + 2;
    if (current.isNotEmpty && size + add > maxChars) {
      groups.add(current);
      current = <String>[];
      size = 0;
    }
    current.add(s);
    size += current.length == 1 ? s.length : s.length + 2;
  }
  if (current.isNotEmpty) groups.add(current);
  return groups;
}

/// Characters of book text that fit one request for a model with
/// [contextSize] tokens: the window minus room for the instructions, the
/// prompt's framing and the answer, at a cautious ~2.6 characters a token
/// (Turkish and other agglutinative languages tokenize denser than
/// English). A request that still overflows is split again by the engine.
int maxChunkChars(int contextSize, {int reserveTokens = 900}) {
  final size = contextSize > 0 ? contextSize : 4096;
  final usable = math.max(600, size - reserveTokens);
  return (usable * 2.6).floor();
}

// ---- Internals --------------------------------------------------------------

class _Piece {
  const _Piece(this.span, this.text);
  final TokenSpan span;
  final String text;
}

/// The paragraphs overlapping [span], each clipped to it.
Iterable<_Piece> _pieces(
  List<Token> tokens,
  List<ParagraphSlice> paragraphs,
  TokenSpan span,
) sync* {
  if (span.isEmpty || paragraphs.isEmpty) return;
  final end = math.min(span.end, tokens.length);
  var i = ReaderContext.paragraphIndexFor(paragraphs, span.start);
  for (; i < paragraphs.length; i++) {
    final p = paragraphs[i];
    if (p.startToken >= end) break;
    final s = math.max(p.startToken, span.start);
    final e = math.min(p.endToken, end);
    if (e <= s) continue;
    final text = (s == p.startToken && e == p.endToken)
        ? p.text
        : _join(tokens, s, e);
    if (text.trim().isEmpty) continue;
    yield _Piece(TokenSpan(s, e), text);
  }
}

String _join(List<Token> tokens, int start, int end) {
  final b = StringBuffer();
  for (var i = start; i < end; i++) {
    if (i > start) b.write(ReaderContext.separatorBefore(tokens[i]));
    b.write(tokens[i].text);
  }
  return b.toString();
}

/// Cuts one long paragraph into parts of at most [maxChars], preferring to
/// end each part on a sentence end.
List<_Piece> _splitLong(List<Token> tokens, TokenSpan span, int maxChars) {
  final parts = <_Piece>[];
  var start = span.start;
  while (start < span.end) {
    var length = 0;
    var i = start;
    var lastSentenceEnd = -1;
    while (i < span.end) {
      final add = tokens[i].text.length + (i > start ? 1 : 0);
      if (length + add > maxChars && i > start) break;
      length += add;
      if (tokens[i].flags & TokenFlags.sentenceEnd != 0) lastSentenceEnd = i;
      i++;
    }
    // Prefer the last sentence end in the back half of the part.
    var end = i;
    if (i < span.end && lastSentenceEnd >= 0) {
      final candidate = lastSentenceEnd + 1;
      if (candidate - start >= (i - start) ~/ 2) end = candidate;
    }
    parts.add(_Piece(TokenSpan(start, end), _join(tokens, start, end)));
    start = end;
  }
  return parts;
}
